/// Deterministic, frame-based playback clock and state machine.
///
/// The scheduler owns time progression only. It does not decode media, render
/// frames, or create timers. A UI/engine driver calls [tick] from its frame
/// callback and observes [snapshot].
enum PlaybackStatus { stopped, paused, playing, disposed }

/// Monotonic time source used by [PlaybackScheduler].
abstract interface class MonotonicClock {
  int get nowMicroseconds;
}

/// Production monotonic clock backed by [Stopwatch].
class StopwatchMonotonicClock implements MonotonicClock {
  StopwatchMonotonicClock() : _stopwatch = Stopwatch()..start();

  final Stopwatch _stopwatch;

  @override
  int get nowMicroseconds => _stopwatch.elapsedMicroseconds;
}

/// Playback speed as a signed rational number.
///
/// Positive values play forward and negative values play in reverse. For
/// example, 1/2 is half speed, 3/2 is 1.5x, and -1 is reverse at normal speed.
class PlaybackSpeed {
  const PlaybackSpeed._(this.numerator, this.denominator);

  factory PlaybackSpeed({int numerator = 1, int denominator = 1}) {
    if (numerator == 0 || denominator <= 0) {
      throw ArgumentError('Playback speed must be non-zero with a positive denominator.');
    }
    final divisor = _greatestCommonDivisor(numerator.abs(), denominator);
    return PlaybackSpeed._(numerator ~/ divisor, denominator ~/ divisor);
  }

  static const normal = PlaybackSpeed._(1, 1);

  final int numerator;
  final int denominator;

  int get direction => numerator < 0 ? -1 : 1;
  int get magnitudeNumerator => numerator.abs();

  @override
  bool operator ==(Object other) =>
      other is PlaybackSpeed &&
      numerator == other.numerator &&
      denominator == other.denominator;

  @override
  int get hashCode => Object.hash(numerator, denominator);

  @override
  String toString() => '$numerator/$denominator';
}

/// Immutable public view of the scheduler state.
class PlaybackSnapshot {
  const PlaybackSnapshot({
    required this.status,
    required this.frame,
    required this.generation,
    required this.speed,
  });

  final PlaybackStatus status;
  final int frame;

  /// Incremented whenever outstanding work from an earlier playback session
  /// must no longer be considered current.
  final int generation;
  final PlaybackSpeed speed;

  bool get isPlaying => status == PlaybackStatus.playing;
}

/// Frame-accurate scheduler using an anchored monotonic clock.
///
/// Each tick derives the frame from the original anchor and elapsed time. It
/// never advances by repeatedly adding a rounded frame duration, preventing
/// long-run drift at rational rates such as 30000/1001.
class PlaybackScheduler {
  PlaybackScheduler({
    required MonotonicClock clock,
    required this.frameRateNumerator,
    this.frameRateDenominator = 1,
    required this.durationFrames,
    int initialFrame = 0,
    PlaybackSpeed speed = PlaybackSpeed.normal,
    this.onChanged,
  }) : _clock = clock,
       _speed = speed {
    if (frameRateNumerator <= 0 ||
        frameRateDenominator <= 0 ||
        durationFrames <= 0) {
      throw ArgumentError('Frame rate and composition duration must be positive.');
    }
    _frame = initialFrame.clamp(0, lastFrame).toInt();
    _anchorFrame = _frame;
    _anchorMicroseconds = _clock.nowMicroseconds;
  }

  final MonotonicClock _clock;
  final int frameRateNumerator;
  final int frameRateDenominator;
  final int durationFrames;
  final void Function(PlaybackSnapshot snapshot)? onChanged;

  late int _frame;
  int _anchorFrame = 0;
  int _anchorMicroseconds = 0;
  int _generation = 0;
  PlaybackStatus _status = PlaybackStatus.stopped;
  PlaybackSpeed _speed;

