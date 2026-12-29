import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frame/data/project_repository.dart';
import 'package:flutter_frame/domain/project_model.dart';
import 'package:flutter_frame/main.dart';

class _MemoryProjectStore implements ProjectStore {
  final Map<String, EditorProject> _projects = {};

  @override
  Future<void> save(EditorProject project) async {
    final errors = project.validate();
    if (errors.isNotEmpty) throw ArgumentError(errors);
    _projects[project.id] = project;
  }

  @override
  Future<EditorProject?> load(String projectId) async => _projects[projectId];

  @override
  Future<List<String>> listProjectIds() async {
    final ids = _projects.keys.toList()..sort();
    return ids;
  }

  @override
  Future<bool> delete(String projectId) async =>
      _projects.remove(projectId) != null;
}

void main() {
  testWidgets('editor shell renders its main workspace', (tester) async {
    final repository = _MemoryProjectStore();
    await tester.pumpWidget(
      MaterialApp(home: EditorScreen(repository: repository)),
    );
    await tester.pump();

    expect(find.text('FLUTTER FRAME'), findsOneWidget);
    expect(find.text('TIMELINE'), findsOneWidget);
    expect(find.text('Export'), findsOneWidget);
    expect(find.byTooltip('Save project'), findsOneWidget);
    expect(find.byTooltip('Open project'), findsOneWidget);
    expect(find.byTooltip('New project'), findsOneWidget);
    expect(find.byTooltip('Split clip'), findsOneWidget);
    expect(find.byTooltip('Delete clip'), findsOneWidget);
    expect(find.byTooltip('Clip inspector'), findsOneWidget);
  });

  testWidgets('new, save, and open project flows use the project store',
      (tester) async {
    final repository = _MemoryProjectStore();
    await tester.pumpWidget(
      MaterialApp(home: EditorScreen(repository: repository)),
    );
    await tester.pump();

    await tester.tap(find.byTooltip('Save project'));
    await tester.pump();
    await tester.pump();
    expect(await repository.listProjectIds(), hasLength(1));

    await tester.tap(find.byTooltip('New project'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Second cut');
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    expect(find.text('Second cut'), findsOneWidget);
    expect(await repository.listProjectIds(), hasLength(2));

    await tester.tap(find.byTooltip('Open project'));
    await tester.pumpAndSettle();
    expect(find.text('Untitled composition'), findsWidgets);
    await tester.tap(find.text('Untitled composition').last);
    await tester.pumpAndSettle();

    expect(find.text('Untitled composition'), findsOneWidget);
  });

  testWidgets('home screen is the initial studio and shows an empty state',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(repository: _MemoryProjectStore())),
    );
    await tester.pumpAndSettle();

    expect(find.text('FLUTTER FRAME'), findsOneWidget);
    expect(find.text('Recent projects'), findsOneWidget);
    expect(find.text('Create New Project'), findsOneWidget);
    expect(find.text('Your next edit starts here'), findsOneWidget);
  });

  testWidgets('home creates a named project and stores it before editing',
      (tester) async {
    final repository = _MemoryProjectStore();
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(repository: repository)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Create New Project'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Home draft');
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    expect(find.text('Home draft'), findsOneWidget);
    expect(find.text('TIMELINE'), findsOneWidget);
    expect(await repository.listProjectIds(), hasLength(1));
  });

}

  testWidgets('timeline split, undo, redo, and delete update the visible clips',
      (tester) async {
    final repository = _MemoryProjectStore();
    await tester.pumpWidget(
      MaterialApp(home: EditorScreen(repository: repository)),
    );
    await tester.pump();

    expect(find.text('Text • Title'), findsOneWidget);
    await tester.tap(find.byTooltip('Split clip'));
    await tester.pump();
    expect(find.text('Text • Title'), findsNWidgets(2));

    await tester.tap(find.byTooltip('Undo'));
    await tester.pump();
    expect(find.text('Text • Title'), findsOneWidget);

    await tester.tap(find.byTooltip('Redo'));
    await tester.pump();
    expect(find.text('Text • Title'), findsNWidgets(2));

    await tester.tap(find.byTooltip('Delete clip'));
    await tester.pump();
    expect(find.text('Text • Title'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();
    final projects = await repository.listProjectIds();
    expect(projects, hasLength(1));
    final saved = await repository.load(projects.single);
    expect(saved!.tracks.first.clips, hasLength(1));
  });
