import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'frame_pipeline.dart';

class AndroidFrameSource {
  const AndroidFrameSource({required this.path});
  final String path;
}

abstract interface class AndroidFrameSourceResolver {
  Future<AndroidFrameSource?> resolve(String assetId);
}

class MapAndroidFrameSourceResolver implements AndroidFrameSourceResolver {
  const MapAndroidFrameSourceResolver(this.sources);
  final Map<String, AndroidFrameSource> sources;

  @override
  Future<AndroidFrameSource?> resolve(String assetId) async => sources[assetId];
}

abstract interface class AndroidFrameChannel {
  Future<Map<Object?, Object?>?> invokeMapMethod(
    String method, [
    Map<String, Object?>? arguments,
  ]);

  Future<Object?> invokeMethod(
    String method, [
    Map<String, Object?>? arguments,
  ]);
}

class MethodChannelAndroidFrameChannel implements AndroidFrameChannel {
  MethodChannelAndroidFrameChannel([
    MethodChannel channel = const MethodChannel(
      AndroidFrameProvider.channelName,
    ),
  ]) : _channel = channel;

  final MethodChannel _channel;

  @override
  Future<Map<Object?, Object?>?> invokeMapMethod(
    String method, [
    Map<String, Object?>? arguments,
  ]) => _channel.invokeMapMethod<Object?, Object?>(method, arguments);

  @override
  Future<Object?> invokeMethod(
    String method, [
    Map<String, Object?>? arguments,
  ]) => _channel.invokeMethod<Object?>(method, arguments);
}

/// JPEG bytes are Dart-owned after the platform-channel response. The frame
/// contract requires the consumer to call [dispose] after presentation/reject.
class AndroidEncodedVideoFrame implements DecodedVideoFrame {
  AndroidEncodedVideoFrame({
    required Uint8List encodedBytes,
    required this.presentationTimeMicroseconds,
    required this.hasExactPresentationTimestamp,
    required this.width,
    required this.height,
    this.rotationDegrees = 0,
  }) : _encodedBytes = encodedBytes {
    if (width <= 0 || height <= 0) {
      throw ArgumentError('Decoded frame dimensions must be positive.');
    }
  }

  Uint8List? _encodedBytes;

  Uint8List get encodedBytes {
    final bytes = _encodedBytes;
    if (bytes == null) throw StateError('Decoded frame has been disposed.');
    return bytes;
  }

  @override
  final int presentationTimeMicroseconds;

  @override
  final bool hasExactPresentationTimestamp;

  final int width;
  final int height;
  final int rotationDegrees;

  @override
  int get estimatedBytes => width * height * 4;

  @override
  void dispose() {
    _encodedBytes = null;
  }
}

/// Result of pulling one frame from a persistent Android playback session.
class AndroidPlaybackFrameResult {
  const AndroidPlaybackFrameResult({this.frame, this.isEndOfStream = false});

  final AndroidEncodedVideoFrame? frame;
  final bool isEndOfStream;
}

/// Contract for the persistent sequential decoder used by integrated playback.
abstract interface class PersistentPlaybackFrameSource {
  Future<void> openPlaybackSession({
    required String assetId,
    required String sessionId,
    int startTimeMicroseconds = 0,
  });

  Future<AndroidPlaybackFrameResult?> nextPlaybackFrame({
    required String sessionId,
    required String requestId,
    required FrameCancellation cancellation,
  });

  Future<void> seekPlaybackSession({
    required String sessionId,
    required int timeMicroseconds,
  });

  Future<void> closePlaybackSession(String sessionId);
}

