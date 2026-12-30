import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

import '../domain/project_model.dart';
import 'frame_decode_queue.dart';
import 'frame_pipeline.dart';

/// Coordinates random-access video frames displayed by the editor Preview.
///
/// The canonical project frame determines which clips are active and which
/// source frame each clip needs. Obsolete results are never published.
class PreviewFrameController extends ChangeNotifier {
  PreviewFrameController({
    required FrameProvider frameProvider,
    this.maxRetainedFrameBytes = 32 * 1024 * 1024,
  }) : _frameProvider = frameProvider {
    if (maxRetainedFrameBytes <= 0) {
      throw ArgumentError.value(maxRetainedFrameBytes, 'maxRetainedFrameBytes');
    }
  }

  final FrameProvider _frameProvider;
  final int maxRetainedFrameBytes;
  final FrameRequestGate _requestGate = FrameRequestGate();
  final FrameDecodeQueue _decodeQueue = FrameDecodeQueue(maxPendingRequests: 8);
  final PlaybackMetrics _metrics = PlaybackMetrics();
  final LinkedHashMap<String, FrameResult> _frames =
      LinkedHashMap<String, FrameResult>();
  final Map<String, Object> _errors = <String, Object>{};
  final Map<String, DecodedVideoFrame> _persistentFrames = <String, DecodedVideoFrame>{};
  final Set<String> _persistentPlaybackClipIds = <String>{};

  Map<String, _PreviewFrameTarget> _targets =
      <String, _PreviewFrameTarget>{};
  String? _projectId;
  bool _disposed = false;

  /// Frame currently rendered for a clip, preferring the persistent stream
  /// while that clip is owned by the integrated playback controller.
  DecodedVideoFrame? displayedFrameForClip(String clipId) {
    final persistent = _persistentFrames[clipId];
    if (persistent != null) return persistent;
    return frameForClip(clipId)?.frame;
  }

  bool isPersistentPlaybackClip(String clipId) =>
      _persistentPlaybackClipIds.contains(clipId);

  /// Reserves a clip for the persistent stream or returns it to random-access
  /// seek/scrub decoding. The stream owns each frame passed to
  /// [presentPersistentPlaybackFrame].
  void setPersistentPlaybackClip(String clipId, {required bool active}) {
    if (_disposed || clipId.trim().isEmpty) return;
    if (active) {
      _persistentPlaybackClipIds.add(clipId);
    } else {
      _persistentPlaybackClipIds.remove(clipId);
      _persistentFrames.remove(clipId)?.dispose();
    }
    _requestGate.invalidate();
    _frames.remove(clipId)?.dispose();
    _targets.remove(clipId);
    _refreshResidentFrameMetrics();
    notifyListeners();
  }

  /// Takes ownership of the next persistent-stream frame and replaces the
  /// previous frame for this clip without retaining an unbounded history.
  void presentPersistentPlaybackFrame({
    required String clipId,
    required DecodedVideoFrame frame,
  }) {
    if (_disposed || !_persistentPlaybackClipIds.contains(clipId)) {
      frame.dispose();
      return;
    }
    final previous = _persistentFrames[clipId];
    _persistentFrames[clipId] = frame;
    previous?.dispose();
    _refreshResidentFrameMetrics();
    notifyListeners();
  }

  FrameResult? frameForClip(String clipId) {
    final frame = _frames.remove(clipId);
    if (frame != null) _frames[clipId] = frame;
    return frame;
  }

  Object? errorForClip(String clipId) => _errors[clipId];
  PlaybackMetricsSnapshot get metrics => _metrics.snapshot;
  FrameDecodeQueueSnapshot get decodeQueueMetrics => _decodeQueue.snapshot;

