import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frame/engine/playback_frame_driver.dart';
import 'package:flutter_frame/engine/playback_scheduler.dart';

class _ManualClock implements MonotonicClock {
  int _now = 0;

  @override
  int get nowMicroseconds => _now;

  void elapse(Duration duration) {
    _now += duration.inMicroseconds;
  }
}

void main() {
  group('PlaybackFrameDriver', () {
    test('publishes frames only when a vsync observes a new frame', () {
      final clock = _ManualClock();
      final snapshots = <PlaybackSnapshot>[];
      final driver = PlaybackFrameDriver(
        scheduler: PlaybackScheduler(
          clock: clock,
          frameRateNumerator: 30,
          durationFrames: 300,
        ),
        onFrame: snapshots.add,
      );

      driver.play();
      expect(snapshots, hasLength(1));
      expect(snapshots.last.frame, 0);
      expect(driver.isRunning, isTrue);

      clock.elapse(const Duration(milliseconds: 5));
      expect(driver.onVsync(), isTrue);
      expect(snapshots, hasLength(1));

      clock.elapse(const Duration(milliseconds: 95));
      expect(driver.onVsync(), isTrue);
      expect(snapshots, hasLength(2));
      expect(snapshots.last.frame, 3);

      driver.dispose();
    });

    test('derives position from the monotonic anchor after irregular callbacks',
        () {
      final clock = _ManualClock();
      final snapshots = <PlaybackSnapshot>[];
      final driver = PlaybackFrameDriver(
        scheduler: PlaybackScheduler(
          clock: clock,
          frameRateNumerator: 30000,
          frameRateDenominator: 1001,
          durationFrames: 300000,
        ),
        onFrame: snapshots.add,
      );

      driver.play();
      clock.elapse(const Duration(milliseconds: 317));
      expect(driver.onVsync(), isTrue);
      expect(snapshots.last.frame, 9);

      clock.elapse(const Duration(seconds: 9, milliseconds: 683));
      expect(driver.onVsync(), isTrue);
      expect(snapshots.last.frame, 299);

      driver.dispose();
    });

    test('pause stops future frame callbacks and preserves position', () {
      final clock = _ManualClock();
      final snapshots = <PlaybackSnapshot>[];
      final driver = PlaybackFrameDriver(
        scheduler: PlaybackScheduler(
          clock: clock,
          frameRateNumerator: 30,
          durationFrames: 300,
        ),
        onFrame: snapshots.add,
      );

      driver.play();
      clock.elapse(const Duration(milliseconds: 500));
      driver.pause();

      expect(driver.isRunning, isFalse);
      expect(driver.snapshot.status, PlaybackStatus.paused);
      expect(driver.snapshot.frame, 15);
      final countAtPause = snapshots.length;

      clock.elapse(const Duration(seconds: 2));
      expect(driver.onVsync(), isFalse);
      expect(snapshots, hasLength(countAtPause));
      expect(driver.snapshot.frame, 15);

      driver.dispose();
    });

    test('automatically stops and publishes the last valid frame at end', () {
      final clock = _ManualClock();
      final snapshots = <PlaybackSnapshot>[];
      final driver = PlaybackFrameDriver(
        scheduler: PlaybackScheduler(
          clock: clock,
          frameRateNumerator: 30,
          durationFrames: 31,
        ),
        onFrame: snapshots.add,
      );

      driver.play();
      clock.elapse(const Duration(seconds: 2));
      expect(driver.onVsync(), isFalse);
      expect(driver.isRunning, isFalse);
      expect(driver.snapshot.status, PlaybackStatus.paused);
      expect(driver.snapshot.frame, 30);
      expect(snapshots.last.frame, 30);
      expect(snapshots.last.status, PlaybackStatus.paused);

      driver.dispose();
    });

    test('seek and speed changes preserve the active driver state', () {
      final clock = _ManualClock();
      final driver = PlaybackFrameDriver(
        scheduler: PlaybackScheduler(
          clock: clock,
          frameRateNumerator: 30,
          durationFrames: 300,
        ),
        onFrame: (_) {},
      );

      driver.play();
      clock.elapse(const Duration(seconds: 1));
      expect(driver.onVsync(), isTrue);
      expect(driver.snapshot.frame, 30);

      driver.seek(120);
      expect(driver.isRunning, isTrue);
      clock.elapse(const Duration(seconds: 1));
      expect(driver.onVsync(), isTrue);
      expect(driver.snapshot.frame, 150);

      driver.setSpeed(PlaybackSpeed(numerator: 1, denominator: 2));
      clock.elapse(const Duration(seconds: 1));
      expect(driver.onVsync(), isTrue);
      expect(driver.snapshot.frame, 165);

      driver.dispose();
    });

    test('resume from the end restarts at frame zero', () {
      final clock = _ManualClock();
      final driver = PlaybackFrameDriver(
        scheduler: PlaybackScheduler(
          clock: clock,
          frameRateNumerator: 30,
          durationFrames: 30,
        ),
        onFrame: (_) {},
      );

      driver.play();
      clock.elapse(const Duration(seconds: 2));
      expect(driver.onVsync(), isFalse);
      expect(driver.snapshot.frame, 29);

      driver.play();
      expect(driver.isRunning, isTrue);
      expect(driver.snapshot.frame, 0);

      driver.dispose();
    });

    test('stop resets to zero and dispose is idempotent', () {
      final clock = _ManualClock();
      final snapshots = <PlaybackSnapshot>[];
      final driver = PlaybackFrameDriver(
        scheduler: PlaybackScheduler(
          clock: clock,
          frameRateNumerator: 30,
          durationFrames: 300,
        ),
        onFrame: snapshots.add,
      );

      driver.play();
      clock.elapse(const Duration(seconds: 1));
      driver.onVsync();
      driver.stop();
      expect(driver.snapshot.frame, 0);
      expect(driver.snapshot.status, PlaybackStatus.stopped);
      expect(driver.isRunning, isFalse);
      expect(snapshots.last.frame, 0);

      driver.dispose();
      driver.dispose();
      expect(driver.isDisposed, isTrue);
      expect(driver.play, throwsStateError);
      expect(driver.onVsync, throwsStateError);
    });
  });
}
