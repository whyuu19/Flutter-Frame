import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart' hide Text;

import '../l10n/indonesian_text.dart';
import 'package:flutter/scheduler.dart';

import '../domain/project_model.dart';
import '../engine/android_frame_provider.dart';
import '../engine/frame_pipeline.dart';

/// A feature-gated diagnostic surface for measuring the persistent Android
/// MediaCodec pull session without enabling the editor's production Play path.
class PersistentPlaybackDiagnosticsSheet extends StatefulWidget {
  const PersistentPlaybackDiagnosticsSheet({
    super.key,
    required this.provider,
    required this.videoAssets,
  });

  final AndroidFrameProvider provider;
  final List<AssetReference> videoAssets;

  @override
  State<PersistentPlaybackDiagnosticsSheet> createState() =>
      _PersistentPlaybackDiagnosticsSheetState();
}

class _PersistentPlaybackDiagnosticsSheetState
    extends State<PersistentPlaybackDiagnosticsSheet>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final Ticker _ticker;
  final Stopwatch _elapsed = Stopwatch();
  final List<int> _arrivalTimesUs = <int>[];

  String? _selectedAssetId;
  String? _sessionId;
  AndroidEncodedVideoFrame? _lastFrame;
  FrameCancellation? _activeCancellation;
  Future<void>? _pendingPull;
  int _requestSequence = 0;
  int _receivedFrames = 0;
  int? _lastPtsUs;
  int? _lastPtsDeltaUs;
  double? _lastPullLatencyMs;
  bool _isStarting = false;
  bool _isRunning = false;
  bool _requestInFlight = false;
  String _status = 'Idle';
  String? _error;

  bool get _hasSession => _sessionId != null;

  double? get _observedFps {
    if (_arrivalTimesUs.length < 2) return null;
    final span = _arrivalTimesUs.last - _arrivalTimesUs.first;
    if (span <= 0) return null;
    return (_arrivalTimesUs.length - 1) * 1000000 / span;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _selectedAssetId =
        widget.videoAssets.isEmpty ? null : widget.videoAssets.first.id;
    _ticker = createTicker(_onVsync);
  }

  void _onVsync(Duration _) {
    if (!_isRunning || _requestInFlight || !_hasSession) return;
    _pendingPull = _pullNextFrame();
  }

  Future<void> _start() async {
    final assetId = _selectedAssetId;
    if (assetId == null || _isStarting || _hasSession) return;

    final sessionId = 'diagnostic-$assetId-'
        '${DateTime.now().microsecondsSinceEpoch}';
    setState(() {
      _isStarting = true;
      _status = 'Opening MediaCodec session…';
      _error = null;
    });

    try {
      await widget.provider.openPlaybackSession(
        assetId: assetId,
        sessionId: sessionId,
      );
      if (!mounted) {
        await widget.provider.closePlaybackSession(sessionId);
        return;
      }
      _sessionId = sessionId;
      _elapsed
        ..reset()
        ..start();
      setState(() {
        _isStarting = false;
        _isRunning = true;
        _status = 'Decoding sequential frames';
      });
      _ticker.start();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isStarting = false;
        _isRunning = false;
        _status = 'Open failed';
        _error = error.toString();
      });
    }
  }

  Future<void> _pullNextFrame() async {
    final sessionId = _sessionId;
    if (sessionId == null || _requestInFlight) return;

    _requestInFlight = true;
    final cancellation = FrameCancellation();
    _activeCancellation = cancellation;
    final requestId = '$sessionId-${++_requestSequence}';
    final latency = Stopwatch()..start();

    try {
      final result = await widget.provider.nextPlaybackFrame(
        sessionId: sessionId,
        requestId: requestId,
        cancellation: cancellation,
      );
      latency.stop();

      if (!mounted || sessionId != _sessionId || cancellation.isCancelled) {
        result?.frame?.dispose();
        return;
      }
      if (result == null) return;
      if (result.isEndOfStream) {
        _ticker.stop();
        setState(() {
          _isRunning = false;
          _status = 'End of stream';
          _lastPullLatencyMs = latency.elapsedMicroseconds / 1000;
        });
        return;
      }

      final frame = result.frame;
      if (frame == null) return;
      if (frame is! AndroidEncodedVideoFrame) {
        frame.dispose();
        throw StateError('Playback diagnostics requires the JPEG compatibility provider.');
      }
      final previousFrame = _lastFrame;
      final previousPts = _lastPtsUs;
      final arrivalUs = _elapsed.elapsedMicroseconds;
      setState(() {
        _lastFrame = frame;
        _receivedFrames++;
        _lastPtsUs = frame.presentationTimeMicroseconds;
        _lastPtsDeltaUs = previousPts == null
            ? null
            : frame.presentationTimeMicroseconds - previousPts;
        _lastPullLatencyMs = latency.elapsedMicroseconds / 1000;
        _arrivalTimesUs.add(arrivalUs);
        while (_arrivalTimesUs.length > 60) {
          _arrivalTimesUs.removeAt(0);
        }
        _status = 'Receiving frames';
      });
      previousFrame?.dispose();
    } catch (error) {
      if (!mounted || sessionId != _sessionId) return;
      _ticker.stop();
      setState(() {
        _isRunning = false;
        _status = 'Decode failed';
        _error = error.toString();
        _lastPullLatencyMs = latency.elapsedMicroseconds / 1000;
      });
    } finally {
      _activeCancellation = null;
      _requestInFlight = false;
    }
  }

  Future<void> _seekAhead() async {
    final sessionId = _sessionId;
    if (sessionId == null || _requestInFlight) return;

    final wasRunning = _isRunning;
    _ticker.stop();
    setState(() => _status = 'Seeking within persistent session…');
    try {
      await widget.provider.seekPlaybackSession(
        sessionId: sessionId,
        timeMicroseconds: math.max(0, (_lastPtsUs ?? 0) + 1000000),
      );
      if (!mounted || sessionId != _sessionId) return;
      _arrivalTimesUs.clear();
      setState(() {
        _status = 'Seek completed; awaiting next frame';
        _lastPtsDeltaUs = null;
      });
      if (wasRunning) _ticker.start();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _status = 'Seek failed';
        _error = error.toString();
      });
    }
  }

  Future<void> _stop() async {
    final sessionId = _sessionId;
    if (sessionId == null) return;

    _ticker.stop();
    _activeCancellation?.cancel();
    if (mounted) {
      setState(() {
        _isRunning = false;
        _status = 'Closing decoder session…';
      });
    }

    try {
      await _pendingPull;
    } catch (_) {
      // The session still needs its deterministic close attempt.
    }
    try {
      await widget.provider.closePlaybackSession(sessionId);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString();
          _status = 'Session close failed';
        });
      }
    }

    if (!mounted) return;
    _sessionId = null;
    _elapsed.stop();
    _lastFrame?.dispose();
    setState(() {
      _lastFrame = null;
      _isRunning = false;
      _isStarting = false;
      _status = 'Stopped; session released';
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      unawaited(_stop());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker
      ..stop()
      ..dispose();
    _activeCancellation?.cancel();
    _lastFrame?.dispose();

    final sessionId = _sessionId;
    final pending = _pendingPull;
    if (sessionId != null) {
      unawaited(() async {
        try {
          await pending;
        } catch (_) {
          // Continue to session cleanup.
        }
        try {
          await widget.provider.closePlaybackSession(sessionId);
        } catch (_) {
          // The parent provider may already be disposing its sessions.
        }
      }());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    AssetReference? selectedAsset;
    for (final asset in widget.videoAssets) {
      if (asset.id == _selectedAssetId) {
        selectedAsset = asset;
        break;
      }
    }
    final fps = _observedFps;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 20),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.82,
          ),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'PERSISTENT DECODER DIAGNOSTICS',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.0,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: translateUiText('Close diagnostics'),
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const Text(
                  'Eksperimen decoder MediaCodec berkelanjutan. Ini tidak '
                  'mengaktifkan tombol Play editor.',
                  style: TextStyle(color: Colors.white54, fontSize: 11),
                ),
                const SizedBox(height: 14),
                if (widget.videoAssets.isEmpty)
                  const Text(
                    'Belum ada video terimpor untuk diuji.',
                    style: TextStyle(color: Colors.white70),
                  )
                else
                  DropdownButtonFormField<String>(
                    value: _selectedAssetId,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: translateUiText('Video source'),
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final asset in widget.videoAssets)
                        DropdownMenuItem(
                          value: asset.id,
                          child: Text(
                            asset.displayName?.trim().isNotEmpty == true
                                ? asset.displayName!
                                : asset.id,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: _hasSession || _isStarting
                        ? null
                        : (value) => setState(() {
                              _selectedAssetId = value;
                              _error = null;
                            }),
                  ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: widget.videoAssets.isEmpty ||
                                _isStarting ||
                                _hasSession
                            ? null
                            : _start,
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: Text(_isStarting ? 'Opening…' : 'Start test'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _hasSession ? _stop : null,
                        icon: const Icon(Icons.stop_rounded),
                        label: const Text('Stop / release'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed:
                        _hasSession && !_requestInFlight ? _seekAhead : null,
                    icon: const Icon(Icons.fast_forward_rounded, size: 18),
                    label: const Text('Seek +1 second in same session'),
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(minHeight: 48),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.045),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('STATUS  •  $_status'),
                      if (_error != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          _error!,
                          style: const TextStyle(
                            color: Colors.redAccent,
                            fontSize: 11,
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 18,
                        runSpacing: 8,
                        children: [
                          _metric('Frames', '$_receivedFrames'),
                          _metric(
                            'Observed FPS',
                            fps == null ? '—' : fps.toStringAsFixed(1),
                          ),
                          _metric(
                            'Pull latency',
                            _lastPullLatencyMs == null
                                ? '—'
                                : '${_lastPullLatencyMs!.toStringAsFixed(1)} ms',
                          ),
                          _metric(
                            'Output PTS',
                            _lastPtsUs == null ? '—' : '$_lastPtsUs µs',
                          ),
                          _metric(
                            'PTS delta',
                            _lastPtsDeltaUs == null
                                ? '—'
                                : '$_lastPtsDeltaUs µs',
                          ),
                          _metric(
                            'In-flight',
                            _requestInFlight ? 'yes' : 'no',
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  height: 190,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Colors.black,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: _lastFrame == null
                      ? const Text(
                          'Decoded frame preview',
                          style: TextStyle(color: Colors.white38),
                        )
                      : ClipRRect(
                          borderRadius: BorderRadius.circular(11),
                          child: Image.memory(
                            _lastFrame!.encodedBytes,
                            fit: BoxFit.contain,
                            gaplessPlayback: true,
                            filterQuality: FilterQuality.low,
                            errorBuilder: (_, __, ___) => const Text(
                              'Frame image could not be presented',
                              style: TextStyle(color: Colors.redAccent),
                            ),
                          ),
                        ),
                ),
                if (selectedAsset != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    selectedAsset.displayName ?? selectedAsset.id,
                    style: const TextStyle(
                      color: Colors.white38,
                      fontSize: 10,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _metric(String label, String value) => SizedBox(
        width: 105,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(color: Colors.white38, fontSize: 10),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      );
}
