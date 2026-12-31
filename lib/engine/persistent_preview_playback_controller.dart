import 'dart:async';

import 'package:flutter/foundation.dart';

import 'android_frame_provider.dart';
import 'playback_frame_driver.dart';
import 'playback_scheduler.dart';
import 'preview_frame_controller.dart';
import 'frame_pipeline.dart';

/// Bounded bridge between the monotonic playback clock, persistent Android
/// decoder, and the editor's existing Preview frame owner.
///
/// At most one native pull and one not-yet-due frame are retained. Late
/// monotonic frames remain eligible for Preview publication so decoder
/// throughput below the project frame rate does not freeze the video layer.
class PersistentPreviewPlaybackController extends ChangeNotifier {
  PersistentPreviewPlaybackController({
    required PersistentPlaybackFrameSource source,
    required PreviewFrameController preview,
    required void Function(PlaybackSnapshot snapshot) onPosition,
    MonotonicClock? clock,
  }) : _source = source,
       _preview = preview,
       _onPosition = onPosition,
       _clock = clock;

  final PersistentPlaybackFrameSource _source;
  final PreviewFrameController _preview;
  final void Function(PlaybackSnapshot snapshot) _onPosition;
  final MonotonicClock? _clock;

  PlaybackFrameDriver? _driver;
  Stopwatch? _elapsed;
  String? _sessionId;
  String? _clipId;
  FrameCancellation? _pullCancellation;
  Future<void>? _pendingPull;
  Future<void>? _pendingSeek;
  Completer<void>? _openSettled;
  AndroidEncodedVideoFrame? _pendingFrame;
  bool _isOpening = false;
  bool _isRunning = false;
  bool _requestInFlight = false;
  bool _endOfStream = false;
  bool _disposed = false;
  int _generation = 0;
  Future<void>? _stopFuture;

  int _clipStartFrame = 0;
  int _timelineAnchorFrame = 0;
  int _sourceAnchorFrame = 0;
  int _clipEndFrame = 0;
  int _fpsNumerator = 30;
  int _fpsDenominator = 1;
  int _requestSequence = 0;
  int _receivedFrames = 0;
  int _publishedFrames = 0;
  int _lateFrames = 0;
  int _droppedLateFrames = 0;
  int _outOfOrderFrames = 0;
  int _ptsGapEvents = 0;
  int? _lastReceivedPtsUs;
  int? _lastReceivedPtsDeltaUs;
  int? _lastPresentedPtsUs;
  int? _lastPullLatencyUs;
  int _maxLatenessUs = 0;
  int _totalLatenessUs = 0;
  final List<int> _arrivalTimesUs = <int>[];
  final List<int> _publicationTimesUs = <int>[];
  bool _previewSubmissionPending = false;
  String? _error;

  bool get isOpening => _isOpening;
  bool get isRunning => _isRunning;
  bool get isRequestInFlight => _requestInFlight;
  bool get isAtEndOfStream => _endOfStream;
  bool get isActive => _isOpening || _sessionId != null;
  bool get hasPendingPreviewSubmission => _previewSubmissionPending;
  String? get clipId => _clipId;

  PersistentPreviewPlaybackSnapshot get snapshot =>
      PersistentPreviewPlaybackSnapshot(
        isOpening: _isOpening,
        isRunning: _isRunning,
        isRequestInFlight: _requestInFlight,
        isAtEndOfStream: _endOfStream,
        receivedFrames: _receivedFrames,
        publishedFrames: _publishedFrames,
        lateFrames: _lateFrames,
        droppedLateFrames: _droppedLateFrames,
        outOfOrderFrames: _outOfOrderFrames,
        ptsGapEvents: _ptsGapEvents,
        lastPtsUs: _lastReceivedPtsUs,
        lastPtsDeltaUs: _lastReceivedPtsDeltaUs,
        lastPullLatencyUs: _lastPullLatencyUs,
        maxLatenessUs: _maxLatenessUs,
        averageLatenessUs: _lateFrames == 0 ? 0 : _totalLatenessUs ~/ _lateFrames,
        pullFps: _rateFromSamples(_arrivalTimesUs),
        previewPublishFps: _rateFromSamples(_publicationTimesUs),
        elapsedMicroseconds: _elapsed?.elapsedMicroseconds ?? 0,
        error: _error,
      );

