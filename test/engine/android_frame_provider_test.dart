import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frame/engine/android_frame_provider.dart';
import 'package:flutter_frame/engine/frame_pipeline.dart';

class _FakeChannel implements AndroidFrameChannel {
  final List<String> methods = <String>[];
  final List<Map<String, Object?>?> arguments = <Map<String, Object?>?>[];

  @override
  Future<Map<Object?, Object?>?> invokeMapMethod(
    String method, [
    Map<String, Object?>? arguments,
  ]) async {
    methods.add(method);
    this.arguments.add(arguments);
    if (method == 'openAsset') {
      return <Object?, Object?>{
        'durationUs': 4000000,
        'sourceWidth': 1920,
        'sourceHeight': 1080,
        'rotationDegrees': 0,
      };
    }
    if (method == 'startPlaybackSession') {
      return <Object?, Object?>{
        'durationUs': 4000000,
        'sourceWidth': 1920,
        'sourceHeight': 1080,
        'rotationDegrees': 0,
      };
    }
    if (method == 'nextPlaybackFrame') {
      return <Object?, Object?>{
        'bytes': Uint8List.fromList(<int>[5, 6, 7, 8]),
        'timestampUs': 33333,
        'timestampIsExact': true,
        'width': 640,
        'height': 360,
        'rotationDegrees': 0,
      };
    }
    if (method == 'decodeFrame') {
      return <Object?, Object?>{
        'bytes': Uint8List.fromList(<int>[1, 2, 3, 4]),
        'timestampUs': (arguments?['timeUs'] as int) - 1_000,
        'timestampIsExact': true,
        'width': 640,
        'height': 360,
        'rotationDegrees': 90,
      };
    }
    return null;
  }

  @override
  Future<Object?> invokeMethod(
    String method, [
    Map<String, Object?>? arguments,
  ]) async {
    methods.add(method);
    this.arguments.add(arguments);
    return true;
  }
}


class _BlockingDecodeChannel extends _FakeChannel {
  final Completer<void> decodeStarted = Completer<void>();
  final Completer<Map<Object?, Object?>?> decodeCompleter =
      Completer<Map<Object?, Object?>?>();

  @override
  Future<Map<Object?, Object?>?> invokeMapMethod(
    String method, [
    Map<String, Object?>? arguments,
  ]) {
    if (method == 'decodeFrame') {
      methods.add(method);
      this.arguments.add(arguments);
      if (!decodeStarted.isCompleted) decodeStarted.complete();
      return decodeCompleter.future;
    }
    return super.invokeMapMethod(method, arguments);
  }
}

class _BlockingPlaybackChannel extends _FakeChannel {
  final Completer<void> playbackFrameStarted = Completer<void>();
  final Completer<Map<Object?, Object?>?> playbackFrameCompleter =
      Completer<Map<Object?, Object?>?>();

  @override
  Future<Map<Object?, Object?>?> invokeMapMethod(
    String method, [
    Map<String, Object?>? arguments,
  ]) {
    if (method == 'nextPlaybackFrame') {
      methods.add(method);
      this.arguments.add(arguments);
      if (!playbackFrameStarted.isCompleted) {
        playbackFrameStarted.complete();
      }
      return playbackFrameCompleter.future;
    }
    return super.invokeMapMethod(method, arguments);
  }
}

FrameTicket _ticket(
  FrameRequestGate gate, {
  required String clipId,
  required int timeUs,
}) => gate.issue(
  clipId: clipId,
  assetId: 'asset-1',
  timelineFrame: 12,
  sourceFrame: 24,
  sourceTimeMicroseconds: timeUs,
);