  /// Resolves current video layers and requests their nearest source frames.
  ///
  /// Frame-to-time conversion happens only at the decoder boundary and uses
  /// the project's rational FPS. The Android decoder returns the actual output
  /// PTS selected nearest to that source time.
  void synchronize({
    required EditorProject project,
    required int timelineFrame,
  }) {
    if (_disposed) return;
    if (timelineFrame < 0) {
      throw ArgumentError.value(timelineFrame, 'timelineFrame');
    }

    final sessionChanged = _projectId != project.id;
    if (sessionChanged) {
      _requestGate.beginSession(project.id);
      _projectId = project.id;
      _releaseAllFrames();
      _targets = <String, _PreviewFrameTarget>{};
      _errors.clear();
    }

    final assetsById = <String, AssetReference>{
      for (final asset in project.assets) asset.id: asset,
    };
    final desired = <String, _PreviewFrameTarget>{};
    if (timelineFrame < project.durationFrames) {
      for (final evaluated in project.evaluateAtFrame(timelineFrame)) {
        if (evaluated.track.kind != TrackKind.video) continue;
        final assetId = evaluated.clip.assetId;
        if (assetId == null) continue;
        final asset = assetsById[assetId];
        if (asset == null ||
            asset.kind != TrackKind.video ||
            asset.uri.trim().isEmpty) {
          continue;
        }
        desired[evaluated.clip.id] = _PreviewFrameTarget(
          assetId: asset.id,
          sourcePath: asset.uri,
          sourceFrame: evaluated.sourceFrame,
          sourceTimeMicroseconds: _sourceFrameToMicroseconds(
            evaluated.sourceFrame,
            project.frameRateNumerator,
            project.frameRateDenominator,
          ),
        );
      }
    }

    if (_sameTargets(_targets, desired)) return;

    if (!sessionChanged) {
      // A scrub/seek invalidates older requests across the current composition.
      // Completed frames remain visible until their replacements are ready.
      _requestGate.invalidate();
    }
    final previousTargets = _targets;
    _targets = desired;

    // Keep a previous frame only when it still belongs to the same imported
    // source. A clip ID may survive a source replacement in an edited project.
    final obsoleteFrameIds = _frames.keys.where((clipId) {
      final previousTarget = previousTargets[clipId];
      final nextTarget = desired[clipId];
      return nextTarget == null ||
          previousTarget == null ||
          previousTarget.assetId != nextTarget.assetId ||
          previousTarget.sourcePath != nextTarget.sourcePath;
    }).toList(growable: false);
    for (final clipId in obsoleteFrameIds) {
      _frames.remove(clipId)?.dispose();
      _errors.remove(clipId);
    }
    _refreshResidentFrameMetrics();

    for (final entry in desired.entries) {
      final clipId = entry.key;
      final target = entry.value;
      if (_persistentPlaybackClipIds.contains(clipId)) continue;
      final existing = _frames[clipId];
      if (existing != null &&
          existing.ticket.request.assetId == target.assetId &&
          existing.ticket.request.sourceFrame == target.sourceFrame &&
          existing.ticket.request.sourceTimeMicroseconds ==
              target.sourceTimeMicroseconds) {
        continue;
      }

      final ticket = _requestGate.issue(
        clipId: clipId,
        assetId: target.assetId,
        timelineFrame: timelineFrame,
        sourceFrame: target.sourceFrame,
        sourceTimeMicroseconds: target.sourceTimeMicroseconds,
      );
      _metrics.recordRequest();
      _decodeQueue.enqueue(
        ticket: ticket,
        priority: FrameDecodePriority.visibleFrame,
        decode: () => _decode(ticket),
        onDiscarded: () {
          _requestGate.cancel(ticket);
          _metrics.recordCancelled();
        },
      );
    }

    notifyListeners();
  }

  Future<void> _decode(FrameTicket ticket) async {
    final clipId = ticket.request.clipId;
    FrameResult? result;
    try {
      result = await _frameProvider.decode(ticket);
    } catch (error) {
      if (_requestGate.finish(ticket)) {
        _errors[clipId] = error;
        _metrics.recordDropped();
        debugPrint(
          '[FlutterFramePreview] controller_error '
          'clip=$clipId timeline_frame=${ticket.request.timelineFrame} '
          'source_frame=${ticket.request.sourceFrame} error=$error',
        );
        notifyListeners();
      } else {
        _metrics.recordStale();
        debugPrint(
          '[FlutterFramePreview] controller_error_stale '
          'clip=$clipId sequence=${ticket.request.sequence} error=$error',
        );
      }
      return;
    }

    if (result == null) {
      _metrics.recordCancelled();
      if (_requestGate.finish(ticket)) {
        debugPrint(
          '[FlutterFramePreview] controller_cancelled '
          'clip=$clipId timeline_frame=${ticket.request.timelineFrame} '
          'sequence=${ticket.request.sequence}',
        );
        notifyListeners();
      }
      return;
    }

    if (!identical(result.ticket, ticket)) {
      result.dispose();
      if (_requestGate.finish(ticket)) {
        _errors[clipId] = StateError(
          'Frame provider returned a result for a different request.',
        );
        _metrics.recordDropped();
        notifyListeners();
      }
      return;
    }

    if (!_requestGate.finish(ticket)) {
      result.dispose();
      _metrics.recordStale();
      debugPrint(
        '[FlutterFramePreview] stale_result_discarded '
        'clip=$clipId timeline_frame=${ticket.request.timelineFrame} '
        'sequence=${ticket.request.sequence}',
      );
      return;
    }

    final previous = _frames.remove(clipId);
    _frames[clipId] = result;
    _errors.remove(clipId);
    previous?.dispose();
    _metrics.recordDecodeLatency(result.decodeLatency);
    _metrics.recordPresented();
    _evictFramesToBudget(protectedClipId: clipId);
    debugPrint(
      '[FlutterFramePreview] frame_accepted '
      'clip=$clipId timeline_frame=${ticket.request.timelineFrame} '
      'source_frame=${ticket.request.sourceFrame} '
      'pts_us=${result.frame.presentationTimeMicroseconds} '
      'decode_ms=${result.decodeLatency.inMilliseconds}',
    );
    notifyListeners();
  }

