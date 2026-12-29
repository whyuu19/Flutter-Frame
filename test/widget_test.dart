import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frame/data/media_import_service.dart';
import 'package:flutter_frame/data/project_repository.dart';
import 'package:flutter_frame/domain/project_model.dart';
import 'package:flutter_frame/main.dart';

class _FakeMediaImportService implements MediaImportService {
  _FakeMediaImportService(this.assets);

  final List<AssetReference> assets;

  @override
  Future<List<AssetReference>> pickAndImport({
    required String projectId,
    required TrackKind kind,
    required int frameRateNumerator,
    required int frameRateDenominator,
  }) async =>
      assets.where((asset) => asset.kind == kind).toList();
}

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
    expect(find.byTooltip('Media library'), findsOneWidget);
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
    final projectNameField = tester.widget<TextField>(find.byType(TextField));
    expect(projectNameField.autofocus, isFalse);
    expect(projectNameField.focusNode?.hasFocus, isTrue);
    await tester.enterText(find.byType(TextField), 'Home draft');
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    expect(find.text('Home draft'), findsOneWidget);
    expect(find.text('TIMELINE'), findsOneWidget);
    expect(await repository.listProjectIds(), hasLength(1));
  });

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
  testWidgets('track rows can be reordered from their drag handles',
      (tester) async {
    final repository = _MemoryProjectStore();
    await tester.pumpWidget(
      MaterialApp(home: EditorScreen(repository: repository)),
    );
    await tester.pump();

    final handle = find.byTooltip('Reorder track: Text • Title');
    expect(handle, findsOneWidget);

    // Use the same multi-event drag path as a real touch gesture. A single
    // large pointer jump can miss the intermediate reorder target updates.
    await tester.drag(handle, const Offset(0, 110));
    await tester.pumpAndSettle();

    final textTop = tester.getTopLeft(find.text('TEXT • TITLE')).dy;
    final shapeTop = tester.getTopLeft(find.text('SHAPE • ACCENT')).dy;
    expect(textTop, greaterThan(shapeTop));
  });

  testWidgets('media library imports assets and places selected media on timeline',
      (tester) async {
    final tempDirectory =
        await Directory.systemTemp.createTemp('flutter_frame_media_test_');
    final mediaFile = File('${tempDirectory.path}/sample.mp4');
    await mediaFile.writeAsBytes([0, 0, 0, 0]);
    final repository = _MemoryProjectStore();
    final importer = _FakeMediaImportService([
      AssetReference(
        id: 'sample-video',
        uri: mediaFile.path,
        kind: TrackKind.video,
        displayName: 'sample.mp4',
        durationFrames: 90,
        durationMilliseconds: 3000,
        width: 1280,
        height: 720,
        fileSizeBytes: 4,
        mimeType: 'video/mp4',
      ),
    ]);

    try {
      print('MEDIA_DIAG 01: mounting editor');
      await tester.pumpWidget(
        MaterialApp(
          home: EditorScreen(
            repository: repository,
            mediaImporter: importer,
          ),
        ),
      );
      await tester.pump();
      print('MEDIA_DIAG 02: editor mounted');

      print('MEDIA_DIAG 03: opening media library');
      await tester.tap(find.byTooltip('Media library'));
      print('MEDIA_DIAG 04: media library tap returned');
      // Advance the modal transition explicitly. pumpAndSettle can wait
      // indefinitely when an indeterminate progress animation is mounted.
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(find.text('MEDIA LIBRARY'), findsOneWidget);
      print('MEDIA_DIAG 05: sheet visible');

      print('MEDIA_DIAG 06: tapping Video');
      await tester.tap(find.text('Video'));
      print('MEDIA_DIAG 07: Video tap returned');
      // The fake importer completes asynchronously; flush its state updates
      // without waiting for every animation in the sheet to become idle.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
      print('MEDIA_DIAG 08: import pump sequence complete');
      expect(find.text('sample.mp4'), findsOneWidget);
      print('MEDIA_DIAG 09: imported asset visible');
      expect(find.textContaining('PROJECT ASSETS • 1'), findsOneWidget);

      print('MEDIA_DIAG 10: tapping Add to timeline');
      await tester.tap(find.byTooltip('Add to timeline'));
      print('MEDIA_DIAG 11: Add to timeline tap returned');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(find.text('SAMPLE.MP4'), findsOneWidget);
      print('MEDIA_DIAG 12: timeline clip visible');

      await tester.pump(const Duration(milliseconds: 700));
      print('MEDIA_DIAG 13: checking persisted project');
      final saved = await repository.load((await repository.listProjectIds()).single);
      print('MEDIA_DIAG 14: persisted project loaded');
      expect(saved!.assets.single.id, 'sample-video');
      expect(saved.tracks.any((track) => track.clips.any(
        (clip) => clip.assetId == 'sample-video',
      )), isTrue);
    } finally {
      await tempDirectory.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(seconds: 45)));

  testWidgets('timeline supports pinch zoom in and out', (tester) async {
    final repository = _MemoryProjectStore();
    await tester.pumpWidget(
      MaterialApp(home: EditorScreen(repository: repository)),
    );
    await tester.pump();

    final surface = tester.getRect(
      find.byKey(const ValueKey('timeline-gesture-surface')),
    );
    final y = surface.top + surface.height * 0.7;
    final firstStart = Offset(surface.left + surface.width * 0.40, y);
    final secondStart = Offset(surface.left + surface.width * 0.60, y);

    final first = await tester.startGesture(firstStart, pointer: 101);
    final second = await tester.startGesture(secondStart, pointer: 102);
    await tester.pump();

    await first.moveTo(firstStart - const Offset(24, 0));
    await second.moveTo(secondStart + const Offset(24, 0));
    await tester.pump();

    var zoomLabel = tester.widget<Text>(
      find.byKey(const ValueKey('timeline-zoom-value')),
    );
    final zoomedIn = int.parse(zoomLabel.data!.replaceAll('%', ''));
    expect(zoomedIn, greaterThan(100));

    await first.moveTo(firstStart + const Offset(12, 0));
    await second.moveTo(secondStart - const Offset(12, 0));
    await tester.pump();

    zoomLabel = tester.widget<Text>(
      find.byKey(const ValueKey('timeline-zoom-value')),
    );
    final zoomedOut = int.parse(zoomLabel.data!.replaceAll('%', ''));
    expect(zoomedOut, lessThan(100));

    await first.up();
    await second.up();
    await tester.pump();
  });

}
