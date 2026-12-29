import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frame/data/project_repository.dart';
import 'package:flutter_frame/main.dart';

void main() {
  testWidgets('editor shell renders its main workspace', (tester) async {
    final directory = await Directory.systemTemp.createTemp('flutter_frame_widget_');
    addTearDown(() async {
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
    });
    final repository = ProjectRepository(directory: directory);

    await tester.pumpWidget(
      MaterialApp(home: EditorScreen(repository: repository)),
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('FLUTTER FRAME'), findsOneWidget);
    expect(find.text('TIMELINE'), findsOneWidget);
    expect(find.text('Export'), findsOneWidget);
    expect(find.byTooltip('Save project'), findsOneWidget);
    expect(find.byTooltip('Open project'), findsOneWidget);
    expect(find.byTooltip('New project'), findsOneWidget);
  });
}