void main() {
  group('AndroidFrameProvider', () {
    test(
      'opens each asset once and requests the ticket source timestamp',
      () async {
        final channel = _FakeChannel();
        final provider = AndroidFrameProvider(
          sourceResolver: const MapAndroidFrameSourceResolver({
            'asset-1': AndroidFrameSource(path: '/app/media/source.mp4'),
          }),
          channel: channel,
        );
        final gate = FrameRequestGate()..beginSession('project-1');

        final first = await provider.decode(
          _ticket(gate, clipId: 'clip-1', timeUs: 800000),
        );
        final second = await provider.decode(
          _ticket(gate, clipId: 'clip-2', timeUs: 1200000),
        );

        expect(
          channel.methods,
          <String>['openAsset', 'decodeFrame', 'decodeFrame'],
        );
        expect(channel.arguments[1]?['timeUs'], 800000);
        expect(channel.arguments[2]?['timeUs'], 1200000);
        expect(channel.arguments[1]?['requestId'], isA<String>());

        final frame = first!.frame as AndroidEncodedVideoFrame;
        expect(frame.width, 640);
        expect(frame.height, 360);
        expect(frame.hasExactPresentationTimestamp, isTrue);
        expect(frame.presentationTimeMicroseconds, 799000);
        expect(frame.rotationDegrees, 90);
        expect(frame.estimatedBytes, 640 * 360 * 4);
        expect(frame.encodedBytes, Uint8List.fromList(<int>[1, 2, 3, 4]));

        first.dispose();
        second!.dispose();
        expect(() => frame.encodedBytes, throwsStateError);

        await provider.dispose();
        expect(channel.methods.last, 'closeAsset');
      },
    );

    test('keeps one persistent session across sequential frame pulls and seek', () async {
      final channel = _FakeChannel();
      final provider = AndroidFrameProvider(
        sourceResolver: const MapAndroidFrameSourceResolver({
          'asset-1': AndroidFrameSource(path: '/app/media/source.mp4'),
        }),
        channel: channel,
      );

      await provider.openPlaybackSession(
        assetId: 'asset-1',
        sessionId: 'preview-clip-1',
      );
      final first = await provider.nextPlaybackFrame(
        sessionId: 'preview-clip-1',
        requestId: 'playback-1',
        cancellation: FrameCancellation(),
      );
      final second = await provider.nextPlaybackFrame(
        sessionId: 'preview-clip-1',
        requestId: 'playback-2',
        cancellation: FrameCancellation(),
      );
      await provider.seekPlaybackSession(
        sessionId: 'preview-clip-1',
        timeMicroseconds: 900000,
      );

      expect(first?.frame?.presentationTimeMicroseconds, 33333);
      expect(second?.frame?.presentationTimeMicroseconds, 33333);
      final playbackArgs = channel.arguments.firstWhere(
        (arguments) => arguments?['requestId'] == 'playback-1',
      )!;
      expect(playbackArgs['maxWidth'], 720);
      expect(playbackArgs['maxHeight'], 1280);
      expect(playbackArgs['jpegQuality'], 82);
      expect(
        channel.methods.where((method) => method == 'startPlaybackSession').length,
        1,
      );
      expect(
        channel.methods.where((method) => method == 'nextPlaybackFrame').length,
        2,
      );
      expect(
        channel.methods.where((method) => method == 'openAsset').length,
        1,
      );

      first?.frame?.dispose();
      second?.frame?.dispose();
      await provider.closePlaybackSession('preview-clip-1');
      await provider.dispose();
      expect(channel.methods, contains('seekPlaybackSession'));
      expect(channel.methods, contains('closePlaybackSession'));
      expect(channel.methods.last, 'closeAsset');
    });

    test('closes persistent playback sessions during provider disposal', () async {
      final channel = _FakeChannel();
      final provider = AndroidFrameProvider(
        sourceResolver: const MapAndroidFrameSourceResolver({
          'asset-1': AndroidFrameSource(path: '/app/media/source.mp4'),
        }),
        channel: channel,
      );
      await provider.openPlaybackSession(
        assetId: 'asset-1',
        sessionId: 'preview-clip-1',
      );

      await provider.dispose();

      expect(channel.methods, contains('closePlaybackSession'));
      expect(channel.methods.last, 'closeAsset');
    });

    test('cancels an in-flight persistent playback frame request', () async {
      final channel = _BlockingPlaybackChannel();
      final provider = AndroidFrameProvider(
        sourceResolver: const MapAndroidFrameSourceResolver({
          'asset-1': AndroidFrameSource(path: '/app/media/source.mp4'),
        }),
        channel: channel,
      );
      await provider.openPlaybackSession(
        assetId: 'asset-1',
        sessionId: 'preview-clip-1',
      );
      final cancellation = FrameCancellation();

      final pending = provider.nextPlaybackFrame(
        sessionId: 'preview-clip-1',
        requestId: 'playback-cancel-1',
        cancellation: cancellation,
      );
      await channel.playbackFrameStarted.future;
      cancellation.cancel();

      expect(channel.methods, contains('cancelFrame'));
      channel.playbackFrameCompleter.complete(null);
      expect(await pending, isNull);

      await provider.closePlaybackSession('preview-clip-1');
      await provider.dispose();
    });

    test('returns null without platform work when ticket is cancelled', () async {
      final channel = _FakeChannel();
      final provider = AndroidFrameProvider(
        sourceResolver: const MapAndroidFrameSourceResolver({
          'asset-1': AndroidFrameSource(path: '/app/media/source.mp4'),
        }),
        channel: channel,
      );
      final gate = FrameRequestGate()..beginSession('project-1');
      final ticket = _ticket(gate, clipId: 'clip-1', timeUs: 500000);
      ticket.cancellation.cancel();

      expect(await provider.decode(ticket), isNull);
      expect(channel.methods, isEmpty);
      await provider.dispose();
    });

    test('rejects requests without an explicit source timestamp', () async {
      final provider = AndroidFrameProvider(
        sourceResolver: const MapAndroidFrameSourceResolver({}),
        channel: _FakeChannel(),
      );
      final gate = FrameRequestGate()..beginSession('project-1');
      final ticket = gate.issue(
        clipId: 'clip-1',
        assetId: 'asset-1',
        timelineFrame: 12,
        sourceFrame: 24,
      );

      expect(provider.decode(ticket), throwsArgumentError);
      await provider.dispose();
    });

    test('dispose is idempotent and closes every opened asset', () async {
      final channel = _FakeChannel();
      final provider = AndroidFrameProvider(
        sourceResolver: const MapAndroidFrameSourceResolver({
          'asset-1': AndroidFrameSource(path: '/app/media/one.mp4'),
          'asset-2': AndroidFrameSource(path: '/app/media/two.mp4'),
        }),
        channel: channel,
      );
      final gate = FrameRequestGate()..beginSession('project-1');
      final first = await provider.decode(
        _ticket(gate, clipId: 'clip-1', timeUs: 100000),
      );
      final second = await provider.decode(
        gate.issue(
          clipId: 'clip-2',
          assetId: 'asset-2',
          timelineFrame: 2,
          sourceFrame: 2,
          sourceTimeMicroseconds: 200000,
        ),
      );
      first!.dispose();
      second!.dispose();

      await provider.dispose();
      await provider.dispose();

      expect(channel.methods.where((method) => method == 'closeAsset').length, 2);
      expect(
        () => provider.decode(
          _ticket(gate, clipId: 'clip-3', timeUs: 300000),
        ),
        throwsStateError,
      );
    });

    test('signals native cancellation while a decode request is in flight', () async {
      final channel = _BlockingDecodeChannel();
      final provider = AndroidFrameProvider(
        sourceResolver: const MapAndroidFrameSourceResolver({
          'asset-1': AndroidFrameSource(path: '/app/media/source.mp4'),
        }),
        channel: channel,
      );
      final gate = FrameRequestGate()..beginSession('project-1');
      final ticket = _ticket(gate, clipId: 'clip-1', timeUs: 900000);

      final pending = provider.decode(ticket);
      await channel.decodeStarted.future;
      ticket.cancellation.cancel();

      expect(channel.methods, contains('cancelFrame'));
      expect(channel.arguments.last?['requestId'], channel.arguments[1]?['requestId']);

      channel.decodeCompleter.complete(null);
      expect(await pending, isNull);
      await provider.dispose();
    });
  });
}