  /// Opens one persistent sequential decoder for a single active video clip.
  /// sourceFrameAtStart preserves the clip's sourceInFrame offset.
  Future<void> start({
    required String clipId,
    required String assetId,
    required int clipStartFrame,
    required int clipEndFrame,
    required int initialTimelineFrame,
    required int sourceFrameAtStart,
    required int frameRateNumerator,
    required int frameRateDenominator,
    required int projectDurationFrames,
  }) async {
    if (_disposed) throw StateError('Persistent playback controller is disposed.');
    if (isActive) await stop();
    if (clipId.trim().isEmpty ||
        assetId.trim().isEmpty ||
        clipStartFrame < 0 ||
        clipStartFrame > initialTimelineFrame ||
        clipEndFrame <= initialTimelineFrame ||
        initialTimelineFrame < 0 ||
        sourceFrameAtStart < 0 ||
        frameRateNumerator <= 0 ||
        frameRateDenominator <= 0 ||
        projectDurationFrames <= initialTimelineFrame) {
      throw ArgumentError('Invalid persistent playback clip or timebase.');
    }

    _resetMetrics();
    final token = ++_generation;
    final sessionId = 'preview-' + assetId + '-' +
        DateTime.now().microsecondsSinceEpoch.toString();
    _clipId = clipId;
    _isOpening = true;
    _openSettled = Completer<void>();
    _clipStartFrame = clipStartFrame;
    _timelineAnchorFrame = initialTimelineFrame;
    _sourceAnchorFrame = sourceFrameAtStart;
    _clipEndFrame = clipEndFrame.clamp(1, projectDurationFrames).toInt();
    _fpsNumerator = frameRateNumerator;
    _fpsDenominator = frameRateDenominator;
    _sessionId = sessionId;
    _preview.setPersistentPlaybackClip(clipId, active: true);
    _notify();

    try {
      await _source.openPlaybackSession(
        assetId: assetId,
        sessionId: sessionId,
        startTimeMicroseconds: _sourceTimeForFrame(sourceFrameAtStart),
      );
      if (_disposed || token != _generation || sessionId != _sessionId) {
        await _source.closePlaybackSession(sessionId);
        return;
      }

      final scheduler = PlaybackScheduler(
        clock: _clock ?? StopwatchMonotonicClock(),
        frameRateNumerator: frameRateNumerator,
        frameRateDenominator: frameRateDenominator,
        durationFrames: projectDurationFrames,
        initialFrame: initialTimelineFrame,
      );
      _driver = PlaybackFrameDriver(
        scheduler: scheduler,
        onFrame: _handleSchedulerFrame,
      );
      _elapsed = Stopwatch()..start();
      _isOpening = false;
      _driver!.play();
      _isRunning = _driver!.isRunning;
      _notify();
      _requestNextFrame();
    } catch (error) {
      if (token == _generation) {
        _error = error.toString();
        _isOpening = false;
        _isRunning = false;
        _sessionId = null;
        _clipId = null;
        _preview.setPersistentPlaybackClip(clipId, active: false);
        _notify();
      }
      rethrow;
    } finally {
      final settled = _openSettled;
      if (settled != null && !settled.isCompleted) settled.complete();
    }
  }

