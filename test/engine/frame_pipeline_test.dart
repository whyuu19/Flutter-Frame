import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frame/engine/frame_pipeline.dart';

class _FakeDecodedFrame implements DecodedVideoFrame {
  _FakeDecodedFrame({
    this.presentationTimeMicroseconds = 0,
  }) : estimatedBytes = 1024;

  @override
  final int presentationTimeMicroseconds;

  @override
  final int estimatedBytes;

  @override
  bool get hasExactPresentationTimestamp => false;

  int disposeCount = 0;

  @override
  void dispose() => disposeCount++;
}

class _FakeFrameProvider implements FrameProvider {
  bool disposed = false;

  @override
  Future<FrameResult?> decode(FrameTicket ticket) async {
    ticket.cancellation.throwIfCancelled();
    final frame = _FakeDecodedFrame(
      presentationTimeMicroseconds:
          ticket.request.sourceFrame * 33333,
    );
    return FrameResult(
      ticket: ticket,
      frame: frame,
      decodeLatency: const Duration(milliseconds: 4),
    );
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

void main() {
  group('FrameRequestGate', () {
    test('new request replaces only the previous request for the same clip', () {
      final gate = FrameRequestGate()..beginSession('project-a');
      final clipOneOld = gate.issue(
        clipId: 'clip-1',
        assetId: 'asset-1',
        timelineFrame: 10,
        sourceFrame: 10,
      );
      final clipTwo = gate.issue(
        clipId: 'clip-2',
        assetId: 'asset-2',
        timelineFrame: 10,
        sourceFrame: 30,
      );
      final clipOneNew = gate.issue(
        clipId: 'clip-1',
        assetId: 'asset-1',
        timelineFrame: 11,
        sourceFrame: 11,
      );

      expect(clipOneOld.cancellation.isCancelled, isTrue);
      expect(gate.isCurrent(clipOneOld), isFalse);
      expect(gate.isCurrent(clipTwo), isTrue);
      expect(gate.isCurrent(clipOneNew), isTrue);
      gate.dispose();
    });

    test('session change invalidates and cancels all outstanding requests', () {
      final gate = FrameRequestGate()..beginSession('project-a');
      final first = gate.issue(
        clipId: 'clip-1',
        assetId: 'asset-1',
        timelineFrame: 10,
        sourceFrame: 10,
      );
      final oldGeneration = first.request.sessionGeneration;

      gate.beginSession('project-b');

      expect(first.cancellation.isCancelled, isTrue);
      expect(gate.isCurrent(first), isFalse);
      expect(gate.generation, greaterThan(oldGeneration));
      gate.dispose();
    });

    test('seek invalidation rejects late completion from the old generation', () {
      final gate = FrameRequestGate()..beginSession('project-a');
      final beforeSeek = gate.issue(
        clipId: 'clip-1',
        assetId: 'asset-1',
        timelineFrame: 10,
        sourceFrame: 10,
      );

      gate.invalidate();

      expect(beforeSeek.cancellation.isCancelled, isTrue);
      expect(gate.isCurrent(beforeSeek), isFalse);
      final afterSeek = gate.issue(
        clipId: 'clip-1',
        assetId: 'asset-1',
        timelineFrame: 80,
        sourceFrame: 80,
      );
      expect(gate.isCurrent(afterSeek), isTrue);
      gate.dispose();
    });

    test('completed ticket can be finished only while it remains current', () {
      final gate = FrameRequestGate()..beginSession('project-a');
      final ticket = gate.issue(
        clipId: 'clip-1',
        assetId: 'asset-1',
        timelineFrame: 5,
        sourceFrame: 5,
      );

      expect(gate.finish(ticket), isTrue);
      expect(gate.isCurrent(ticket), isFalse);
      expect(gate.finish(ticket), isFalse);
      gate.dispose();
    });

    test('disposed gate cancels work and rejects future requests', () {
      final gate = FrameRequestGate()..beginSession('project-a');
      final ticket = gate.issue(
        clipId: 'clip-1',
        assetId: 'asset-1',
        timelineFrame: 0,
        sourceFrame: 0,
      );

      gate.dispose();

      expect(ticket.cancellation.isCancelled, isTrue);
      expect(gate.isCurrent(ticket), isFalse);
      expect(
        () => gate.issue(
          clipId: 'clip-1',
          assetId: 'asset-1',
          timelineFrame: 1,
          sourceFrame: 1,
        ),
        throwsStateError,
      );
    });
  });

  group('FrameProvider contract and result ownership', () {
    test('stale results can be rejected and decoded resources disposed', () async {
      final gate = FrameRequestGate()..beginSession('project-a');
      final provider = _FakeFrameProvider();
      final oldTicket = gate.issue(
        clipId: 'clip-1',
        assetId: 'asset-1',
        timelineFrame: 1,
        sourceFrame: 1,
      );
      final result = await provider.decode(oldTicket);
      expect(result, isNotNull);

      gate.invalidate();

      expect(gate.isCurrent(oldTicket), isFalse);
      result!.dispose();
      result.dispose();
      expect((result.frame as _FakeDecodedFrame).disposeCount, 1);

      await provider.dispose();
      expect(provider.disposed, isTrue);
      gate.dispose();
    });
  });

  group('PlaybackMetrics', () {
    test('counters are tracked and latency samples stay bounded', () {
      final metrics = PlaybackMetrics(maxLatencySamples: 3)
        ..recordRequest()
        ..recordRequest()
        ..recordPresented()
        ..recordDropped()
        ..recordStale()
        ..recordCancelled()
        ..recordDecodeLatency(const Duration(milliseconds: 1))
        ..recordDecodeLatency(const Duration(milliseconds: 2))
        ..recordDecodeLatency(const Duration(milliseconds: 3))
        ..recordDecodeLatency(const Duration(milliseconds: 4));

      final snapshot = metrics.snapshot;
      expect(snapshot.requestedFrames, 2);
      expect(snapshot.presentedFrames, 1);
      expect(snapshot.droppedFrames, 1);
      expect(snapshot.staleFrames, 1);
      expect(snapshot.cancelledFrames, 1);
      expect(snapshot.decodeLatencySamplesMicroseconds, [2000, 3000, 4000]);
      expect(snapshot.averageDecodeLatencyMicroseconds, 3000);
    });

    test('rejects invalid sample capacity and negative latency', () {
      expect(() => PlaybackMetrics(maxLatencySamples: 0), throwsArgumentError);
      final metrics = PlaybackMetrics();
      expect(
        () => metrics.recordDecodeLatency(const Duration(microseconds: -1)),
        throwsArgumentError,
      );
    });
  });
}