/// Android frame provider using MediaExtractor and MediaCodec. Random-access
/// decoding remains the seek/scrub path; persistent sessions are an isolated
/// pull API whose sustained presentation performance must be validated.
class AndroidFrameProvider implements FrameProvider, PersistentPlaybackFrameSource {
  AndroidFrameProvider({
    required this.sourceResolver,
    AndroidFrameChannel? channel,
    this.maxWidth = 1280,
    this.maxHeight = 1280,
    this.jpegQuality = 92,
    this.playbackMaxWidth = 720,
    this.playbackMaxHeight = 1280,
    this.playbackJpegQuality = 82,
  }) : _channel = channel ?? MethodChannelAndroidFrameChannel() {
    if (maxWidth <= 0 ||
        maxHeight <= 0 ||
        maxWidth > 4096 ||
        maxHeight > 4096) {
      throw ArgumentError('Frame bounds must be between 1 and 4096 pixels.');
    }
    if (jpegQuality < 50 || jpegQuality > 100) {
      throw ArgumentError.value(jpegQuality, 'jpegQuality');
    }
    if (playbackMaxWidth <= 0 ||
        playbackMaxHeight <= 0 ||
        playbackMaxWidth > 4096 ||
        playbackMaxHeight > 4096) {
      throw ArgumentError('Playback frame bounds must be between 1 and 4096 pixels.');
    }
    if (playbackJpegQuality < 50 || playbackJpegQuality > 100) {
      throw ArgumentError.value(playbackJpegQuality, 'playbackJpegQuality');
    }
  }

  static const String channelName = 'com.flutterframe/media_frames';

  final AndroidFrameSourceResolver sourceResolver;
  final AndroidFrameChannel _channel;
  final int maxWidth;
  final int maxHeight;
  final int jpegQuality;
  final int playbackMaxWidth;
  final int playbackMaxHeight;
  final int playbackJpegQuality;
  final Map<String, String> _openedAssets = <String, String>{};
  final Set<String> _playbackSessionIds = <String>{};

  bool _disposed = false;

  @override
  Future<FrameResult?> decode(FrameTicket ticket) async {
    if (_disposed) throw StateError('AndroidFrameProvider has been disposed.');
    if (ticket.cancellation.isCancelled) return null;

    final request = ticket.request;
    final sourceTimeUs = request.sourceTimeMicroseconds;
    if (sourceTimeUs == null) {
      throw ArgumentError(
        'Android frame requests require sourceTimeMicroseconds.',
      );
    }
    if (sourceTimeUs < 0) {
      throw ArgumentError.value(sourceTimeUs, 'sourceTimeMicroseconds');
    }

    final stopwatch = Stopwatch()..start();
    if (kDebugMode) {
      debugPrint(
        '[FlutterFramePreview] request '
        'project=${request.projectId} clip=${request.clipId} '
        'asset=${request.assetId} timeline_frame=${request.timelineFrame} '
        'source_frame=${request.sourceFrame} target_us=$sourceTimeUs '
        'generation=${request.sessionGeneration} sequence=${request.sequence}',
      );
    }
    final source = await sourceResolver.resolve(request.assetId);
    if (_disposed || ticket.cancellation.isCancelled) return null;
    if (source == null || source.path.trim().isEmpty) {
      throw StateError(
        'No imported file path exists for asset ${request.assetId}.',
      );
    }

    await _ensureAssetOpen(request.assetId, source.path);
    if (_disposed || ticket.cancellation.isCancelled) return null;

    final requestId = [
      request.projectId,
      request.clipId,
      request.sessionGeneration,
      request.sequence,
    ].join(':');
    void cancelNativeRequest() {
      unawaited(
        _channel.invokeMethod('cancelFrame', {'requestId': requestId}).then<void>(
          (_) {},
          onError: (Object _) {},
        ),
      );
    }

    final removeCancellationListener =
        ticket.cancellation.addListener(cancelNativeRequest);
    if (ticket.cancellation.isCancelled) {
      removeCancellationListener();
      return null;
    }

    Map<Object?, Object?>? response;
    try {
      response = await _channel.invokeMapMethod('decodeFrame', {
        'assetId': request.assetId,
        'requestId': requestId,
        'timeUs': sourceTimeUs,
        'maxWidth': maxWidth,
        'maxHeight': maxHeight,
        'jpegQuality': jpegQuality,
      });
    } catch (error) {
      stopwatch.stop();
      if (kDebugMode) {
        debugPrint(
          '[FlutterFramePreview] decode_error '
          'request=$requestId target_us=$sourceTimeUs '
          'elapsed_ms=${stopwatch.elapsedMilliseconds} error=$error',
        );
      }
      rethrow;
    } finally {
      removeCancellationListener();
    }
    stopwatch.stop();

    if (_disposed || ticket.cancellation.isCancelled || response == null) {
      if (kDebugMode) {
        debugPrint(
          '[FlutterFramePreview] decode_cancelled '
          'request=$requestId target_us=$sourceTimeUs '
          'elapsed_ms=${stopwatch.elapsedMilliseconds} '
          'disposed=$_disposed response_null=${response == null}',
        );
      }
      return null;
    }
    final rawBytes = response['bytes'];
    if (rawBytes is! Uint8List) {
      throw const FormatException(
        'Android frame response did not contain JPEG bytes.',
      );
    }

    if (response['timestampIsExact'] != true) {
      throw const FormatException(
        'MediaCodec provider response must include an actual presentation timestamp.',
      );
    }

    final frame = AndroidEncodedVideoFrame(
      encodedBytes: rawBytes,
      presentationTimeMicroseconds: _integer(
        response['timestampUs'],
        'timestampUs',
      ),
      hasExactPresentationTimestamp: response['timestampIsExact'] == true,
      width: _integer(response['width'], 'width'),
      height: _integer(response['height'], 'height'),
      rotationDegrees: _integer(response['rotationDegrees'] ?? 0, 'rotationDegrees'),
    );
    if (kDebugMode) {
      debugPrint(
        '[FlutterFramePreview] decoded '
        'request=$requestId target_us=$sourceTimeUs '
        'actual_pts_us=${frame.presentationTimeMicroseconds} '
        'delta_us=${frame.presentationTimeMicroseconds - sourceTimeUs} '
        'elapsed_ms=${stopwatch.elapsedMilliseconds} '
        'size=${frame.width}x${frame.height} '
        'rotation=${frame.rotationDegrees}',
      );
    }
    if (ticket.cancellation.isCancelled) {
      frame.dispose();
      return null;
    }

    return FrameResult(
      ticket: ticket,
      frame: frame,
      decodeLatency: stopwatch.elapsed,
    );
  }

