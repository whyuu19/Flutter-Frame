import 'playback_scheduler.dart';

/// Drives [PlaybackScheduler] from an external display-frame callback.
///
/// The editor owns the actual vsync source (a Flutter [Ticker]). It calls
/// [onVsync] once for each display callback. The scheduler still derives
/// position from its monotonic clock, so dropped UI callbacks do not accumulate
/// timing drift. A callback is published only when the frame or playback
/// status changes.
class PlaybackFrameDriver {
  PlaybackFrameDriver({
    required PlaybackScheduler scheduler,
    required void Function(PlaybackSnapshot snapshot) onFrame,
  }) : _scheduler = scheduler,
       _onFrame = onFrame;

  final PlaybackScheduler _scheduler;
  final void Function(PlaybackSnapshot snapshot) _onFrame;

  bool _running = false;
  bool _disposed = false;

  PlaybackSnapshot get snapshot => _scheduler.snapshot;
  bool get isRunning => _running;
  bool get isDisposed => _disposed;

  /// Starts or resumes the scheduler and publishes its initial position.
  void play() {
    _ensureOpen();
    if (_running) return;
    _scheduler.play();
    _running = _scheduler.isPlaying;
    _onFrame(_scheduler.snapshot);
  }

  /// Samples the scheduler for one display-frame callback.
  ///
  /// Returns true while another vsync callback is needed. Returns false when
  /// playback is paused, stopped at a boundary, or not running.
  bool onVsync() {
    _ensureOpen();
    if (!_running) return false;

    final previous = _scheduler.snapshot;
    _scheduler.tick();
    final current = _scheduler.snapshot;
    if (current.frame != previous.frame ||
        current.status != previous.status ||
        current.generation != previous.generation) {
      _onFrame(current);
    }

    _running = current.isPlaying;
    return _running;
  }

  /// Pauses at the frame derived from the monotonic clock.
  void pause() {
    _ensureOpen();
    if (!_running && !_scheduler.isPlaying) return;
    _scheduler.pause();
    _running = false;
    _onFrame(_scheduler.snapshot);
  }

  /// Stops playback and resets the scheduler to frame zero.
  void stop() {
    _ensureOpen();
    _scheduler.stop();
    _running = false;
    _onFrame(_scheduler.snapshot);
  }

  /// Seeks without changing whether the scheduler is currently playing.
  void seek(int frame) {
    _ensureOpen();
    _scheduler.seek(frame);
    _onFrame(_scheduler.snapshot);
    _running = _scheduler.isPlaying;
  }

  /// Changes playback speed while preserving the current anchored position.
  void setSpeed(PlaybackSpeed speed) {
    _ensureOpen();
    _scheduler.setSpeed(speed);
    _onFrame(_scheduler.snapshot);
    _running = _scheduler.isPlaying;
  }

  /// Releases this driver and permanently disposes its scheduler.
  void dispose() {
    if (_disposed) return;
    _running = false;
    _disposed = true;
    _scheduler.dispose();
  }

  void _ensureOpen() {
    if (_disposed) throw StateError('PlaybackFrameDriver has been disposed.');
  }
}
