import 'dart:collection';

/// Identity of one requested source frame within a project playback session.
class FrameRequest {
  const FrameRequest({
    required this.projectId,
    required this.clipId,
    required this.assetId,
    required this.timelineFrame,
    required this.sourceFrame,
    required this.sessionGeneration,
    required this.sequence,
    this.sourceTimeMicroseconds,
  });

  final String projectId;
  final String clipId;
  final String assetId;
  final int timelineFrame;
  final int sourceFrame;
  final int sessionGeneration;

  /// Increases whenever a newer request replaces work for the same clip.
  final int sequence;

  /// Source presentation time for VFR-aware requests when resolved upstream.
  final int? sourceTimeMicroseconds;

  String get streamId => clipId;
}

/// Cooperative cancellation signal passed to asynchronous frame providers.
class FrameCancellation {
  bool _isCancelled = false;
  final Set<void Function()> _listeners = <void Function()>{};

  bool get isCancelled => _isCancelled;

  /// Registers a synchronous cancellation hook. If already cancelled, the
  /// callback runs immediately. Returns a remover for completed operations.
  void Function() addListener(void Function() listener) {
    if (_isCancelled) {
      listener();
      return () {};
    }
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }

  void cancel() {
    if (_isCancelled) return;
    _isCancelled = true;
    final listeners = _listeners.toList(growable: false);
    _listeners.clear();
    for (final listener in listeners) {
      try {
        listener();
      } catch (_) {
        // Cancellation must never be blocked by a best-effort native signal.
      }
    }
  }

  void throwIfCancelled() {
    if (_isCancelled) throw const FrameRequestCancelled();
  }
}

class FrameRequestCancelled implements Exception {
  const FrameRequestCancelled();

  @override
  String toString() => 'Frame request was cancelled.';
}

/// A request plus its cancellation signal. Providers should periodically
/// inspect [cancellation] during long-running decode operations.
class FrameTicket {
  const FrameTicket({required this.request, required this.cancellation});

  final FrameRequest request;
  final FrameCancellation cancellation;
}

/// Latest-wins request gate, isolated per clip stream.
///
/// A newer request for one clip cancels only that clip's previous request.
/// Beginning another project session or invalidating the gate cancels every
/// active ticket and increments the generation.
class FrameRequestGate {
  final Map<String, FrameTicket> _active = {};
  String? _projectId;
  int _generation = 0;
  int _nextSequence = 0;
  bool _disposed = false;

  int get generation => _generation;
  bool get isDisposed => _disposed;

  int beginSession(String projectId) {
    _ensureOpen();
    if (projectId.trim().isEmpty) {
      throw ArgumentError.value(projectId, 'projectId', 'Must not be empty.');
    }
    _cancelActive();
    _generation++;
    _projectId = projectId;
    return _generation;
  }

  FrameTicket issue({
    required String clipId,
    required String assetId,
    required int timelineFrame,
    required int sourceFrame,
    int? sourceTimeMicroseconds,
  }) {
    _ensureOpen();
    final projectId = _projectId;
    if (projectId == null) {
      throw StateError('beginSession must be called before issuing requests.');
    }
    if (clipId.trim().isEmpty || assetId.trim().isEmpty) {
      throw ArgumentError('Clip and asset IDs must not be empty.');
    }
    if (timelineFrame < 0 || sourceFrame < 0 ||
        (sourceTimeMicroseconds != null && sourceTimeMicroseconds < 0)) {
      throw ArgumentError('Frame positions must be non-negative.');
    }

    _active.remove(clipId)?.cancellation.cancel();
    final ticket = FrameTicket(
      request: FrameRequest(
        projectId: projectId,
        clipId: clipId,
        assetId: assetId,
        timelineFrame: timelineFrame,
        sourceFrame: sourceFrame,
        sessionGeneration: _generation,
        sequence: ++_nextSequence,
        sourceTimeMicroseconds: sourceTimeMicroseconds,
      ),
      cancellation: FrameCancellation(),
    );
    _active[clipId] = ticket;
    return ticket;
  }

  bool isCurrent(FrameTicket ticket) {
    if (_disposed || ticket.cancellation.isCancelled) return false;
    final request = ticket.request;
    return request.projectId == _projectId &&
        request.sessionGeneration == _generation &&
        identical(_active[request.streamId], ticket);
  }

  /// Releases a completed ticket if it is still the current request.
  ///
  /// Returns false for stale tickets. The caller must dispose any decoded
  /// resource belonging to a false result instead of presenting it.
  bool finish(FrameTicket ticket) {
    if (!isCurrent(ticket)) return false;
    _active.remove(ticket.request.streamId);
    return true;
  }

  void cancel(FrameTicket ticket) {
    if (identical(_active[ticket.request.streamId], ticket)) {
      _active.remove(ticket.request.streamId);
      ticket.cancellation.cancel();
    }
  }

  /// Invalidates all pending work while retaining the current project session.
  int invalidate() {
    _ensureOpen();
    _cancelActive();
    return ++_generation;
  }

  void dispose() {
    if (_disposed) return;
    _cancelActive();
    _generation++;
    _projectId = null;
    _disposed = true;
  }

