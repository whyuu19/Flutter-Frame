import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frame/engine/android_frame_provider.dart';
import 'package:flutter_frame/engine/frame_pipeline.dart';
import 'package:flutter_frame/engine/persistent_preview_playback_controller.dart';
import 'package:flutter_frame/engine/playback_scheduler.dart';
import 'package:flutter_frame/engine/preview_frame_controller.dart';

class _ManualClock implements MonotonicClock {
  int _now = 0;
  @override
  int get nowMicroseconds => _now;
  void elapse(Duration duration) => _now += duration.inMicroseconds;
}

class _NoopFrameProvider implements FrameProvider {
  @override
  Future<FrameResult?> decode(FrameTicket ticket) async => null;
  @override
  Future<void> dispose() async {}
}

class _FakePlaybackSource implements PersistentPlaybackFrameSource {
  final List<String> calls = <String>[];
  bool opened = false;
  bool closed = false;
  int nextIndex = 0;
  int? blockAtIndex;
  int? endAfterIndex;
  Completer<AndroidPlaybackFrameResult?>? blockedPull;
  bool blockSeek = false;
  final Completer<void> seekStarted = Completer<void>();
  final Completer<void> seekGate = Completer<void>();

  @override
  Future<void> openPlaybackSession({
    required String assetId,
    required String sessionId,
    int startTimeMicroseconds = 0,
  }) async {
    calls.add('open');
    opened = true;
  }

  @override
  Future<AndroidPlaybackFrameResult?> nextPlaybackFrame({
    required String sessionId,
    required String requestId,
    required FrameCancellation cancellation,
  }) async {
    calls.add('next');
    if (cancellation.isCancelled) return null;
    final index = nextIndex++;
    if (endAfterIndex == index) {
      return const AndroidPlaybackFrameResult(isEndOfStream: true);
    }
    if (blockAtIndex == index) {
      blockedPull = Completer<AndroidPlaybackFrameResult?>();
      return blockedPull!.future;
    }
    return _frame(index);
  }

  void releaseBlockedFrame() {
    blockedPull!.complete(_frame(blockAtIndex!));
    blockAtIndex = null;
    blockedPull = null;
  }

  AndroidPlaybackFrameResult _frame(int index) =>
      AndroidPlaybackFrameResult(
        frame: AndroidEncodedVideoFrame(
          encodedBytes: Uint8List.fromList(<int>[index & 0xff, 1, 2, 3]),
          presentationTimeMicroseconds: index * 33333,
          hasExactPresentationTimestamp: true,
          width: 2,
          height: 2,
        ),
      );

  @override
  Future<void> seekPlaybackSession({
    required String sessionId,
    required int timeMicroseconds,
  }) async {
    calls.add('seek');
    if (blockSeek) {
      if (!seekStarted.isCompleted) seekStarted.complete();
      await seekGate.future;
    }
  }

  void releaseSeek() {
    seekGate.complete();
    blockSeek = false;
  }

  @override
  Future<void> closePlaybackSession(String sessionId) async {
    calls.add('close');
    closed = true;
  }
}