  /// Samples scheduler time on each Ticker callback. Returns true while
  /// another display callback is required.
  bool onVsync() {
    final driver = _driver;
    if (!_isRunning || driver == null) return false;
    final shouldContinue = driver.onVsync();
    var current = driver.snapshot;
    if (current.frame >= _clipEndFrame - 1 && current.isPlaying) {
      driver.seek(_clipEndFrame - 1);
      driver.pause();
      current = driver.snapshot;
    }
    _tryPublishPendingFrame(current);
    if (!shouldContinue || !current.isPlaying) {
      _isRunning = false;
      _notify();
      unawaited(stop());
      return false;
    }
    if (_pendingFrame == null && !_requestInFlight && !_endOfStream) {
      _requestNextFrame();
    }
    return _isRunning;
  }

  /// Seeks within the selected clip while keeping the current MediaCodec
  /// session open. An in-flight pull is cancelled and awaited before the
  /// native seek; playback resumes only if it was running before the seek.
  Future<void> seekToFrame(int timelineFrame) {
    final existing = _pendingSeek;
    if (existing != null) return existing;
    final sessionId = _sessionId;
    if (sessionId == null || _isOpening || _disposed) {
      return Future<void>.error(StateError('Persistent playback is not ready to seek.'));
    }
    if (timelineFrame < _clipStartFrame || timelineFrame >= _clipEndFrame) {
      return Future<void>.error(ArgumentError.value(timelineFrame, 'timelineFrame'));
    }
    final token = _generation;
    final operation = _seekToFrameInternal(
      sessionId: sessionId,
      token: token,
      timelineFrame: timelineFrame,
    );
    _pendingSeek = operation;
    return operation.whenComplete(() {
      _pendingSeek = null;
    });
  }

  Future<void> _seekToFrameInternal({
    required String sessionId,
    required int token,
    required int timelineFrame,
  }) async {
    final wasRunning = _isRunning;
    _isRunning = false;
    _driver?.pause();
    _pullCancellation?.cancel();
    try {
      await _pendingPull;
    } catch (_) {
      // The seek still owns the persistent session after a cancelled pull.
    }
    if (_disposed || token != _generation || sessionId != _sessionId) return;
    _pendingFrame?.dispose();
    _pendingFrame = null;
    final sourceFrame = _sourceAnchorFrame +
        timelineFrame - _timelineAnchorFrame;
    await _source.seekPlaybackSession(
      sessionId: sessionId,
      timeMicroseconds: _sourceTimeForFrame(sourceFrame),
    );
    if (_disposed || token != _generation || sessionId != _sessionId) return;
    _timelineAnchorFrame = timelineFrame;
    _sourceAnchorFrame = sourceFrame;
    _lastReceivedPtsUs = null;
    _lastReceivedPtsDeltaUs = null;
    _lastPresentedPtsUs = null;
    _endOfStream = false;
    _driver?.seek(timelineFrame);
    if (wasRunning) _driver?.play();
    _isRunning = _driver?.isRunning ?? false;
    _notify();
    if (_isRunning) _requestNextFrame();
  }
  /// Called from a post-frame callback after the Preview rebuild.
  /// This measures Flutter Preview publication, not physical panel scanout.
  void recordPreviewFrameSubmitted() {
    if (!_previewSubmissionPending) return;
    _previewSubmissionPending = false;
    _publishedFrames++;
    _publicationTimesUs.add(_elapsed?.elapsedMicroseconds ?? 0);
    _trimSamples(_publicationTimesUs);
    _notify();
  }

  Future<void> stop() {
    final existing = _stopFuture;
    if (existing != null) return existing;
    ++_generation;
    final future = _stopInternal();
    _stopFuture = future;
    return future.whenComplete(() {
      _stopFuture = null;
    });
  }

