import 'package:flutter/material.dart' hide Text;

import '../l10n/indonesian_text.dart';

import '../engine/persistent_preview_playback_controller.dart';

/// Live metrics for the feature-gated integrated persistent Preview test.
class PersistentPreviewPlaybackSheet extends StatelessWidget {
  const PersistentPreviewPlaybackSheet({
    super.key,
    required this.controller,
    required this.onStop,
    required this.onSeekForward,
  });

  final PersistentPreviewPlaybackController controller;
  final VoidCallback onStop;
  final VoidCallback onSeekForward;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          final m = controller.snapshot;
          String fps(double? value) =>
              value == null ? '—' : value.toStringAsFixed(1);
          String ms(int? value) =>
              value == null ? '—' : (value / 1000).toStringAsFixed(1);
          return Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 20),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'PERSISTENT PREVIEW • PHASE 4.7',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: translateUiText('Stop and close'),
                        onPressed: onStop,
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  Text(
                    m.error ??
                        (m.isAtEndOfStream
                            ? 'End of stream'
                            : m.isRunning
                                ? 'Scheduler + MediaCodec + Preview active'
                                : m.isOpening
                                    ? 'Opening persistent decoder…'
                                    : 'Playback stopped'),
                    style: const TextStyle(color: Colors.white60, fontSize: 11),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 18,
                    runSpacing: 10,
                    children: [
                      _metric('Pull FPS', fps(m.pullFps)),
                      _metric('Preview publish FPS', fps(m.previewPublishFps)),
                      _metric('Frames received', m.receivedFrames.toString()),
                      _metric('Preview builds', m.publishedFrames.toString()),
                      _metric('Late frames', m.lateFrames.toString()),
                      _metric('Dropped late', m.droppedLateFrames.toString()),
                      _metric('PTS gap events', m.ptsGapEvents.toString()),
                      _metric('Out of order', m.outOfOrderFrames.toString()),
                      _metric('Last pull', ms(m.lastPullLatencyUs) + ' ms'),
                      _metric('Max lateness', ms(m.maxLatenessUs) + ' ms'),
                      _metric('Avg lateness', ms(m.averageLatenessUs) + ' ms'),
                      _metric('Last PTS', m.lastPtsUs == null ? '—' : m.lastPtsUs.toString() + ' µs'),
                      _metric('PTS delta', m.lastPtsDeltaUs == null ? '—' : m.lastPtsDeltaUs.toString() + ' µs'),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: m.isRunning ? onSeekForward : null,
                      icon: const Icon(Icons.forward_10_rounded),
                      label: const Text('Seek +1 second in same decoder session'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Preview publish FPS dihitung dari frame yang masuk ke Preview lalu melewati callback post-frame Flutter. Ini bukan pengukuran scanout fisik layar. Tombol Play produksi tetap terkunci.',
                    style: TextStyle(color: Colors.white38, fontSize: 10),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: onStop,
                      icon: const Icon(Icons.stop_rounded),
                      label: const Text('Stop playback and release decoder'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _metric(String label, String value) => SizedBox(
        width: 135,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(color: Colors.white38, fontSize: 10)),
            const SizedBox(height: 2),
            Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          ],
        ),
      );
}