  /// Opens one persistent native MediaCodec session for sequential frames.
  ///
  /// The imported asset is metadata-opened first. The native bridge enforces a
  /// small global session cap; callers must close sessions when clips leave the
  /// active Preview composition.
  @override
  Future<void> openPlaybackSession({
    required String assetId,
    required String sessionId,
    int startTimeMicroseconds = 0,
  }) async {
    if (_disposed) throw StateError('AndroidFrameProvider has been disposed.');
    if (assetId.trim().isEmpty || sessionId.trim().isEmpty ||
        startTimeMicroseconds < 0) {
      throw ArgumentError('Asset/session IDs and a non-negative start time are required.');
    }
    if (_playbackSessionIds.contains(sessionId)) {
      throw StateError('Playback session is already open.');
    }
    final source = await sourceResolver.resolve(assetId);
    if (_disposed) throw StateError('AndroidFrameProvider has been disposed.');
    if (source == null || source.path.trim().isEmpty) {
      throw StateError('No imported file path exists for asset $assetId.');
    }
    await _ensureAssetOpen(assetId, source.path);
    if (_disposed) throw StateError('AndroidFrameProvider has been disposed.');

    final metadata = await _channel.invokeMapMethod('startPlaybackSession', {
      'assetId': assetId,
      'sessionId': sessionId,
      'startTimeUs': startTimeMicroseconds,
    });
    if (_disposed) {
      await _channel.invokeMethod('closePlaybackSession', {'sessionId': sessionId});
      throw StateError('AndroidFrameProvider has been disposed.');
    }
    if (metadata == null) {
      throw StateError('Android could not start playback session $sessionId.');
    }
    _playbackSessionIds.add(sessionId);
  }