  Future<void> _stopInternal() async {
    final clipId = _clipId;
    _isRunning = false;
    _isOpening = false;
    _driver?.dispose();
    _driver = null;
    _pullCancellation?.cancel();
    try {
      await _openSettled?.future;
      await _pendingPull;
      await _pendingSeek;
    } catch (_) {
      // Cleanup continues even when an outstanding native operation fails.
    }
    final sessionId = _sessionId;
    _pendingFrame?.dispose();
    _pendingFrame = null;
    _pullCancellation = null;
    _requestInFlight = false;
    _pendingPull = null;
    _pendingSeek = null;
    _sessionId = null;
    _elapsed?.stop();
    if (sessionId != null) {
      try {
        await _source.closePlaybackSession(sessionId);
      } catch (error) {
        _error ??= error.toString();
      }
    }
    if (clipId != null) {
      _preview.setPersistentPlaybackClip(clipId, active: false);
    }
    _clipId = null;
    _previewSubmissionPending = false;
    _notify();
  }

  void _requestNextFrame() {
    final sessionId = _sessionId;
    if (sessionId == null ||
        !_isRunning ||
        _requestInFlight ||
        _pendingFrame != null ||
        _endOfStream) return;
    final cancellation = FrameCancellation();
    final requestId = sessionId + '-' + (++_requestSequence).toString();
    _pullCancellation = cancellation;
    _requestInFlight = true;
    final operation = _pullFrame(
      sessionId: sessionId,
      requestId: requestId,
      cancellation: cancellation,
    );
    _pendingPull = operation;
    unawaited(operation);
  }

  Future<void> _pullFrame({
    required String sessionId,
    required String requestId,
    required FrameCancellation cancellation,
  }) async {
    final latency = Stopwatch()..start();
    try {
      final result = await _source.nextPlaybackFrame(
        sessionId: sessionId,
        requestId: requestId,
        cancellation: cancellation,
      );
      latency.stop();
      if (_disposed || sessionId != _sessionId || cancellation.isCancelled) {
        result?.frame?.dispose();
        return;
      }
      _lastPullLatencyUs = latency.elapsedMicroseconds;
      if (result == null) return;
      if (result.isEndOfStream) {
        _endOfStream = true;
        _driver?.pause();
        _isRunning = false;
        _notify();
        return;
      }
      final frame = result.frame;
      if (frame == null) {
        throw const FormatException('Persistent decoder returned an empty frame result.');
      }
      final pts = frame.presentationTimeMicroseconds;
      _receivedFrames++;
      final previousPts = _lastReceivedPtsUs;
      if (previousPts != null) {
        final delta = pts - previousPts;
        _lastReceivedPtsDeltaUs = delta;
        if (delta > (_frameIntervalUs * 3 ~/ 2)) _ptsGapEvents++;
      }
      _lastReceivedPtsUs = pts;
      _arrivalTimesUs.add(_elapsed?.elapsedMicroseconds ?? 0);
      _trimSamples(_arrivalTimesUs);
      _pendingFrame = frame;
      _tryPublishPendingFrame(_driver?.snapshot);
      _notify();
    } catch (error) {
      if (sessionId == _sessionId && !_disposed) {
        _error = error.toString();
        _isRunning = false;
        _driver?.pause();
        _notify();
      }
    } finally {
      _pullCancellation = null;
      _requestInFlight = false;
      _pendingPull = null;
      if (_isRunning && _pendingFrame == null && !_endOfStream) {
        _requestNextFrame();
      }
    }
  }

  void _tryPublishPendingFrame(PlaybackSnapshot? playback) {
    final frame = _pendingFrame;
    final clipId = _clipId;
    if (frame == null || clipId == null || playback == null || !_isRunning) return;
    final targetTimeUs = _sourceTimeForTimelineFrame(playback.frame);
    final pts = frame.presentationTimeMicroseconds;
    final latenessUs = targetTimeUs - pts;
    final earlyToleranceUs = _frameIntervalUs ~/ 2;
    // A late frame is still newer video content. Dropping it solely because
    // the scheduler advanced while JPEG decoding was in flight can create a
    // starvation loop: every sequential frame arrives late and is discarded.
    // Publish the newest monotonic PTS and report lateness instead. Only wait
    // for frames that are materially ahead of the current timeline position.
    if (pts - targetTimeUs > earlyToleranceUs) return;
    _pendingFrame = null;
    final lastPresentedPts = _lastPresentedPtsUs;
    if (lastPresentedPts != null && pts <= lastPresentedPts) {
      _outOfOrderFrames++;
      frame.dispose();
      _notify();
      return;
    }
    if (latenessUs > 0) {
      _lateFrames++;
      _totalLatenessUs += latenessUs;
      if (latenessUs > _maxLatenessUs) _maxLatenessUs = latenessUs;
    }
    _lastPresentedPtsUs = pts;
    _previewSubmissionPending = true;
    _preview.presentPersistentPlaybackFrame(clipId: clipId, frame: frame);
    _notify();
  }

