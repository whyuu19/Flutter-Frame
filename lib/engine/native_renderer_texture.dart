import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Controls the native video-layer output texture used by native-first Editor Play.
/// JPEG remains the compatibility path until device acceptance is complete.
class NativeRendererTextureController {
  NativeRendererTextureController({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'com.flutterframe/native_renderer';

  final MethodChannel _channel;
  int? _textureId;

  int? get textureId => _textureId;

  Future<int> create({required int width, required int height}) async {
    final response = await _invokeMap('createOutputTexture', {
      'width': width,
      'height': height,
    });
    final id = response['textureId'];
    if (id is! int || id < 0) {
      throw PlatformException(
        code: 'invalid_native_texture_id',
        message: 'Android did not return a valid output texture ID.',
        details: response,
      );
    }
    _textureId = id;
    return id;
  }

  Future<void> resize({required int width, required int height}) async {
    await _invokeMap('resizeOutputTexture', {
      'width': width,
      'height': height,
    });
  }

  Future<void> renderTestFrame(int frameIndex) async {
    if (frameIndex < 0) {
      throw ArgumentError.value(frameIndex, 'frameIndex');
    }
    await _invokeMap('renderGpuTestFrame', {'frameIndex': frameIndex});
  }

  Future<void> trimResources() async {
    await _invokeMap('trimGpuResources');
  }

  Future<void> dispose() async {
    if (_textureId == null) return;
    try {
      await _invokeMap('releaseOutputTexture');
    } finally {
      _textureId = null;
    }
  }

  Future<Map<String, Object?>> _invokeMap(
    String method, [
    Map<String, Object?> arguments = const {},
  ]) async {
    final response = await _channel.invokeMapMethod<String, Object?>(
      method,
      arguments,
    );
    if (response == null || response['ok'] != true) {
      throw PlatformException(
        code: 'native_renderer_command_failed',
        message: 'Android did not confirm native renderer command: $method.',
        details: response,
      );
    }
    return Map<String, Object?>.unmodifiable(response);
  }
}

/// Displays a texture allocated by [NativeRendererTextureController].
class NativeRendererTextureView extends StatelessWidget {
  const NativeRendererTextureView({
    required this.textureId,
    super.key,
  });

  final int textureId;

  @override
  Widget build(BuildContext context) => Texture(textureId: textureId);
}
