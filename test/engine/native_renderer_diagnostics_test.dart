import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frame/engine/native_renderer_diagnostics.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(NativeRendererDiagnostics.channelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('runs the deterministic CPU reference self-test over the control channel', () async {
    MethodCall? receivedCall;
    messenger.setMockMethodCallHandler(channel, (call) async {
      receivedCall = call;
      return <String, Object?>{
        'ok': true,
        'backend': 'cpu-reference',
        'deterministic': true,
        'frameIdentityChangesOutput': true,
        'checksum': '12345',
      };
    });

    final result = await NativeRendererDiagnostics().runCpuReferenceSelfTest();

    expect(receivedCall?.method, 'runCpuReferenceSelfTest');
    expect(result['backend'], 'cpu-reference');
    expect(result['deterministic'], isTrue);
  });

  test('rejects an empty native diagnostics response', () async {
    messenger.setMockMethodCallHandler(channel, (call) async => null);

    await expectLater(
      NativeRendererDiagnostics().getDiagnostics(),
      throwsA(isA<PlatformException>()),
    );
  });
}
