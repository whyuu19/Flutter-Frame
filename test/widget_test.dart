import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frame/data/project_repository.dart';
import 'package:flutter_frame/main.dart';

void main() {
  late Directory tempDirectory;
  late ProjectRepository repository;

  setUp(() async {
    tempDirectory = await Directory.systemTemp.createTemp('flutter_frame_widget_');
    repository = ProjectRepository(directory: tempDirectory);
  });

  tearDown(() async {
    if (await tempDirectory.exists()) {
      await tempDirectory.delete(recursive: true);
    }
  });

  testWidgets('editor shell renders its main workspace', (tester) async {
    await tester.pumpWidget(MaterialApp(home: EditorScreen(repository: repository)));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('FLUTTER FRAME'), findsOneWidget);
    expect(find.text('TIMELINE'), findsOneWidget);
    expect(find.text('Export'), findsOneWidget);
    expect(find.byTooltip('Save project'), findsOneWidget);
    expect(find.byTooltip('Open project'), findsOneWidget);
  });

  testWidgets('saved projects can be reopened after recreating the editor', (tester) async {
    await tester.pumpWidget(MaterialApp(home: EditorScreen(repository: repository)));
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byTooltip('Save project'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(await repository.listProjectIds(), hasLength(1));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpWidget(MaterialApp(home: EditorScreen(repository: repository)));
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byTooltip('Open project'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.widgetWithText(ListTile, 'Untitled composition'), findsOneWidget);
    await tester.tap(find.widgetWithText(ListTile, 'Untitled composition'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Project dibuka: Untitled composition'), findsOneWidget);
  });

  testWidgets('new project creates a separate persisted document', (tester) async {
    await tester.pumpWidget(MaterialApp(home: EditorScreen(repository: repository)));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byTooltip('New project'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('New composition'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Second cut');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Create'));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Second cut'), findsOneWidget);
    expect(await repository.listProjectIds(), hasLength(2));
  });
}
