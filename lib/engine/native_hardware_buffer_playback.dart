import 'package:flutter/services.dart';

import 'android_frame_provider.dart';
import 'frame_pipeline.dart';
import 'native_renderer_texture.dart';

/// A frame already presented by Android into a Flutter texture. Dart owns
/// only timestamp and display metadata, not the imported GPU image.
class NativeTextureVideoFrame implements DecodedVideoFrame {
  const NativeTextureVideoFrame({
    required this.textureId,
    required this.presentationTimeMicroseconds,
    required this.width,
    required this.height,
    this.rotationDegrees = 0,
  });

  final int textureId;
  @override
  final int presentationTimeMicroseconds;
  final int width;
  final int height;
  final int rotationDegrees;

  @override
  bool get hasExactPresentationTimestamp => true;

  @override
  int get estimatedBytes => width * height * 4;

  @override
  void dispose() {
    // The SurfaceProducer texture is owned by the source controller.
  }
}

/// Prefers MediaCodec -> ImageReader/HardwareBuffer -> JNI/GLES -> Flutter
/// texture, and falls back to the existing JPEG decoder when native startup
/// is unsupported by the device or driver.
class NativeFirstPersistentPlaybackFrameSource
    implements PersistentPlaybackFrameSource {
  NativeFirstPersistentPlaybackFrameSource({
    required this.sourceResolver,
    required this.fallback,
    MethodChannel? channel,
    NativeRendererTextureController? textureController,
  }) : _channel = channel ?? const MethodChannel(channelName),
       _textureController =
           textureController ?? NativeRendererTextureController();

  static const String channelName = 'com.flutterframe/native_preview';

  final AndroidFrameSourceResolver sourceResolver;
  final PersistentPlaybackFrameSource fallback;
  final MethodChannel _channel;
  final NativeRendererTextureController _textureController;
  final Set<String> _nativeSessions = <String>{};
  final Set<String> _fallbackSessions = <String>{};
  final Map<String, int> _textureIds = <String, int>{};
  bool _disposed = false;

  @override
  Future<void> openPlaybackSession({
    required String assetId,
    required String sessionId,
    int startTimeMicroseconds = 0,
  }) async {
    if (_disposed) throw StateError('Native playback source is disposed.');
    if (assetId.trim().isEmpty ||
        sessionId.trim().isEmpty ||
        startTimeMicroseconds < 0) {
      throw ArgumentError('Asset/session IDs and a valid start time are required.');
    }

    var nativeSessionOpened = false;
    try {
      final source = await sourceResolver.resolve(assetId);
      if (source == null || source.path.trim().isEmpty) {
        throw StateError('No imported media path exists for asset $assetId.');
      }
      final metadata = await _channel.invokeMapMethod<Object?, Object?>(
        'startHardwarePlaybackSession',
        <String, Object?>{
          'sessionId': sessionId,
          'path': source.path,
          'startTimeUs': startTimeMicroseconds,
        },
      );
      if (metadata == null) {
        throw StateError('Android returned no HardwareBuffer session metadata.');
      }
      nativeSessionOpened = true;
      final width = _readPositiveInt(metadata['width'], 'width');
      final height = _readPositiveInt(metadata['height'], 'height');
      final existingTextureId = _textureController.textureId;
      if (existingTextureId == null) {
        await _textureController.create(width: width, height: height);
      } else {
        await _textureController.resize(width: width, height: height);
      }
      final textureId = _textureController.textureId;
      if (textureId == null) {
        throw StateError('Native renderer did not retain its Flutter texture ID.');
      }
      _textureIds[sessionId] = textureId;
      _nativeSessions.add(sessionId);
      return;
    } catch (_) {
      if (nativeSessionOpened) {
        try {
          await _channel.invokeMethod<Object?>(
            'closeHardwarePlaybackSession',
            <String, Object?>{'sessionId': sessionId},
          );
        } catch (_) {}
      }
      if (_disposed) throw StateError('Native playback source is disposed.');
      await fallback.openPlaybackSession(
        assetId: assetId,
        sessionId: sessionId,
        startTimeMicroseconds: startTimeMicroseconds,
      );
      _fallbackSessions.add(sessionId);
    }
  }

  @override
  Future<AndroidPlaybackFrameResult?> nextPlaybackFrame({
    required String sessionId,
    required String requestId,
    required FrameCancellation cancellation,
  }) async {
    if (_disposed) throw StateError('Native playback source is disposed.');
    if (_fallbackSessions.contains(sessionId)) {
      return fallback.nextPlaybackFrame(
        sessionId: sessionId,
        requestId: requestId,
        cancellation: cancellation,
      );
    }
    if (!_nativeSessions.contains(sessionId)) {
      throw StateError('Native playback session is not open.');
    }
    if (cancellation.isCancelled) return null;
    final response = await _channel.invokeMapMethod<Object?, Object?>(
      'nextHardwarePlaybackFrame',
      <String, Object?>{'sessionId': sessionId, 'requestId': requestId},
    );
    if (_disposed || cancellation.isCancelled || response == null) return null;
    if (response['endOfStream'] == true) {
      return const AndroidPlaybackFrameResult(isEndOfStream: true);
    }
    if (response['timestampIsExact'] != true) {
      throw const FormatException(
        'Native HardwareBuffer frame did not contain an exact presentation timestamp.',
      );
    }
    final textureId = _textureIds[sessionId];
    if (textureId == null) {
      throw StateError('Native Preview texture is unavailable for this session.');
    }
    final frame = NativeTextureVideoFrame(
      textureId: textureId,
      presentationTimeMicroseconds:
          _readNonNegativeInt(response['timestampUs'], 'timestampUs'),
      width: _readPositiveInt(response['width'], 'width'),
      height: _readPositiveInt(response['height'], 'height'),
      rotationDegrees: _readNonNegativeInt(
        response['rotationDegrees'] ?? 0,
        'rotationDegrees',
      ),
    );
    if (cancellation.isCancelled) {
      frame.dispose();
      return null;
    }
    return AndroidPlaybackFrameResult(frame: frame);
  }

  @override
  Future<void> seekPlaybackSession({
    required String sessionId,
    required int timeMicroseconds,
  }) async {
    if (timeMicroseconds < 0) {
      throw ArgumentError.value(timeMicroseconds, 'timeMicroseconds');
    }
    if (_fallbackSessions.contains(sessionId)) {
      await fallback.seekPlaybackSession(
        sessionId: sessionId,
        timeMicroseconds: timeMicroseconds,
      );
      return;
    }
    if (!_nativeSessions.contains(sessionId)) {
      throw StateError('Native playback session is not open.');
    }
    await _channel.invokeMethod<Object?>(
      'seekHardwarePlaybackSession',
      <String, Object?>{'sessionId': sessionId, 'timeUs': timeMicroseconds},
    );
  }

  @override
  Future<void> closePlaybackSession(String sessionId) async {
    if (_fallbackSessions.remove(sessionId)) {
      await fallback.closePlaybackSession(sessionId);
      return;
    }
    if (_nativeSessions.remove(sessionId)) {
      _textureIds.remove(sessionId);
      await _channel.invokeMethod<Object?>(
        'closeHardwarePlaybackSession',
        <String, Object?>{'sessionId': sessionId},
      );
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    final nativeSessions = _nativeSessions.toList(growable: false);
    final fallbackSessions = _fallbackSessions.toList(growable: false);
    for (final sessionId in nativeSessions) {
      try {
        await _channel.invokeMethod<Object?>(
          'closeHardwarePlaybackSession',
          <String, Object?>{'sessionId': sessionId},
        );
      } catch (_) {}
    }
    for (final sessionId in fallbackSessions) {
      try {
        await fallback.closePlaybackSession(sessionId);
      } catch (_) {}
    }
    _nativeSessions.clear();
    _fallbackSessions.clear();
    _textureIds.clear();
    // The Activity owns the SurfaceProducer texture; it is released with NativeRendererHost.
  }

  static int _readPositiveInt(Object? value, String name) {
    final parsed = _readNonNegativeInt(value, name);
    if (parsed <= 0) throw FormatException('Native $name must be positive.');
    return parsed;
  }

  static int _readNonNegativeInt(Object? value, String name) {
    if (value is int && value >= 0) return value;
    if (value is num && value >= 0 && value == value.roundToDouble()) {
      return value.toInt();
    }
    throw FormatException('Native $name must be a non-negative integer.');
  }
}
