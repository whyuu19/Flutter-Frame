import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frame/engine/frame_decode_queue.dart';
import 'package:flutter_frame/engine/frame_pipeline.dart';

void main() {
  group('FrameDecodeQueue', () {
    test(
      'serializes work and prioritizes visible frames over prefetch',
      () async {
      final gate = FrameRequestGate()..beginSession('project-queue');
      final queue = FrameDecodeQueue(maxPendingRequests: 2);
      final activeStarted = Completer<void>();
      final releaseActive = Completer<void>();
      final started = <String>[];
      final discarded = <String>[];
      var activeCount = 0;
      var maxActiveCount = 0;

      Future<void> run(String label, {Completer<void>? waitFor}) async {
        activeCount++;
        if (activeCount > maxActiveCount) maxActiveCount = activeCount;
        if (waitFor != null) {
          activeStarted.complete();
          await waitFor.future;
        }
        started.add(label);
        activeCount--;
      }

      FrameTicket ticket(String clipId) => gate.issue(
        clipId: clipId,
        assetId: 'asset-$clipId',
        timelineFrame: 0,
        sourceFrame: 0,
      );

      queue.enqueue(
        ticket: ticket('active'),
        decode: () => run('active', waitFor: releaseActive),
      );
      await activeStarted.future;

      queue.enqueue(
        ticket: ticket('reverse'),
        priority: FrameDecodePriority.reversePrefetch,
        decode: () => run('reverse'),
        onDiscarded: () => discarded.add('reverse'),
      );
      queue.enqueue(
        ticket: ticket('forward'),
        priority: FrameDecodePriority.forwardPrefetch,
        decode: () => run('forward'),
      );
      queue.enqueue(
        ticket: ticket('visible'),
        priority: FrameDecodePriority.visibleFrame,
        decode: () => run('visible'),
      );

      expect(queue.snapshot.isActive, isTrue);
      expect(queue.snapshot.pendingCount, 2);
      expect(queue.snapshot.peakPendingCount, 2);
      expect(queue.snapshot.capacityDroppedCount, 1);
      expect(discarded, <String>['reverse']);

      releaseActive.complete();
      await queue.whenIdle;

      expect(started, <String>['active', 'visible', 'forward']);
      expect(maxActiveCount, 1);
      expect(queue.snapshot.pendingCount, 0);
      expect(queue.snapshot.completedCount, 3);
      await queue.dispose();
    });

    test('coalesces a cancelled pending request for the same clip', () async {
      final gate = FrameRequestGate()..beginSession('project-coalesce');
      final queue = FrameDecodeQueue(maxPendingRequests: 2);
      final activeStarted = Completer<void>();
      final releaseActive = Completer<void>();
      final started = <String>[];

      queue.enqueue(
        ticket: gate.issue(
          clipId: 'active',
          assetId: 'asset-active',
          timelineFrame: 0,
          sourceFrame: 0,
        ),
        decode: () async {
          activeStarted.complete();
          await releaseActive.future;
          started.add('active');
        },
      );
      await activeStarted.future;

      final oldTicket = gate.issue(
        clipId: 'target',
        assetId: 'asset-target',
        timelineFrame: 1,
        sourceFrame: 1,
      );
      queue.enqueue(
        ticket: oldTicket,
        decode: () async => started.add('old'),
      );

      final latestTicket = gate.issue(
        clipId: 'target',
        assetId: 'asset-target',
        timelineFrame: 2,
        sourceFrame: 2,
      );
      expect(oldTicket.cancellation.isCancelled, isTrue);
      queue.enqueue(
        ticket: latestTicket,
        decode: () async => started.add('latest'),
      );

      expect(queue.snapshot.pendingCount, 1);
      expect(queue.snapshot.cancelledBeforeStartCount, 1);

      releaseActive.complete();
      await queue.whenIdle;
      expect(started, <String>['active', 'latest']);
      await queue.dispose();
    });

    test('invalidating a session safely removes queued cancellation listeners',
        () async {
      final gate = FrameRequestGate()..beginSession('project-invalidate');
      final queue = FrameDecodeQueue(maxPendingRequests: 2);
      final activeStarted = Completer<void>();
      final releaseActive = Completer<void>();
      final activeTicket = gate.issue(
        clipId: 'active',
        assetId: 'asset-active',
        timelineFrame: 0,
        sourceFrame: 0,
      );
      final pendingTicket = gate.issue(
        clipId: 'pending',
        assetId: 'asset-pending',
        timelineFrame: 1,
        sourceFrame: 1,
      );

      queue.enqueue(
        ticket: activeTicket,
        decode: () async {
          activeStarted.complete();
          await releaseActive.future;
        },
      );
      await activeStarted.future;
      queue.enqueue(ticket: pendingTicket, decode: () async {});

      expect(() => gate.invalidate(), returnsNormally);
      expect(activeTicket.cancellation.isCancelled, isTrue);
      expect(pendingTicket.cancellation.isCancelled, isTrue);
      expect(queue.snapshot.pendingCount, 0);

      releaseActive.complete();
      await queue.whenIdle;
      await queue.dispose();
    });

    test('cancels pending and active work during disposal', () async {
      final gate = FrameRequestGate()..beginSession('project-dispose');
      final queue = FrameDecodeQueue(maxPendingRequests: 2);
      final activeStarted = Completer<void>();
      final releaseActive = Completer<void>();
      final activeTicket = gate.issue(
        clipId: 'active',
        assetId: 'asset-active',
        timelineFrame: 0,
        sourceFrame: 0,
      );
      final pendingTicket = gate.issue(
        clipId: 'pending',
        assetId: 'asset-pending',
        timelineFrame: 1,
        sourceFrame: 1,
      );

      queue.enqueue(
        ticket: activeTicket,
        decode: () async {
          activeStarted.complete();
          await releaseActive.future;
        },
      );
      await activeStarted.future;
      queue.enqueue(ticket: pendingTicket, decode: () async {});

      final disposing = queue.dispose();
      expect(activeTicket.cancellation.isCancelled, isTrue);
      expect(pendingTicket.cancellation.isCancelled, isTrue);
      expect(queue.snapshot.pendingCount, 0);

      releaseActive.complete();
      await disposing;
      expect(queue.snapshot.isActive, isFalse);
    });
  });
}
