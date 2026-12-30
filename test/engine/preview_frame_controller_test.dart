import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frame/domain/project_model.dart';
import 'package:flutter_frame/engine/frame_pipeline.dart';
import 'package:flutter_frame/engine/preview_frame_controller.dart';

void main() {
  group('PreviewFrameController', () {
    test('maps project frames through the rational timebase', () async {
      final provider = _PendingFrameProvider();
      final controller = PreviewFrameController(frameProvider: provider);
      final project = _videoProject(
        frameRateNumerator: 30000,
        frameRateDenominator: 1001,
      );

      controller.synchronize(project: project, timelineFrame: 30);

      expect(provider.tickets, hasLength(1));
      expect(
        provider.tickets.single.request.sourceTimeMicroseconds,
        1001000,
      );

      final frame = _TestDecodedFrame();
      provider.complete(provider.tickets.single, frame);
      await Future<void>.delayed(Duration.zero);
      expect(controller.frameForClip('clip-video')?.frame, same(frame));

      controller.dispose();
      await Future<void>.delayed(Duration.zero);
      expect(frame.disposed, isTrue);
      expect(provider.disposed, isTrue);
    });

    test('disposes a stale result after a newer scrub request', () async {
      final provider = _PendingFrameProvider();
      final controller = PreviewFrameController(frameProvider: provider);
      final project = _videoProject();

      controller.synchronize(project: project, timelineFrame: 0);
      final firstTicket = provider.tickets.single;

      controller.synchronize(project: project, timelineFrame: 1);
      expect(provider.tickets, hasLength(1));
      expect(firstTicket.cancellation.isCancelled, isTrue);

      final staleFrame = _TestDecodedFrame();
      provider.complete(firstTicket, staleFrame);
      await Future<void>.delayed(Duration.zero);
      expect(staleFrame.disposed, isTrue);
      expect(controller.frameForClip('clip-video'), isNull);
      expect(provider.tickets, hasLength(2));
      final secondTicket = provider.tickets.last;

      final currentFrame = _TestDecodedFrame();
      provider.complete(secondTicket, currentFrame);
      await Future<void>.delayed(Duration.zero);
      expect(controller.frameForClip('clip-video')?.frame, same(currentFrame));
      expect(currentFrame.disposed, isFalse);

      controller.dispose();
      expect(currentFrame.disposed, isTrue);
    });

    test('releases frames when a clip leaves the active composition', () async {
      final provider = _PendingFrameProvider();
      final controller = PreviewFrameController(frameProvider: provider);
      final project = _videoProject(clipDuration: 10);

      controller.synchronize(project: project, timelineFrame: 0);
      final ticket = provider.tickets.single;
      final frame = _TestDecodedFrame();
      provider.complete(ticket, frame);
      await Future<void>.delayed(Duration.zero);
      expect(controller.frameForClip('clip-video'), isNotNull);

      controller.synchronize(project: project, timelineFrame: 10);
      expect(controller.frameForClip('clip-video'), isNull);
      expect(frame.disposed, isTrue);

      controller.dispose();
    });

    test('evicts decoded frames when the resident byte budget is exceeded',
        () async {
      final provider = _PendingFrameProvider();
      final controller = PreviewFrameController(
        frameProvider: provider,
        maxRetainedFrameBytes: 3,
      );

      controller.synchronize(
        project: _videoProject(),
        timelineFrame: 0,
      );
      final frame = _TestDecodedFrame();
      provider.complete(provider.tickets.single, frame);
      await Future<void>.delayed(Duration.zero);

      expect(frame.disposed, isTrue);
      expect(controller.frameForClip('clip-video'), isNull);
      expect(controller.metrics.residentFrameBytes, 0);
      expect(controller.metrics.peakResidentFrameBytes, 4);
      expect(controller.metrics.evictedFrames, 1);

      controller.dispose();
    });

    test('keeps the last valid frame while a replacement is decoding',
        () async {
      final provider = _PendingFrameProvider();
      final controller = PreviewFrameController(frameProvider: provider);
      final project = _videoProject();

      controller.synchronize(project: project, timelineFrame: 0);
      final firstTicket = provider.tickets.single;
      final firstFrame = _TestDecodedFrame();
      provider.complete(firstTicket, firstFrame);
      await Future<void>.delayed(Duration.zero);

      controller.synchronize(project: project, timelineFrame: 1);
      expect(controller.frameForClip('clip-video')?.frame, same(firstFrame));
      expect(firstFrame.disposed, isFalse);

      final replacementTicket = provider.tickets.last;
      final replacementFrame = _TestDecodedFrame();
      provider.complete(replacementTicket, replacementFrame);
      await Future<void>.delayed(Duration.zero);
      expect(firstFrame.disposed, isTrue);
      expect(
        controller.frameForClip('clip-video')?.frame,
        same(replacementFrame),
      );

      controller.dispose();
      expect(replacementFrame.disposed, isTrue);
    });
  });
}

EditorProject _videoProject({
  int frameRateNumerator = 30,
  int frameRateDenominator = 1,
  int clipDuration = 60,
}) {
  return EditorProject(
    id: 'project-preview',
    name: 'Preview project',
    width: 1080,
    height: 1920,
    frameRateNumerator: frameRateNumerator,
    frameRateDenominator: frameRateDenominator,
    durationFrames: 90,
    assets: const [
      AssetReference(
        id: 'asset-video',
        uri: '/private/video.mp4',
        kind: TrackKind.video,
      ),
    ],
    tracks: [
      TimelineTrack(
        id: 'track-video',
        name: 'Video',
        kind: TrackKind.video,
        clips: [
          TimelineClip(
            id: 'clip-video',
            startFrame: 0,
            durationFrames: clipDuration,
            assetId: 'asset-video',
          ),
        ],
      ),
    ],
  );
}

class _PendingFrameProvider implements FrameProvider {
  final List<FrameTicket> tickets = <FrameTicket>[];
  final Map<FrameTicket, Completer<FrameResult?>> _pending = {};
  bool disposed = false;

  @override
  Future<FrameResult?> decode(FrameTicket ticket) {
    tickets.add(ticket);
    final completer = Completer<FrameResult?>();
    _pending[ticket] = completer;
    return completer.future;
  }

  void complete(FrameTicket ticket, _TestDecodedFrame frame) {
    _pending.remove(ticket)!.complete(
      FrameResult(
        ticket: ticket,
        frame: frame,
        decodeLatency: const Duration(milliseconds: 4),
      ),
    );
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

class _TestDecodedFrame implements DecodedVideoFrame {
  bool disposed = false;

  @override
  int get presentationTimeMicroseconds => 0;

  @override
  bool get hasExactPresentationTimestamp => true;

  @override
  int get estimatedBytes => 4;

  @override
  void dispose() {
    disposed = true;
  }
}