void main() {
  group('PersistentPreviewPlaybackController', () {
    test('connects decoder, scheduler and Preview with bounded frame ownership', () async {
      final clock = _ManualClock();
      final source = _FakePlaybackSource();
      final preview = PreviewFrameController(frameProvider: _NoopFrameProvider());
      final positions = <PlaybackSnapshot>[];
      final controller = PersistentPreviewPlaybackController(
        source: source,
        preview: preview,
        clock: clock,
        onPosition: positions.add,
      );

      await controller.start(
        clipId: 'clip-a',
        assetId: 'asset-a',
        clipStartFrame: 0,
        clipEndFrame: 20,
        initialTimelineFrame: 0,
        sourceFrameAtStart: 0,
        frameRateNumerator: 30,
        frameRateDenominator: 1,
        projectDurationFrames: 60,
      );
      await Future<void>.delayed(Duration.zero);

      expect(source.opened, isTrue);
      expect(controller.isRunning, isTrue);
      expect(source.calls.where((call) => call == 'open'), hasLength(1));
      expect(preview.isPersistentPlaybackClip('clip-a'), isTrue);
      expect(preview.displayedFrameForClip('clip-a'), isNotNull);
      expect(controller.snapshot.receivedFrames, greaterThanOrEqualTo(1));

      controller.recordPreviewFrameSubmitted();
      expect(controller.snapshot.publishedFrames, 1);
      clock.elapse(const Duration(milliseconds: 34));
      expect(controller.onVsync(), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(preview.displayedFrameForClip('clip-a'), isNotNull);
      expect(controller.snapshot.receivedFrames, greaterThanOrEqualTo(2));
      expect(positions, isNotEmpty);

      await controller.seekToFrame(6);
      expect(controller.isRunning, isTrue);
      expect(source.calls.where((call) => call == 'open'), hasLength(1));
      expect(source.calls, contains('seek'));

      await controller.stop();
      expect(source.closed, isTrue);
      expect(preview.isPersistentPlaybackClip('clip-a'), isFalse);
      expect(preview.displayedFrameForClip('clip-a'), isNull);
      controller.dispose();
      preview.dispose();
    });

    test('publishes a late monotonic frame instead of starving Preview', () async {
      final clock = _ManualClock();
      final source = _FakePlaybackSource()..blockAtIndex = 1;
      final preview = PreviewFrameController(frameProvider: _NoopFrameProvider());
      final controller = PersistentPreviewPlaybackController(
        source: source,
        preview: preview,
        clock: clock,
        onPosition: (_) {},
      );

      await controller.start(
        clipId: 'clip-a',
        assetId: 'asset-a',
        clipStartFrame: 0,
        clipEndFrame: 20,
        initialTimelineFrame: 0,
        sourceFrameAtStart: 0,
        frameRateNumerator: 30,
        frameRateDenominator: 1,
        projectDurationFrames: 60,
      );
      await Future<void>.delayed(Duration.zero);
      expect(source.blockedPull, isNotNull);

      clock.elapse(const Duration(milliseconds: 100));
      expect(controller.onVsync(), isTrue);
      source.releaseBlockedFrame();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      final visible = preview.displayedFrameForClip('clip-a')
          as AndroidEncodedVideoFrame;
      expect(visible.encodedBytes.first, greaterThanOrEqualTo(1));
      expect(controller.snapshot.lateFrames, greaterThan(0));
      expect(controller.snapshot.droppedLateFrames, 0);

      await controller.stop();
      controller.dispose();
      preview.dispose();
    });

    test('stop waits for an active seek before closing the native session', () async {
      final source = _FakePlaybackSource();
      final preview = PreviewFrameController(frameProvider: _NoopFrameProvider());
      final controller = PersistentPreviewPlaybackController(
        source: source,
        preview: preview,
        onPosition: (_) {},
      );

      await controller.start(
        clipId: 'clip-seek-stop',
        assetId: 'asset-seek-stop',
        clipStartFrame: 0,
        clipEndFrame: 20,
        initialTimelineFrame: 0,
        sourceFrameAtStart: 0,
        frameRateNumerator: 30,
        frameRateDenominator: 1,
        projectDurationFrames: 60,
      );
      source.blockSeek = true;
      final seek = controller.seekToFrame(3);
      await source.seekStarted.future;
      final stop = controller.stop();
      await Future<void>.delayed(Duration.zero);
      expect(source.closed, isFalse);

      source.releaseSeek();
      await Future.wait<void>(<Future<void>>[seek, stop]);
      expect(source.closed, isTrue);
      expect(source.calls.last, 'close');
      expect(controller.isActive, isFalse);

      controller.dispose();
      preview.dispose();
    });
    test('stops the scheduler cleanly when the persistent decoder reaches EOS', () async {
      final source = _FakePlaybackSource()..endAfterIndex = 0;
      final preview = PreviewFrameController(frameProvider: _NoopFrameProvider());
      final controller = PersistentPreviewPlaybackController(
        source: source,
        preview: preview,
        onPosition: (_) {},
      );

      await controller.start(
        clipId: 'clip-eos',
        assetId: 'asset-eos',
        clipStartFrame: 0,
        clipEndFrame: 20,
        initialTimelineFrame: 0,
        sourceFrameAtStart: 0,
        frameRateNumerator: 30,
        frameRateDenominator: 1,
        projectDurationFrames: 60,
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.snapshot.isAtEndOfStream, isTrue);
      expect(controller.isRunning, isFalse);

      await controller.stop();
      expect(source.closed, isTrue);
      controller.dispose();
      preview.dispose();
    });
    test('stop cancels the in-flight pull and releases the session', () async {
      final source = _FakePlaybackSource()..blockAtIndex = 0;
      final preview = PreviewFrameController(frameProvider: _NoopFrameProvider());
      final controller = PersistentPreviewPlaybackController(
        source: source,
        preview: preview,
        onPosition: (_) {},
      );

      await controller.start(
        clipId: 'clip-a',
        assetId: 'asset-a',
        clipStartFrame: 0,
        clipEndFrame: 20,
        initialTimelineFrame: 0,
        sourceFrameAtStart: 0,
        frameRateNumerator: 30,
        frameRateDenominator: 1,
        projectDurationFrames: 60,
      );
      await Future<void>.delayed(Duration.zero);
      final stop = controller.stop();
      source.releaseBlockedFrame();
      await stop;
      expect(source.closed, isTrue);
      expect(controller.isActive, isFalse);
      expect(preview.isPersistentPlaybackClip('clip-a'), isFalse);

      controller.dispose();
      preview.dispose();
    });
  });
}