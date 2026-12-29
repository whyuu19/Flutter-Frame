import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frame/main.dart';

void main() {
  testWidgets('editor shell renders its main workspace', (tester) async {
    await tester.pumpWidget(const FlutterFrameApp());

    expect(find.text('FLUTTER FRAME'), findsOneWidget);
    expect(find.text('TIMELINE'), findsOneWidget);
    expect(find.text('Export'), findsOneWidget);
  });
}