  /// Pulls exactly one decoded frame. Only one call may be outstanding for a
  /// given session. Null means cancelled; an explicit result marks end-of-stream.
  @override
  Future<AndroidPlaybackFrameResult?> nextPlaybackFrame({
    required String sessionId,
    required String requestId,
    required FrameCancellation cancellation,
  }) async {
    if (_disposed) throw StateError('AndroidFrameProvider has been disposed.');
    if (!_playbackSessionIds.contains(sessionId)) {
      throw StateError('Playback session is not open.');
    }
    if (requestId.trim().isEmpty) {
      throw ArgumentError.value(requestId, 'requestId');
    }
    if (cancellation.isCancelled) return null;

    void cancelNativeRequest() {
      unawaited(
        _channel.invokeMethod('cancelFrame', {'requestId': requestId}).then<void>(
          (_) {},
          onError: (Object _) {},
        ),
      );
    }

    final removeCancellationListener = cancellation.addListener(cancelNativeRequest);
    if (cancellation.isCancelled) {
      removeCancellationListener();
      return null;
    }

    Map<Object?, Object?>? response;
    try {
      response = await _channel.invokeMapMethod('nextPlaybackFrame', {
        'sessionId': sessionId,
        'requestId': requestId,
        'maxWidth': playbackMaxWidth,
        'maxHeight': playbackMaxHeight,
        'jpegQuality': playbackJpegQuality,
      });
    } finally {
      removeCancellationListener();
    }

    if (_disposed || cancellation.isCancelled || response == null) return null;
    if (response['endOfStream'] == true) {
      return const AndroidPlaybackFrameResult(isEndOfStream: true);
    }

    final rawBytes = response['bytes'];
    if (rawBytes is! Uint8List || response['timestampIsExact'] != true) {
      throw const FormatException(
        'Persistent Android decoder returned an invalid frame payload.',
      );
    }
    final frame = AndroidEncodedVideoFrame(
      encodedBytes: rawBytes,
      presentationTimeMicroseconds: _integer(
        response['timestampUs'],
        'timestampUs',
      ),
      hasExactPresentationTimestamp: true,
      width: _integer(response['width'], 'width'),
      height: _integer(response['height'], 'height'),
      rotationDegrees: _integer(response['rotationDegrees'] ?? 0, 'rotationDegrees'),
    );
    if (cancellation.isCancelled) {
      frame.dispose();
      return null;
    }
    return AndroidPlaybackFrameResult(frame: frame);
  }

  /// Repositions the existing decoder without opening a new MediaCodec.
  @override
  Future<void> seekPlaybackSession({
    required String sessionId,
    required int timeMicroseconds,
  }) async {
    if (_disposed) throw StateError('AndroidFrameProvider has been disposed.');
    if (!_playbackSessionIds.contains(sessionId)) {
      throw StateError('Playback session is not open.');
    }
    if (timeMicroseconds < 0) {
      throw ArgumentError.value(timeMicroseconds, 'timeMicroseconds');
    }
    await _channel.invokeMethod('seekPlaybackSession', {
      'sessionId': sessionId,
      'timeUs': timeMicroseconds,
    });
  }

  /// Closes the persistent decoder and releases its extractor/codec resources.
  @override
  Future<void> closePlaybackSession(String sessionId) async {
    if (!_playbackSessionIds.remove(sessionId)) return;
    await _channel.invokeMethod('closePlaybackSession', {'sessionId': sessionId});
  }

  Future<void> _ensureAssetOpen(String assetId, String path) async {
    if (_openedAssets[assetId] == path) return;
    if (_openedAssets.containsKey(assetId)) {
      await _channel.invokeMethod('closeAsset', {'assetId': assetId});
      _openedAssets.remove(assetId);
    }

    final metadata = await _channel.invokeMapMethod('openAsset', {
      'assetId': assetId,
      'path': path,
    });
    if (metadata == null) {
      throw StateError('Android could not open imported asset $assetId.');
    }
    if (_disposed) {
      await _channel.invokeMethod('closeAsset', {'assetId': assetId});
      return;
    }
    _openedAssets[assetId] = path;
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    final playbackIds = _playbackSessionIds.toList(growable: false);
    Object? firstError;
    for (final sessionId in playbackIds) {
      try {
        await _channel.invokeMethod('closePlaybackSession', {'sessionId': sessionId});
      } catch (error) {
        firstError ??= error;
      }
    }
    _playbackSessionIds.clear();

    final assetIds = _openedAssets.keys.toList(growable: false);
    for (final assetId in assetIds) {
      try {
        await _channel.invokeMethod('closeAsset', {'assetId': assetId});
      } catch (error) {
        firstError ??= error;
      }
    }
    _openedAssets.clear();
    if (firstError != null) throw firstError;
  }

  int _integer(Object? value, String field) {
    if (value is int) return value;
    if (value is num && value.isFinite && value == value.roundToDouble()) {
      return value.toInt();
    }
    throw FormatException('Android frame response has invalid $field.');
  }
}