  void _handleSchedulerFrame(PlaybackSnapshot snapshot) {
    _isRunning = snapshot.isPlaying;
    _onPosition(snapshot);
    _notify();
  }

  int get _frameIntervalUs =>
      (1000000 * _fpsDenominator ~/ _fpsNumerator).clamp(1, 10000000).toInt();

  int _sourceTimeForTimelineFrame(int timelineFrame) {
    final sourceFrame = _sourceAnchorFrame + timelineFrame - _timelineAnchorFrame;
    return _sourceTimeForFrame(sourceFrame < 0 ? 0 : sourceFrame);
  }

  int _sourceTimeForFrame(int sourceFrame) =>
      sourceFrame * 1000000 * _fpsDenominator ~/ _fpsNumerator;

  void _resetMetrics() {
    _error = null;
    _receivedFrames = 0;
    _publishedFrames = 0;
    _lateFrames = 0;
    _droppedLateFrames = 0;
    _outOfOrderFrames = 0;
    _ptsGapEvents = 0;
    _lastReceivedPtsUs = null;
    _lastReceivedPtsDeltaUs = null;
    _lastPresentedPtsUs = null;
    _lastPullLatencyUs = null;
    _maxLatenessUs = 0;
    _totalLatenessUs = 0;
    _arrivalTimesUs.clear();
    _publicationTimesUs.clear();
    _previewSubmissionPending = false;
    _endOfStream = false;
    _requestSequence = 0;
  }

  double? _rateFromSamples(List<int> samples) {
    if (samples.length < 2) return null;
    final span = samples.last - samples.first;
    if (span <= 0) return null;
    return (samples.length - 1) * 1000000 / span;
  }

  void _trimSamples(List<int> samples) {
    while (samples.length > 60) {
      samples.removeAt(0);
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    unawaited(stop());
    _disposed = true;
    super.dispose();
  }
}

class PersistentPreviewPlaybackSnapshot {
  const PersistentPreviewPlaybackSnapshot({
    required this.isOpening,
    required this.isRunning,
    required this.isRequestInFlight,
    required this.isAtEndOfStream,
    required this.receivedFrames,
    required this.publishedFrames,
    required this.lateFrames,
    required this.droppedLateFrames,
    required this.outOfOrderFrames,
    required this.ptsGapEvents,
    required this.lastPtsUs,
    required this.lastPtsDeltaUs,
    required this.lastPullLatencyUs,
    required this.maxLatenessUs,
    required this.averageLatenessUs,
    required this.pullFps,
    required this.previewPublishFps,
    required this.elapsedMicroseconds,
    required this.error,
  });

  final bool isOpening;
  final bool isRunning;
  final bool isRequestInFlight;
  final bool isAtEndOfStream;
  final int receivedFrames;
  final int publishedFrames;
  final int lateFrames;
  final int droppedLateFrames;
  final int outOfOrderFrames;
  final int ptsGapEvents;
  final int? lastPtsUs;
  final int? lastPtsDeltaUs;
  final int? lastPullLatencyUs;
  final int maxLatenessUs;
  final int averageLatenessUs;
  final double? pullFps;
  final double? previewPublishFps;
  final int elapsedMicroseconds;
  final String? error;

  bool get isActive => isOpening || isRunning || isRequestInFlight;
}