  int get lastFrame => durationFrames - 1;
  int get frame => _frame;
  int get generation => _generation;
  PlaybackStatus get status => _status;
  PlaybackSpeed get speed => _speed;
  bool get isPlaying => _status == PlaybackStatus.playing;

  PlaybackSnapshot get snapshot => PlaybackSnapshot(
    status: _status,
    frame: _frame,
    generation: _generation,
    speed: _speed,
  );

  /// Starts or resumes playback. Starting from an ended boundary wraps to the
  /// appropriate edge so playback can be started again deliberately.
  void play() {
    _ensureNotDisposed();
    if (isPlaying) return;
    if (_speed.direction > 0 && _frame >= lastFrame) {
      _frame = 0;
    } else if (_speed.direction < 0 && _frame <= 0) {
      _frame = lastFrame;
    }
    _reanchor();
    _status = PlaybackStatus.playing;
    _generation++;
    _notify();
  }

  /// Samples the monotonic clock and returns the current integer frame.
  ///
  /// The frame is clamped to the composition. Reaching either boundary pauses
  /// playback and invalidates outstanding work from the previous generation.
  int tick() {
    _ensureNotDisposed();
    _advanceFromClock();
    return _frame;
  }

  void pause() {
    _ensureNotDisposed();
    if (!isPlaying) return;
    _advanceFromClock();
    if (isPlaying) {
      _status = PlaybackStatus.paused;
      _generation++;
      _notify();
    }
  }

  /// Stops playback and returns the playhead to the first frame.
  void stop() {
    _ensureNotDisposed();
    _status = PlaybackStatus.stopped;
    _frame = 0;
    _generation++;
    _reanchor();
    _notify();
  }

  /// Seeks to a valid project frame. If playback is active, the clock anchor
  /// moves with the playhead so the next tick does not jump.
  void seek(int frame) {
    _ensureNotDisposed();
    _frame = frame.clamp(0, lastFrame).toInt();
    if (isPlaying) _reanchor();
    _generation++;
    _notify();
  }

  /// Changes speed without changing the currently displayed frame.
  void setSpeed(PlaybackSpeed speed) {
    _ensureNotDisposed();
    if (_speed == speed) return;
    if (isPlaying) _advanceFromClock();
    _speed = speed;
    if (isPlaying) _reanchor();
    _generation++;
    _notify();
  }

  /// Invalidates the scheduler permanently.
  void dispose() {
    if (_status == PlaybackStatus.disposed) return;
    _status = PlaybackStatus.disposed;
    _generation++;
    _notify();
  }

  void _advanceFromClock() {
    if (!isPlaying) return;
    final elapsed = _clock.nowMicroseconds - _anchorMicroseconds;
    final nonNegativeElapsed = elapsed < 0 ? 0 : elapsed;
    final numerator = nonNegativeElapsed *
        frameRateNumerator *
        _speed.magnitudeNumerator;
    final denominator = Duration.microsecondsPerSecond *
        frameRateDenominator *
        _speed.denominator;
    final elapsedFrames = numerator ~/ denominator;
    final nextFrame = _anchorFrame + _speed.direction * elapsedFrames;

    if (nextFrame < 0 || nextFrame > lastFrame) {
      _frame = nextFrame < 0 ? 0 : lastFrame;
      _status = PlaybackStatus.paused;
      _generation++;
      _notify();
      return;
    }

    if (nextFrame != _frame) {
      _frame = nextFrame;
      _notify();
    }
  }

  void _reanchor() {
    _anchorFrame = _frame;
    _anchorMicroseconds = _clock.nowMicroseconds;
  }

  void _ensureNotDisposed() {
    if (_status == PlaybackStatus.disposed) {
      throw StateError('PlaybackScheduler has been disposed.');
    }
  }

  void _notify() => onChanged?.call(snapshot);
}

int _greatestCommonDivisor(int a, int b) {
  var left = a;
  var right = b;
  while (right != 0) {
    final remainder = left % right;
    left = right;
    right = remainder;
  }
  return left;
}
