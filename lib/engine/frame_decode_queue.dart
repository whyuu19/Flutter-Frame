import 'dart:async';

import 'frame_pipeline.dart';

/// Visible frames must always outrank speculative decode work.
enum FrameDecodePriority {
  visibleFrame,
  forwardPrefetch,
  reversePrefetch,
}

class FrameDecodeQueueSnapshot {
  const FrameDecodeQueueSnapshot({
    required this.isActive,
    required this.pendingCount,
    required this.peakPendingCount,
    required this.startedCount,
    required this.completedCount,
    required this.replacedCount,
    required this.capacityDroppedCount,
    required this.cancelledBeforeStartCount,
    required this.maxPendingRequests,
  });

  final bool isActive;
  final int pendingCount;
  final int peakPendingCount;
  final int startedCount;
  final int completedCount;
  final int replacedCount;
  final int capacityDroppedCount;
  final int cancelledBeforeStartCount;
  final int maxPendingRequests;
}

/// Serial, bounded handoff to a platform frame provider.
///
/// The Android MediaCodec bridge currently owns one decode worker. This queue
/// prevents Dart from flooding its native queue, coalesces superseded requests
/// per clip, and ensures visible-frame requests outrank any future prefetch.
class FrameDecodeQueue {
  FrameDecodeQueue({this.maxPendingRequests = 2}) {
    if (maxPendingRequests < 0) {
      throw ArgumentError.value(maxPendingRequests, 'maxPendingRequests');
    }
  }

  final int maxPendingRequests;
  final List<_QueuedFrameDecode> _pending = <_QueuedFrameDecode>[];
  _QueuedFrameDecode? _active;
  Completer<void>? _idleCompleter;
  bool _disposed = false;

  int _peakPendingCount = 0;
  int _startedCount = 0;
  int _completedCount = 0;
  int _replacedCount = 0;
  int _capacityDroppedCount = 0;
  int _cancelledBeforeStartCount = 0;

  FrameDecodeQueueSnapshot get snapshot => FrameDecodeQueueSnapshot(
    isActive: _active != null,
    pendingCount: _pending.length,
    peakPendingCount: _peakPendingCount,
    startedCount: _startedCount,
    completedCount: _completedCount,
    replacedCount: _replacedCount,
    capacityDroppedCount: _capacityDroppedCount,
    cancelledBeforeStartCount: _cancelledBeforeStartCount,
    maxPendingRequests: maxPendingRequests,
  );

  Future<void> get whenIdle {
    if (_active == null && _pending.isEmpty) return Future<void>.value();
    return (_idleCompleter ??= Completer<void>()).future;
  }

  bool enqueue({
    required FrameTicket ticket,
    required Future<void> Function() decode,
    void Function()? onDiscarded,
    FrameDecodePriority priority = FrameDecodePriority.visibleFrame,
  }) {
    final work = _QueuedFrameDecode(
      ticket: ticket,
      priority: priority,
      sequence: ticket.request.sequence,
      decode: decode,
      onDiscarded: onDiscarded,
    );

    if (_disposed || ticket.cancellation.isCancelled) {
      _cancelledBeforeStartCount++;
      _discard(work);
      return false;
    }
    if (maxPendingRequests == 0) {
      _capacityDroppedCount++;
      _discard(work);
      return false;
    }

    final existingIndex = _pending.indexWhere(
      (item) => item.ticket.request.streamId == ticket.request.streamId,
    );
    if (existingIndex >= 0) {
      final existing = _pending.removeAt(existingIndex);
      _replacedCount++;
      _discard(existing);
    }

    if (_pending.length >= maxPendingRequests) {
      final lowestPriorityIndex = _lowestPriorityIndex();
      final lowestPriority = _pending[lowestPriorityIndex];
      if (lowestPriority.priority.index < priority.index) {
        _capacityDroppedCount++;
        _discard(work);
        return false;
      }
      _pending.removeAt(lowestPriorityIndex);
      _capacityDroppedCount++;
      _discard(lowestPriority);
    }

    _pending.add(work);
    work.removeCancellationListener = ticket.cancellation.addListener(
      () => _removeCancelled(work),
    );
    _peakPendingCount = _peakPendingCount > _pending.length
        ? _peakPendingCount
        : _pending.length;
    _pump();
    return true;
  }

  int _lowestPriorityIndex() {
    var selected = 0;
    for (var index = 1; index < _pending.length; index++) {
      final candidate = _pending[index];
      final current = _pending[selected];
      if (candidate.priority.index > current.priority.index ||
          (candidate.priority == current.priority &&
              candidate.sequence < current.sequence)) {
        selected = index;
      }
    }
    return selected;
  }

  void _removeCancelled(_QueuedFrameDecode work) {
    final index = _pending.indexOf(work);
    if (index < 0) return;
    _pending.removeAt(index);
    _cancelledBeforeStartCount++;
    _discard(work);
    _pump();
  }

  void _discard(_QueuedFrameDecode work) {
    if (work.discarded) return;
    work.discarded = true;
    work.removeCancellationListener?.call();
    work.removeCancellationListener = null;
    work.ticket.cancellation.cancel();
    try {
      work.onDiscarded?.call();
    } catch (_) {
      // Cleanup callbacks must not block queue progress.
    }
  }

  void _pump() {
    if (_active != null) return;
    if (_disposed) {
      _completeIdleIfNeeded();
      return;
    }

    while (_pending.isNotEmpty) {
      _pending.sort((left, right) {
        final priority = left.priority.index.compareTo(right.priority.index);
        return priority != 0
            ? priority
            : left.sequence.compareTo(right.sequence);
      });
      final work = _pending.removeAt(0);
      work.removeCancellationListener?.call();
      work.removeCancellationListener = null;
      if (work.ticket.cancellation.isCancelled) {
        _cancelledBeforeStartCount++;
        _discard(work);
        continue;
      }

      _active = work;
      _idleCompleter ??= Completer<void>();
      _startedCount++;
      unawaited(_run(work));
      return;
    }
    _completeIdleIfNeeded();
  }

  Future<void> _run(_QueuedFrameDecode work) async {
    try {
      if (work.ticket.cancellation.isCancelled) {
        _cancelledBeforeStartCount++;
        _discard(work);
      } else {
        await work.decode();
        _completedCount++;
      }
    } catch (_) {
      // The decode owner reports decode failures; the queue only guarantees
      // that one failed request cannot stall later work.
      _completedCount++;
    } finally {
      if (identical(_active, work)) _active = null;
      _pump();
    }
  }

  void _completeIdleIfNeeded() {
    if (_active != null || _pending.isNotEmpty) return;
    final completer = _idleCompleter;
    _idleCompleter = null;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }

  Future<void> dispose() {
    if (!_disposed) {
      _disposed = true;
      final pending = _pending.toList(growable: false);
      _pending.clear();
      for (final work in pending) {
        work.ticket.cancellation.cancel();
        _cancelledBeforeStartCount++;
        _discard(work);
      }
      _active?.ticket.cancellation.cancel();
    }
    _completeIdleIfNeeded();
    return whenIdle;
  }
}

class _QueuedFrameDecode {
  _QueuedFrameDecode({
    required this.ticket,
    required this.priority,
    required this.sequence,
    required this.decode,
    required this.onDiscarded,
  });

  final FrameTicket ticket;
  final FrameDecodePriority priority;
  final int sequence;
  final Future<void> Function() decode;
  final void Function()? onDiscarded;

  void Function()? removeCancellationListener;
  bool discarded = false;
}