  void _cancelActive() {
    // Clear ownership before notifying cancellation listeners. Queue cleanup
    // may call back into cancel(), so iterating the live map would be unsafe.
    final tickets = _active.values.toList(growable: false);
    _active.clear();
    for (final ticket in tickets) {
      ticket.cancellation.cancel();
    }
  }

  void _ensureOpen() {
    if (_disposed) throw StateError('FrameRequestGate has been disposed.');
  }
}

/// Platform-owned decoded frame. The consumer must call [dispose] exactly
/// once after presentation or rejection.
abstract interface class DecodedVideoFrame {
  int get presentationTimeMicroseconds;

  /// False when the platform can only report the requested/estimated time.
  bool get hasExactPresentationTimestamp;

  int get estimatedBytes;
  void dispose();
}

/// Decoded result associated with the request that produced it.
class FrameResult {
  FrameResult({
    required this.ticket,
    required this.frame,
    required this.decodeLatency,
  }) {
    if (decodeLatency.isNegative) {
      throw ArgumentError.value(decodeLatency, 'decodeLatency');
    }
    if (frame.estimatedBytes < 0 ||
        frame.presentationTimeMicroseconds < 0) {
      throw ArgumentError('Decoded frame metadata must be non-negative.');
    }
  }

  final FrameTicket ticket;
  final DecodedVideoFrame frame;
  final Duration decodeLatency;

  bool _disposed = false;
  bool get isDisposed => _disposed;

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    frame.dispose();
  }
}

/// Asynchronous boundary for real platform decoders.
///
/// Implementations must not block the Flutter UI isolate, should periodically
/// check the ticket cancellation signal, and must return a frame resource with
/// explicit ownership. The Android provider is consumed by Preview for seeks
/// and timeline scrubs.
abstract interface class FrameProvider {
  Future<FrameResult?> decode(FrameTicket ticket);
  Future<void> dispose();
}

/// Bounded playback counters and recent decode-latency samples.
class PlaybackMetrics {
  PlaybackMetrics({this.maxLatencySamples = 120}) {
    if (maxLatencySamples <= 0) {
      throw ArgumentError.value(maxLatencySamples, 'maxLatencySamples');
    }
  }

  final int maxLatencySamples;
  final Queue<int> _decodeLatencies = Queue<int>();

  int _requestedFrames = 0;
  int _presentedFrames = 0;
  int _droppedFrames = 0;
  int _staleFrames = 0;
  int _cancelledFrames = 0;
  int _residentFrameBytes = 0;
  int _peakResidentFrameBytes = 0;
  int _evictedFrames = 0;

  PlaybackMetricsSnapshot get snapshot => PlaybackMetricsSnapshot(
    requestedFrames: _requestedFrames,
    presentedFrames: _presentedFrames,
    droppedFrames: _droppedFrames,
    staleFrames: _staleFrames,
    cancelledFrames: _cancelledFrames,
    residentFrameBytes: _residentFrameBytes,
    peakResidentFrameBytes: _peakResidentFrameBytes,
    evictedFrames: _evictedFrames,
    decodeLatencySamplesMicroseconds: List<int>.unmodifiable(
      _decodeLatencies,
    ),
  );

  void recordRequest() => _requestedFrames++;
  void recordPresented() => _presentedFrames++;
  void recordDropped() => _droppedFrames++;
  void recordStale() => _staleFrames++;
  void recordCancelled() => _cancelledFrames++;
  void recordEvicted() => _evictedFrames++;

  void setResidentFrameBytes(int bytes) {
    if (bytes < 0) throw ArgumentError.value(bytes, 'bytes');
    _residentFrameBytes = bytes;
    if (bytes > _peakResidentFrameBytes) _peakResidentFrameBytes = bytes;
  }

  void recordDecodeLatency(Duration latency) {
    if (latency.isNegative) {
      throw ArgumentError.value(latency, 'latency');
    }
    _decodeLatencies.addLast(latency.inMicroseconds);
    while (_decodeLatencies.length > maxLatencySamples) {
      _decodeLatencies.removeFirst();
    }
  }
}

class PlaybackMetricsSnapshot {
  const PlaybackMetricsSnapshot({
    required this.requestedFrames,
    required this.presentedFrames,
    required this.droppedFrames,
    required this.staleFrames,
    required this.cancelledFrames,
    required this.residentFrameBytes,
    required this.peakResidentFrameBytes,
    required this.evictedFrames,
    required this.decodeLatencySamplesMicroseconds,
  });

  final int requestedFrames;
  final int presentedFrames;
  final int droppedFrames;
  final int staleFrames;
  final int cancelledFrames;
  final int residentFrameBytes;
  final int peakResidentFrameBytes;
  final int evictedFrames;
  final List<int> decodeLatencySamplesMicroseconds;

  double get averageDecodeLatencyMicroseconds {
    if (decodeLatencySamplesMicroseconds.isEmpty) return 0;
    final total = decodeLatencySamplesMicroseconds.fold<int>(
      0,
      (sum, value) => sum + value,
    );
    return total / decodeLatencySamplesMicroseconds.length;
  }
}
