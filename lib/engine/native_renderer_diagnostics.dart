import 'package:flutter/services.dart';

/// Low-frequency diagnostics for the Phase 6 native renderer bring-up.
///
/// This API never transfers frame pixels. The production Preview continues to
/// use its existing provider until a later Phase 6 slice validates a texture
/// output adapter and decoded-buffer ownership.
class NativeRendererDiagnostics {
  NativeRendererDiagnostics({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'com.flutterframe/native_renderer';

  final MethodChannel _channel;

  Future<Map<String, Object?>> runCpuReferenceSelfTest() =>
      _invokeMap('runCpuReferenceSelfTest');

  Future<Map<String, Object?>> getDiagnostics() =>
      _invokeMap('getDiagnostics');

  Future<Map<String, Object?>> _invokeMap(String method) async {
    final response = await _channel.invokeMapMethod<String, Object?>(method);
    if (response == null) {
      throw PlatformException(
        code: 'empty_native_renderer_response',
        message: 'The Android native renderer returned no diagnostics.',
      );
    }
    if (response['ok'] != true) {
      throw PlatformException(
        code: 'native_renderer_self_test_failed',
        message: 'The Android native renderer did not confirm success.',
        details: response,
      );
    }
    return Map<String, Object?>.unmodifiable(response);
  }
}
