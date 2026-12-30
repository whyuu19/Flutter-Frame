import 'package:flutter_test/flutter_test.dart';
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
  group('PlaybackScheduler', () {
    test('uses exact rational frame-rate math for 30000/1001', () {
      final clock = _ManualClock();
      final scheduler = PlaybackScheduler(
        clock: clock,
        frameRateNumerator: 30000,
        frameRateDenominator: 1001,
        durationFrames: 200000,
      );

      scheduler.play();
      clock.elapse(const Duration(seconds: 1));
      expect(scheduler.tick(), 29);
      clock.elapse(const Duration(seconds: 1));
      expect(scheduler.tick(), 59);

      scheduler.dispose();
    });

    test('does not accumulate rounded frame-duration drift over ten minutes', () {
      final clock = _ManualClock();
      final scheduler = PlaybackScheduler(
        clock: clock,
        frameRateNumerator: 30000,
        frameRateDenominator: 1001,
        durationFrames: 300000,
      );

      scheduler.play();
      clock.elapse(const Duration(minutes: 10));

      expect(scheduler.tick(), 17982);
      scheduler.dispose();
    });

    test('pause and resume preserve the anchored position', () {
      final clock = _ManualClock();
      final scheduler = PlaybackScheduler(
        clock: clock,
        frameRateNumerator: 30,
        durationFrames: 300,
      );

      scheduler.play();
      clock.elapse(const Duration(milliseconds: 500));
      scheduler.pause();
      expect(scheduler.frame, 15);
      expect(scheduler.status, PlaybackStatus.paused);

      clock.elapse(const Duration(seconds: 5));
      scheduler.play();
      clock.elapse(const Duration(milliseconds: 500));
      expect(scheduler.tick(), 30);
      scheduler.dispose();
    });

    test('seek while playing re-anchors without a frame jump', () {
      final clock = _ManualClock();
      final scheduler = PlaybackScheduler(
        clock: clock,
        frameRateNumerator: 30,
        durationFrames: 300,
      );

      scheduler.play();
      clock.elapse(const Duration(seconds: 1));
      expect(scheduler.tick(), 30);
      scheduler.seek(120);
      clock.elapse(const Duration(milliseconds: 100));
      expect(scheduler.tick(), 123);
      scheduler.dispose();
    });

    test('changing rational speed re-anchors at the current frame', () {
      final clock = _ManualClock();
      final scheduler = PlaybackScheduler(
        clock: clock,
        frameRateNumerator: 30,
        durationFrames: 300,
      );

      scheduler.play();
      clock.elapse(const Duration(seconds: 1));
      scheduler.setSpeed(PlaybackSpeed(numerator: 3, denominator: 2));
      expect(scheduler.frame, 30);

      clock.elapse(const Duration(seconds: 1));
      expect(scheduler.tick(), 75);
      scheduler.dispose();
    });

    test('reverse playback stops on the first frame', () {
      final clock = _ManualClock();
      final scheduler = PlaybackScheduler(
        clock: clock,
        frameRateNumerator: 30,
        durationFrames: 90,
        initialFrame: 20,
        speed: PlaybackSpeed(numerator: -1),
      );

      scheduler.play();
      clock.elapse(const Duration(seconds: 1));
      expect(scheduler.tick(), 0);
      expect(scheduler.status, PlaybackStatus.paused);
      scheduler.dispose();
    });

    test('forward playback pauses on the last valid frame', () {
      final clock = _ManualClock();
      final scheduler = PlaybackScheduler(
        clock: clock,
        frameRateNumerator: 30,
        durationFrames: 90,
      );

      scheduler.play();
      clock.elapse(const Duration(seconds: 4));
      expect(scheduler.tick(), 89);
      expect(scheduler.status, PlaybackStatus.paused);
      scheduler.dispose();
    });

    test('restarting from an ended boundary begins at the opposite edge', () {
      final clock = _ManualClock();
      final scheduler = PlaybackScheduler(
        clock: clock,
        frameRateNumerator: 30,
        durationFrames: 90,
      );

      scheduler.play();
      clock.elapse(const Duration(seconds: 4));
      scheduler.tick();
      expect(scheduler.frame, 89);

      scheduler.play();
      expect(scheduler.frame, 0);
      scheduler.dispose();
    });

    test('stop resets to frame zero and increments generation', () {
      final clock = _ManualClock();
      final scheduler = PlaybackScheduler(
        clock: clock,
        frameRateNumerator: 30,
        durationFrames: 300,
      );

      scheduler.seek(100);
      final generation = scheduler.generation;
      scheduler.stop();

      expect(scheduler.frame, 0);
      expect(scheduler.status, PlaybackStatus.stopped);
      expect(scheduler.generation, greaterThan(generation));
      scheduler.dispose();
    });

    test('disposed scheduler rejects further commands', () {
      final scheduler = PlaybackScheduler(
        clock: _ManualClock(),
        frameRateNumerator: 30,
        durationFrames: 100,
      );

      scheduler.dispose();
      expect(scheduler.status, PlaybackStatus.disposed);
      expect(scheduler.play, throwsStateError);
      expect(scheduler.tick, throwsStateError);
    });

    test('rejects invalid frame rate and duration', () {
      expect(
        () => PlaybackScheduler(
          clock: _ManualClock(),
          frameRateNumerator: 0,
          durationFrames: 100,
        ),
        throwsArgumentError,
      );
      expect(
        () => PlaybackScheduler(
          clock: _ManualClock(),
          frameRateNumerator: 30,
          durationFrames: 0,
        ),
        throwsArgumentError,
      );
    });
  });
}
