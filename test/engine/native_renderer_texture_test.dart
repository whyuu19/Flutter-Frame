import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frame/engine/native_renderer_texture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(NativeRendererTextureController.channelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('creates a texture and uses the returned native ID', () async {
    final methods = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      return <String, Object?>{'ok': true, 'textureId': 42};
    });

    final controller = NativeRendererTextureController();
    expect(await controller.create(width: 640, height: 360), 42);
    expect(controller.textureId, 42);
    await controller.renderTestFrame(7);
    await controller.dispose();

    expect(methods, [
      'createOutputTexture',
      'renderGpuTestFrame',
      'releaseOutputTexture',
    ]);
    expect(controller.textureId, isNull);
  });

  test('rejects a non-confirmed texture command', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      return <String, Object?>{'ok': false};
    });

    final controller = NativeRendererTextureController();
    await expectLater(
      controller.create(width: 640, height: 360),
      throwsA(isA<PlatformException>()),
    );
  });
}