  bool _sameTargets(
    Map<String, _PreviewFrameTarget> left,
    Map<String, _PreviewFrameTarget> right,
  ) {
    if (left.length != right.length) return false;
    for (final entry in right.entries) {
      if (left[entry.key] != entry.value) return false;
    }
    return true;
  }

  int _sourceFrameToMicroseconds(int frame, int numerator, int denominator) {
    if (frame < 0 || numerator <= 0 || denominator <= 0) {
      throw ArgumentError('Invalid source frame or project frame rate.');
    }
    return frame * Duration.microsecondsPerSecond * denominator ~/ numerator;
  }

  void _refreshResidentFrameMetrics() {
    final randomAccessBytes = _frames.values.fold<int>(
      0,
      (total, result) => total + result.frame.estimatedBytes,
    );
    final persistentBytes = _persistentFrames.values.fold<int>(
      0,
      (total, frame) => total + frame.estimatedBytes,
    );
    final bytes = randomAccessBytes + persistentBytes;
    _metrics.setResidentFrameBytes(bytes);
  }

  void _evictFramesToBudget({required String protectedClipId}) {
    final persistentBytes = _persistentFrames.values.fold<int>(
      0,
      (total, frame) => total + frame.estimatedBytes,
    );
    var residentBytes = persistentBytes + _frames.values.fold<int>(
      0,
      (total, result) => total + result.frame.estimatedBytes,
    );
    _metrics.setResidentFrameBytes(residentBytes);
    while (residentBytes > maxRetainedFrameBytes && _frames.isNotEmpty) {
      final candidateId = _frames.keys.firstWhere(
        (clipId) => clipId != protectedClipId,
        orElse: () => protectedClipId,
      );
      final evicted = _frames.remove(candidateId);
      if (evicted == null) break;
      final releasedBytes = evicted.frame.estimatedBytes;
      evicted.dispose();
      residentBytes -= releasedBytes;
      if (residentBytes < 0) residentBytes = 0;
      _metrics.recordEvicted();
    }
    _metrics.setResidentFrameBytes(residentBytes);
  }

  void _releaseAllFrames() {
    for (final frame in _frames.values) {
      frame.dispose();
    }
    for (final frame in _persistentFrames.values) {
      frame.dispose();
    }
    _persistentFrames.clear();
    _persistentPlaybackClipIds.clear();
    _frames.clear();
    _metrics.setResidentFrameBytes(0);
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _requestGate.dispose();
    _releaseAllFrames();
    _errors.clear();
    unawaited(
      _decodeQueue
          .dispose()
          .then((_) => _frameProvider.dispose())
          .catchError((Object _) {}),
    );
    super.dispose();
  }
}

class _PreviewFrameTarget {
  const _PreviewFrameTarget({
    required this.assetId,
    required this.sourcePath,
    required this.sourceFrame,
    required this.sourceTimeMicroseconds,
  });

  final String assetId;
  final String sourcePath;
  final int sourceFrame;
  final int sourceTimeMicroseconds;

  @override
  bool operator ==(Object other) =>
      other is _PreviewFrameTarget &&
      assetId == other.assetId &&
      sourcePath == other.sourcePath &&
      sourceFrame == other.sourceFrame &&
      sourceTimeMicroseconds == other.sourceTimeMicroseconds;

  @override
  int get hashCode =>
      Object.hash(assetId, sourcePath, sourceFrame, sourceTimeMicroseconds);
}
