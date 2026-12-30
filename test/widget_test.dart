import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
    expect(find.byTooltip('More editor actions'), findsOneWidget);
    expect(find.byKey(const ValueKey('preview-viewport')), findsOneWidget);
    expect(find.byKey(const ValueKey('timeline-center-playhead')), findsOneWidget);
    expect(find.byKey(const ValueKey('editor-category-edit')), findsOneWidget);
    expect(find.byTooltip('Split clip'), findsNothing);
    expect(find.byTooltip('Delete clip'), findsNothing);
    expect(find.byTooltip('Clip inspector'), findsNothing);
  });

  testWidgets(
    'timeline swipes request new Preview frames at middle and near clip end',
    (tester) async {
      const channel = MethodChannel('com.flutterframe/media_frames');
      final requestedTimes = <int>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'openAsset':
            return <String, Object?>{
              'durationUs': 10000000,
              'sourceWidth': 1920,
              'sourceHeight': 1080,
              'rotationDegrees': 0,
            };
          case 'decodeFrame':
            final arguments = call.arguments as Map<Object?, Object?>;
            final timeUs = arguments['timeUs'] as int;
            requestedTimes.add(timeUs);
            return <String, Object?>{
              // A deliberately tiny invalid JPEG is sufficient here: the
              // Preview Image errorBuilder handles painting while this test
              // verifies the real widget-to-provider request handoff.
              'bytes': Uint8List.fromList(<int>[0xff, 0xd8, 0xff, 0xd9]),
              'timestampUs': timeUs,
              'timestampIsExact': true,
              'width': 1,
              'height': 1,
              'rotationDegrees': 0,
            };
          case 'cancelFrame':
          case 'closeAsset':
            return true;
          default:
            throw MissingPluginException('Unexpected method: ${call.method}');
        }
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      const project = EditorProject(
        id: 'phase-4-3-scrub-test',
        name: 'Scrub integration',
        width: 1920,
        height: 1080,
        frameRateNumerator: 30,
        durationFrames: 300,
        assets: <AssetReference>[
          AssetReference(
            id: 'scrub-video',
            uri: '/tmp/flutter_frame_scrub_sample.mp4',
            kind: TrackKind.video,
            durationFrames: 300,
            durationMilliseconds: 10000,
            width: 1920,
            height: 1080,
          ),
        ],
        tracks: <TimelineTrack>[
          TimelineTrack(
            id: 'scrub-video-track',
            name: 'Video',
            kind: TrackKind.video,
            clips: <TimelineClip>[
              TimelineClip(
                id: 'scrub-video-clip',
                startFrame: 0,
                durationFrames: 300,
                assetId: 'scrub-video',
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: EditorScreen(
            repository: _MemoryProjectStore(),
            initialProject: project,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(requestedTimes, isNotEmpty);
      final initialTimeUs = requestedTimes.last;

      final ruler = find.byKey(const ValueKey('timeline-ruler-scroll'));
      final rulerScrollable = find.descendant(
        of: ruler,
        matching: find.byType(Scrollable),
      );
      final scrollState = tester.state<ScrollableState>(rulerScrollable);
      final initialOffset = scrollState.position.pixels;

      // The center playhead is fixed by design. Move the ruler/track contents
      // underneath it to seek forward through the source clip.
      await tester.drag(ruler, const Offset(-220, 0));
      await tester.pumpAndSettle();

      expect(scrollState.position.pixels, greaterThan(initialOffset));
      expect(requestedTimes.last, greaterThan(initialTimeUs));
      final middleTimeUs = requestedTimes.last;

      await tester.drag(ruler, const Offset(-300, 0));
      await tester.pumpAndSettle();

      expect(scrollState.position.pixels, greaterThan(initialOffset + 300));
      expect(requestedTimes.last, greaterThan(middleTimeUs));
      expect(requestedTimes.last, lessThan(10000000));
      final laterTimeUs = requestedTimes.last;
      final laterOffset = scrollState.position.pixels;

      // Dragging the ruler back to the right must scrub in the opposite
      // direction; the fixed center playhead remains the seek anchor.
      await tester.drag(ruler, const Offset(180, 0));
      await tester.pumpAndSettle();

      expect(scrollState.position.pixels, lessThan(laterOffset));
      expect(requestedTimes.last, lessThan(laterTimeUs));
      expect(requestedTimes.last, greaterThan(initialTimeUs));
    },
  );

  testWidgets('new, save, and open project flows use the project store',
      (tester) async {
    final repository = _MemoryProjectStore();
    await tester.pumpWidget(
      MaterialApp(home: EditorScreen(repository: repository)),
    );
    await tester.pump();

    await tester.tap(find.byTooltip('More editor actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save project'));
    await tester.pump();
    await tester.pump();
    expect(await repository.listProjectIds(), hasLength(1));

    await tester.tap(find.byTooltip('More editor actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New project'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Second cut');
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    expect(find.text('Second cut'), findsOneWidget);
    expect(await repository.listProjectIds(), hasLength(2));

    await tester.tap(find.byTooltip('More editor actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open project'));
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
    expect(find.text('Ready to get started?'), findsOneWidget);
    expect(find.text('Recent projects'), findsOneWidget);
    expect(find.text('Create New Project'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Your next edit starts here'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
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
    final projectNameField = tester.widget<TextField>(find.byType(TextField).last);
    expect(projectNameField.autofocus, isFalse);
    expect(projectNameField.focusNode?.hasFocus, isTrue);
    await tester.enterText(find.byType(TextField).last, 'Home draft');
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

    // Select the title clip explicitly; the editor now opens with the complete
    // timeline overview and its primary category toolbar.
    await tester.tap(find.text('Your title').last);
    await tester.pumpAndSettle();

    // The same title is visible in Preview and in the timeline clip label.
    expect(find.text('Your title'), findsNWidgets(2));
    await tester.tap(find.byTooltip('Split clip'));
    await tester.pump();
    expect(find.text('Your title'), findsNWidgets(3));

    await tester.tap(find.byTooltip('Undo'));
    await tester.pump();
    expect(find.text('Your title'), findsNWidgets(2));

    await tester.tap(find.byTooltip('Redo'));
    await tester.pump();
    expect(find.text('Your title'), findsNWidgets(3));

    await tester.tap(find.byTooltip('Delete clip'));
    await tester.pump();
    expect(find.text('Your title'), findsNWidgets(2));

    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();
    final projects = await repository.listProjectIds();
    expect(projects, hasLength(1));
    final saved = await repository.load(projects.single);
    expect(saved!.tracks.first.clips, hasLength(1));
  });
  testWidgets('preview workspace exposes unified object transform gestures',
      (tester) async {
    final repository = _MemoryProjectStore();
    await tester.pumpWidget(
      MaterialApp(
        home: EditorScreen(
          repository: repository,
          autoSaveNewProject: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final screenWidth = tester.view.physicalSize.width /
        tester.view.devicePixelRatio;
    expect(
      tester.getRect(find.byKey(const ValueKey('preview-workspace'))).width,
      closeTo(screenWidth, 0.1),
    );
    expect(
      tester.getRect(find.byKey(const ValueKey('timeline-gesture-surface'))).width,
      closeTo(screenWidth, 0.1),
    );

    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('preview-canvas')),
        matching: find.text('Your title'),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('preview-unified-transform-control')),
      findsOneWidget,
    );
    final previewWorkspace =
        tester.getRect(find.byKey(const ValueKey('preview-workspace')));
    final previewCanvas =
        tester.getRect(find.byKey(const ValueKey('preview-canvas')));
    final transformControl = tester.getRect(
      find.byKey(const ValueKey('preview-unified-transform-control')),
    );
    final selectedObject =
        tester.getRect(find.byKey(const ValueKey('preview-selected-object')));
    expect(previewCanvas.contains(transformControl.center), isTrue);
    expect(transformControl.width, closeTo(28, 0.1));
    expect(transformControl.right, greaterThan(selectedObject.right));
    expect(transformControl.bottom, greaterThan(selectedObject.bottom));
    // Move the control 4px beyond the object's corner, but keep its full
    // visible surface inside the 56px listener so every visible pixel is hit.
    expect(
      transformControl.center.dx,
      closeTo(selectedObject.right + 4, 0.1),
    );
    expect(
      transformControl.center.dy,
      closeTo(selectedObject.bottom + 4, 0.1),
    );
    final transformHandle =
        find.byKey(const ValueKey('preview-transform-handle-hitbox'));
    final transformHandleRect = tester.getRect(transformHandle);
    expect(transformHandleRect.contains(transformControl.topLeft), isTrue);
    expect(transformHandleRect.contains(transformControl.bottomRight), isTrue);
    expect(
      transformHandleRect.center.dx,
      closeTo(transformControl.center.dx, 0.1),
    );
    expect(
      transformHandleRect.center.dy,
      closeTo(transformControl.center.dy, 0.1),
    );
    await tester.tap(transformHandle);
    await tester.pump();
    expect(find.text('Transform mode active'), findsOneWidget);
    expect(
      find.byTooltip(
        'Drag outward or inward to resize • Move around the center to rotate',
      ),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip('Open preview tools'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('preview-smart-panel')), findsOneWidget);
    final smartPanel =
        tester.getRect(find.byKey(const ValueKey('preview-smart-panel')));
    expect(smartPanel.right, lessThanOrEqualTo(previewWorkspace.right));
    expect(smartPanel.bottom, lessThan(previewWorkspace.bottom));
    expect(smartPanel.top, greaterThanOrEqualTo(previewWorkspace.top));
    final smartToggle =
        tester.getRect(find.byKey(const ValueKey('preview-tools-toggle')));
    expect(previewWorkspace.contains(smartToggle.center), isTrue);
    final panAction = find.byKey(const ValueKey('preview-tool-pan'));
    await tester.ensureVisible(panAction);
    expect(panAction, findsOneWidget);
    expect(find.byTooltip('Pan canvas'), findsOneWidget);
    await tester.tap(panAction);
    await tester.pump();
    expect(find.byTooltip('Lock canvas'), findsOneWidget);
    await tester.ensureVisible(panAction);
    await tester.tap(panAction);
    await tester.pump();
    final zoomInAction = find.byTooltip('Zoom preview in');
    await tester.ensureVisible(zoomInAction);
    await tester.tap(zoomInAction);
    await tester.pump();
    expect(find.text('Zoom  125%'), findsOneWidget);

    final gridAction = find.byKey(const ValueKey('preview-tool-grid'));
    await tester.ensureVisible(gridAction);
    await tester.tap(gridAction);
    await tester.pump();
    expect(find.byKey(const ValueKey('preview-guide-overlay')), findsOneWidget);
    expect(find.text('Hide 3×3 grid'), findsOneWidget);

    final centerGuideAction =
        find.byKey(const ValueKey('preview-tool-center-guides'));
    await tester.ensureVisible(centerGuideAction);
    await tester.tap(centerGuideAction);
    await tester.pump();
    final safeAreaAction =
        find.byKey(const ValueKey('preview-tool-safe-area'));
    await tester.ensureVisible(safeAreaAction);
    await tester.tap(safeAreaAction);
    await tester.pump();
    expect(find.byKey(const ValueKey('preview-guide-overlay')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('preview-tools-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('preview-smart-panel')), findsNothing);

    final object = find.byKey(const ValueKey('preview-selected-object'));
    await tester.drag(object, const Offset(35, 12));
    await tester.pump();

    var objectRect = tester.getRect(object);
    var center = objectRect.center;
    final scaleFirst = await tester.startGesture(
      center - const Offset(14, 0),
      pointer: 201,
    );
    final scaleSecond = await tester.startGesture(
      center + const Offset(14, 0),
      pointer: 202,
    );
    await tester.pump();
    await scaleFirst.moveTo(center - const Offset(24, 0));
    await scaleSecond.moveTo(center + const Offset(24, 0));
    await tester.pump();
    await scaleFirst.up();
    await scaleSecond.up();
    await tester.pump();

    objectRect = tester.getRect(object);
    center = objectRect.center;
    final rotateFirst = await tester.startGesture(
      center - const Offset(20, 0),
      pointer: 203,
    );
    final rotateSecond = await tester.startGesture(
      center + const Offset(20, 0),
      pointer: 204,
    );
    await tester.pump();
    await rotateFirst.moveTo(center - const Offset(0, 20));
    await rotateSecond.moveTo(center + const Offset(0, 20));
    await tester.pump();
    await rotateFirst.up();
    await rotateSecond.up();
    await tester.pump();

    await tester.pump(const Duration(milliseconds: 800));
    final ids = await repository.listProjectIds();
    expect(ids, hasLength(1));
    final saved = await repository.load(ids.single);
    expect(saved, isNotNull);
    final transform = saved!.tracks.first.clips.first.transform;
    expect(transform.x, isNot(0));
    expect(transform.scaleX, greaterThan(1));
    expect(transform.scaleY, greaterThan(1));
    expect(transform.rotationDegrees, isNot(0));
  });

  testWidgets(
      'Transform handle combines radial scale and angular rotation',
      (tester) async {
    final repository = _MemoryProjectStore();
    await tester.pumpWidget(
      MaterialApp(
        home: EditorScreen(
          repository: repository,
          autoSaveNewProject: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('preview-canvas')),
        matching: find.text('Your title'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 800));

    final projectId = (await repository.listProjectIds()).single;
    final handle = find.byKey(
      const ValueKey('preview-transform-handle-hitbox'),
    );
    final object = find.byKey(const ValueKey('preview-selected-object'));
    final visual = find.byKey(
      const ValueKey('preview-unified-transform-control'),
    );

    expect(tester.getSize(visual), const Size(28, 28));
    final icon = tester.widget<Icon>(
      find.descendant(
        of: visual,
        matching: find.byIcon(Icons.open_in_full_rounded),
      ),
    );
    expect(icon.size, 16);

    var saved = await repository.load(projectId);
    expect(saved, isNotNull);
    var transform = saved!.tracks.first.clips.first.transform;
    final initialX = transform.x;
    final initialY = transform.y;

    Offset objectCenter() => tester.getRect(object).center;
    Offset handleCenter() => tester.getRect(handle).center;

    // A radial outward drag changes only the uniform scale.
    var center = objectCenter();
    var handlePoint = handleCenter();
    var radial = handlePoint - center;
    var radius = radial.distance;
    expect(radius, greaterThan(12));
    await tester.dragFrom(handlePoint, radial / radius * 22);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));

    saved = await repository.load(projectId);
    expect(saved, isNotNull);
    transform = saved!.tracks.first.clips.first.transform;
    expect(transform.scaleX, greaterThan(1));
    expect(transform.scaleY, greaterThan(1));
    expect(transform.rotationDegrees, closeTo(0, 0.1));

    // Pull the same corner inward: scale decreases without changing angle.
    final enlargedScale = transform.scaleX;
    center = objectCenter();
    handlePoint = handleCenter();
    radial = handlePoint - center;
    radius = radial.distance;
    await tester.dragFrom(handlePoint, radial / radius * -14);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));

    saved = await repository.load(projectId);
    expect(saved, isNotNull);
    transform = saved!.tracks.first.clips.first.transform;
    expect(transform.scaleX, lessThan(enlargedScale));
    expect(transform.scaleY, lessThan(enlargedScale));
    expect(transform.rotationDegrees, closeTo(0, 0.1));

    // Follow an arc at a constant radius: rotation changes while scale stays
    // effectively constant. This checks the angle calculation, not dx alone.
    final scaleBeforeOrbit = transform.scaleX;
    center = objectCenter();
    handlePoint = handleCenter();
    radial = handlePoint - center;
    radius = radial.distance;
    final startAngle = math.atan2(radial.dy, radial.dx);
    final orbitAngle = startAngle + 0.30;
    final orbitTarget = center +
        Offset(math.cos(orbitAngle), math.sin(orbitAngle)) * radius;
    await tester.dragFrom(handlePoint, orbitTarget - handlePoint);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));

    saved = await repository.load(projectId);
    expect(saved, isNotNull);
    transform = saved!.tracks.first.clips.first.transform;
    expect(transform.rotationDegrees, closeTo(0.30 * 180 / math.pi, 0.5));
    expect(transform.scaleX, closeTo(scaleBeforeOrbit, 0.001));
    expect(transform.scaleY, closeTo(scaleBeforeOrbit, 0.001));

    // A combined radial + angular movement must update both properties in
    // the same gesture rather than selecting one mode at drag start.
    final scaleBeforeCombined = transform.scaleX;
    final rotationBeforeCombined = transform.rotationDegrees;
    center = objectCenter();
    handlePoint = handleCenter();
    radial = handlePoint - center;
    radius = radial.distance;
    final combinedAngle = math.atan2(radial.dy, radial.dx) - 0.22;
    final combinedTarget = center +
        Offset(math.cos(combinedAngle), math.sin(combinedAngle)) *
            (radius * 1.16);
    await tester.dragFrom(handlePoint, combinedTarget - handlePoint);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));

    saved = await repository.load(projectId);
    expect(saved, isNotNull);
    transform = saved!.tracks.first.clips.first.transform;
    expect(transform.scaleX, greaterThan(scaleBeforeCombined));
    expect(transform.scaleY, greaterThan(scaleBeforeCombined));
    expect(transform.rotationDegrees, lessThan(rotationBeforeCombined));
    expect(transform.x, closeTo(initialX, 0.001));
    expect(transform.y, closeTo(initialY, 0.001));
  });

  testWidgets('tapping empty track space deselects without seeking or jumping',
      (tester) async {
    final repository = _MemoryProjectStore();
    await tester.pumpWidget(
      MaterialApp(
        home: EditorScreen(
          repository: repository,
          autoSaveNewProject: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 800));

    final saved = await repository.load(
      (await repository.listProjectIds()).single,
    );
    expect(saved, isNotNull);
    final textTrack = saved!.tracks.first;
    final textClip = textTrack.clips.first;
    final trackScrollKey =
        ValueKey('timeline-track-scroll-${textTrack.id}');
    final emptyLaneKey = ValueKey('timeline-empty-lane-${textTrack.id}');
    final viewport = tester.getRect(find.byKey(trackScrollKey));
    final clipRect = tester.getRect(
      find.byKey(ValueKey('timeline-clip-${textClip.id}')),
    );
    final rulerScroll = find.descendant(
      of: find.byKey(const ValueKey('timeline-ruler-scroll')),
      matching: find.byType(Scrollable),
    );
    final scrollState = tester.state<ScrollableState>(rulerScroll);
    final beforeOffset = scrollState.position.pixels;
    final emptyTap = Offset(viewport.right - 12, viewport.center.dy);
    expect(emptyTap.dx, greaterThan(clipRect.right));

    await tester.tapAt(emptyTap);
    await tester.pumpAndSettle();

    expect(scrollState.position.pixels, closeTo(beforeOffset, 0.1));
    expect(find.byKey(const ValueKey('editor-tool-add text')), findsOneWidget);
    expect(find.byKey(emptyLaneKey), findsOneWidget);
  });

  testWidgets('transport Play stays locked before device playback acceptance',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: EditorScreen(repository: _MemoryProjectStore())),
    );
    await tester.pumpAndSettle();

    final play = tester.widget<IconButton>(
      find.byKey(const ValueKey('transport-play')),
    );
    expect(play.onPressed, isNull);
    expect(play.tooltip, 'Playback pending decoder validation');
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
  });

  testWidgets('keyframe sits above centered ruler and transport stays centered',
      (tester) async {
    final repository = _MemoryProjectStore();
    await tester.pumpWidget(
      MaterialApp(home: EditorScreen(repository: repository)),
    );
    await tester.pumpAndSettle();

    final transport =
        tester.getRect(find.byKey(const ValueKey('transport-controls')));
    final ruler =
        tester.getRect(find.byKey(const ValueKey('timeline-ruler-row')));
    final keyframe =
        tester.getRect(find.byKey(const ValueKey('playhead-keyframe-control')));
    final playhead =
        tester.getRect(find.byKey(const ValueKey('timeline-center-playhead')));
    final goToStart =
        tester.getRect(find.byKey(const ValueKey('transport-go-to-start')));
    final play =
        tester.getRect(find.byKey(const ValueKey('transport-play')));
    final goToEnd =
        tester.getRect(find.byKey(const ValueKey('transport-go-to-end')));

    expect(keyframe.bottom, lessThanOrEqualTo(ruler.top + 0.1));
    expect(keyframe.center.dx, closeTo(playhead.center.dx, 0.1));
    final playheadLine = tester.widget<Container>(
      find.byKey(const ValueKey('timeline-center-playhead')),
    );
    expect(tester.getSize(
      find.byKey(const ValueKey('timeline-center-playhead')),
    ).width, closeTo(0.5, 0.1));
    expect(playheadLine.color, Colors.white);
    expect(transport.contains(keyframe.center), isFalse);

    expect(goToStart.center.dx, lessThan(play.center.dx));
    expect(play.center.dx, lessThan(goToEnd.center.dx));
    expect(play.center.dx, closeTo(transport.center.dx, 8));
  });

  testWidgets(
    'category-lane clips follow horizontal drag without clip snapping',
    (tester) async {
      final repository = _MemoryProjectStore();
      const project = EditorProject(
        id: 'free-category-clip-drag',
        name: 'Free category clip drag',
        width: 1920,
        height: 1080,
        frameRateNumerator: 30,
        durationFrames: 300,
        tracks: [
          TimelineTrack(
            id: 'main-video',
            name: 'Main video',
            kind: TrackKind.video,
            isPrimaryVideo: true,
            clips: [
              TimelineClip(
                id: 'main-video-clip',
                startFrame: 0,
                durationFrames: 300,
              ),
            ],
          ),
          TimelineTrack(
            id: 'caption-lane',
            name: 'Caption',
            kind: TrackKind.text,
            clips: [
              TimelineClip(
                id: 'free-drag-caption',
                startFrame: 60,
                durationFrames: 30,
                text: 'Move freely',
              ),
            ],
          ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: EditorScreen(
            repository: repository,
            initialProject: project,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final clip = find.byKey(
        const ValueKey('timeline-clip-free-drag-caption'),
      );
      final clipRect = tester.getRect(clip);
      final pixelsPerFrame = clipRect.width / 30;
      // Start near the right side, not at the centre or the Main Video row.
      final startPoint = Offset(
        clipRect.left + clipRect.width * 0.72,
        clipRect.center.dy,
      );
      const dragPixels = 44.0;
      final gesture = await tester.startGesture(startPoint);
      await tester.pump(const Duration(milliseconds: 550));
      await gesture.moveBy(const Offset(dragPixels, 0));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 800));

      final saved = await repository.load(project.id);
      expect(saved, isNotNull);
      final moved = saved!.tracks
          .expand((track) => track.clips)
          .singleWhere((clip) => clip.id == 'free-drag-caption');
      final expectedStart =
          60 + (dragPixels / pixelsPerFrame).truncate();
      expect(moved.startFrame, closeTo(expectedStart, 1));
    },
  );

  testWidgets(
    'timeline scrubbing follows the requested position without clip-edge snapping',
    (tester) async {
      const project = EditorProject(
        id: 'playhead-free-scrub',
        name: 'Playhead free scrub',
        width: 1920,
        height: 1080,
        frameRateNumerator: 30,
        durationFrames: 300,
        tracks: [
          TimelineTrack(
            id: 'caption-edge-lane',
            name: 'Caption',
            kind: TrackKind.text,
            clips: [
              TimelineClip(
                id: 'caption-edge-clip',
                startFrame: 120,
                durationFrames: 30,
                text: 'Edge target',
              ),
            ],
          ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: EditorScreen(
            repository: _MemoryProjectStore(),
            initialProject: project,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final clip = find.byKey(
        const ValueKey('timeline-clip-caption-edge-clip'),
      );
      final playhead = find.byKey(
        const ValueKey('timeline-center-playhead'),
      );
      final ruler = find.descendant(
        of: find.byKey(const ValueKey('timeline-ruler-scroll')),
        matching: find.byType(Scrollable),
      ).first;
      final initialGap =
          tester.getRect(clip).left - tester.getRect(playhead).center.dx;
      expect(initialGap, greaterThan(12));

      // Stop three logical pixels before the clip edge. A magnetic playhead
      // would jump the remaining gap to zero; free scrubbing must preserve it.
      const requestedGap = 3.0;
      final totalDrag = initialGap - requestedGap;
      final gesture = await tester.startGesture(tester.getRect(ruler).center);
      for (var i = 0; i < 4; i++) {
        await gesture.moveBy(Offset(-totalDrag / 4, 0));
        await tester.pump(const Duration(milliseconds: 250));
      }
      await gesture.up();
      await tester.pumpAndSettle();

      final finalGap =
          tester.getRect(clip).left - tester.getRect(playhead).center.dx;
      expect(finalGap, closeTo(requestedGap, 1.0));
    },
  );

  testWidgets('bottom toolbar stays fixed and adapts to the selected track',
      (tester) async {
    final repository = _MemoryProjectStore();
    await tester.pumpWidget(
      MaterialApp(home: EditorScreen(repository: repository)),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('editor-category-edit')), findsOneWidget);
    final toolbar = find.byKey(const ValueKey('contextual-toolbar'));
    expect(toolbar, findsOneWidget);
    expect(
      find.byKey(const ValueKey('contextual-toolbar-drag-handle')),
      findsNothing,
    );
    final toolbarBefore = tester.getRect(toolbar);

    await tester.tap(find.byTooltip('Add track'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add audio track'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('editor-tool-mute / unmute')), findsOneWidget);
    expect(find.byKey(const ValueKey('contextual-toolbar-back')), findsOneWidget);
    expect(toolbar, findsOneWidget);
    final toolbarAfter = tester.getRect(toolbar);
    expect(toolbarAfter.top, closeTo(toolbarBefore.top, 0.1));
    expect(toolbarAfter.bottom, closeTo(toolbarBefore.bottom, 0.1));
    expect(toolbarAfter.left, closeTo(toolbarBefore.left, 0.1));
  });

  testWidgets('timeline divider resizes the timeline continuously',
      (tester) async {
    final repository = _MemoryProjectStore();
    await tester.pumpWidget(
      MaterialApp(home: EditorScreen(repository: repository)),
    );
    await tester.pump();

    final timeline = find.byKey(const ValueKey('timeline-gesture-surface'));
    final divider =
        find.byKey(const ValueKey('timeline-height-resize-handle'));
    final before = tester.getSize(timeline).height;
    await tester.drag(divider, const Offset(0, -64));
    await tester.pumpAndSettle();
    final after = tester.getSize(timeline).height;
    expect(after, greaterThan(before + 40));
    expect(
      find.byKey(const ValueKey('playhead-keyframe-control')),
      findsOneWidget,
    );
  });
  testWidgets(
    'category focus pins primary video and shows only its track collection',
    (tester) async {
      const project = EditorProject(
        id: 'category-focused-timeline',
        name: 'Category focused timeline',
        width: 1920,
        height: 1080,
        frameRateNumerator: 30,
        durationFrames: 300,
        tracks: [
          TimelineTrack(
            id: 'filter-track',
            name: 'Filter 1',
            kind: TrackKind.adjustment,
            clips: [
              TimelineClip(id: 'filter-clip', startFrame: 0, durationFrames: 180),
            ],
          ),
          TimelineTrack(
            id: 'text-track',
            name: 'Text 1',
            kind: TrackKind.text,
            clips: [
              TimelineClip(
                id: 'text-clip',
                startFrame: 0,
                durationFrames: 180,
                text: 'Caption test',
              ),
            ],
          ),
          TimelineTrack(
            id: 'audio-track',
            name: 'Audio 1',
            kind: TrackKind.audio,
            clips: [
              TimelineClip(id: 'audio-clip', startFrame: 0, durationFrames: 180),
            ],
          ),
          TimelineTrack(
            id: 'effects-track',
            name: 'Effect 1',
            kind: TrackKind.shape,
            clips: [
              TimelineClip(id: 'effects-clip', startFrame: 0, durationFrames: 180),
            ],
          ),
          TimelineTrack(
            id: 'overlay-track',
            name: 'Overlay 1',
            kind: TrackKind.image,
            clips: [
              TimelineClip(id: 'overlay-clip', startFrame: 0, durationFrames: 180),
            ],
          ),
          TimelineTrack(
            id: 'empty-video-placeholder-track',
            name: 'Empty footage slot',
            kind: TrackKind.video,
            clips: [
              TimelineClip(
                id: 'empty-video-placeholder-clip',
                startFrame: 0,
                durationFrames: 300,
              ),
            ],
          ),
          TimelineTrack(
            id: 'video-track',
            name: 'Main video',
            kind: TrackKind.video,
            isPrimaryVideo: true,
            clips: [
              TimelineClip(
                id: 'video-clip',
                startFrame: 0,
                durationFrames: 300,
                assetId: 'main-video-asset',
              ),
            ],
          ),
        ],
        assets: [
          AssetReference(
            id: 'main-video-asset',
            uri: '/not-present-in-widget-test/main-video.mp4',
            kind: TrackKind.video,
            displayName: 'Main video',
            durationFrames: 300,
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: EditorScreen(
            repository: _MemoryProjectStore(),
            initialProject: project,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Audio focus pins Main Video at the top, then separates it clearly
      // from the compact audio category lane.
      await tester.tap(
        find.byKey(const ValueKey('editor-category-audio')),
      );
      await tester.pumpAndSettle();

      final mainVideoLane =
          find.byKey(const ValueKey('timeline-track-scroll-video-track'));
      // The category lane column mounts all lines, including the main-video
      // base below the viewport, so its geometry can be checked without
      // injecting a drag gesture that could target a nested horizontal lane.
      expect(mainVideoLane, findsOneWidget);
      expect(
        find.byKey(const ValueKey('timeline-primary-video-separator')),
        findsOneWidget,
      );
      expect(
        find.byKey(
          const ValueKey('timeline-track-scroll-empty-video-placeholder-track'),
        ),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('timeline-track-scroll-audio-track')),
        findsOneWidget,
      );
      final audioRow = tester.getRect(
        find.byKey(const ValueKey('timeline-track-scroll-audio-track')),
      );
      final mainVideoRow = tester.getRect(
        find.byKey(const ValueKey('timeline-track-scroll-video-track')),
      );
      expect(mainVideoRow.top, lessThan(audioRow.top));
      expect(mainVideoRow.height, closeTo(47, 0.1));
      expect(audioRow.height, closeTo(33, 0.1));
      final separator = tester.getRect(
        find.byKey(const ValueKey('timeline-primary-video-separator')),
      );
      expect(separator.top, greaterThanOrEqualTo(mainVideoRow.bottom));
      expect(separator.bottom, lessThanOrEqualTo(audioRow.top));
      expect(
        find.byKey(const ValueKey('timeline-track-scroll-overlay-track')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('timeline-track-scroll-text-track')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('timeline-track-scroll-effects-track')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('timeline-track-scroll-filter-track')),
        findsNothing,
      );
      expect(find.text('AUDIO TIMELINE'), findsOneWidget);
      expect(find.byKey(const ValueKey('editor-tool-add audio')), findsOneWidget);

      // Selecting one audio clip changes only the toolbar to audio clip tools.
      await tester.tap(
        find.byKey(const ValueKey('timeline-clip-audio-clip')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('editor-tool-mute / unmute')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('contextual-toolbar-back')),
        findsOneWidget,
      );

      // Back restores the grouped overview; it does not create or reorder tracks.
      await tester.tap(
        find.byKey(const ValueKey('contextual-toolbar-back')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('timeline-track-scroll-video-track')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('editor-category-audio')),
        findsOneWidget,
      );
    },
  );

  testWidgets('media library opens without importing media', (tester) async {
    final repository = _MemoryProjectStore();
    await tester.pumpWidget(
      MaterialApp(home: EditorScreen(repository: repository)),
    );
    await tester.pump();

    await tester.tap(find.byTooltip('More editor actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Media library'));
    await tester.pumpAndSettle();

    expect(find.text('MEDIA LIBRARY'), findsOneWidget);
  }, timeout: const Timeout(Duration(seconds: 45)));

  testWidgets('media library imports and displays a selected asset',
      (tester) async {
    final repository = _MemoryProjectStore();
    final importer = _FakeMediaImportService([
      AssetReference(
        id: 'sample-video',
        uri: '/test-fixtures/sample.mp4',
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

    await tester.pumpWidget(
      MaterialApp(
        home: EditorScreen(
          repository: repository,
          mediaImporter: importer,
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byTooltip('More editor actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Media library'));
    await tester.pumpAndSettle();
    expect(find.text('MEDIA LIBRARY'), findsOneWidget);

    await tester.tap(find.text('Video'));
    await tester.pumpAndSettle();

    expect(find.text('sample.mp4'), findsOneWidget);
    expect(find.textContaining('PROJECT ASSETS • 1'), findsOneWidget);
  }, timeout: const Timeout(Duration(seconds: 45)));

  testWidgets('media library places an imported asset on the timeline',
      (tester) async {
    final mediaFile = await tester.runAsync(() async {
      final directory = await Directory.systemTemp.createTemp(
        'flutter_frame_media_test_',
      );
      final file = File('${directory.path}/sample.mp4');
      await file.writeAsBytes([0, 0, 0, 0]);
      return file;
    });
    expect(mediaFile, isNotNull);

    final repository = _MemoryProjectStore();
    final importer = _FakeMediaImportService([
      AssetReference(
        id: 'sample-video',
        uri: mediaFile!.path,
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

    await tester.pumpWidget(
      MaterialApp(
        home: EditorScreen(
          repository: repository,
          mediaImporter: importer,
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byTooltip('More editor actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Media library'));
    await tester.pumpAndSettle();
    expect(find.text('MEDIA LIBRARY'), findsOneWidget);

    await tester.tap(find.text('Video'));
    await tester.pumpAndSettle();
    expect(find.text('sample.mp4'), findsOneWidget);

    await tester.tap(find.byTooltip('Add to timeline'));
    await tester.pumpAndSettle();

    final trackListScrollable = find.descendant(
      of: find.byKey(const ValueKey('timeline-category-track-list')),
      matching: find.byType(Scrollable),
    ).first;
    await tester.scrollUntilVisible(
      find.text('SAMPLE.MP4'),
      120,
      scrollable: trackListScrollable,
    );
    await tester.pumpAndSettle();
    expect(find.text('SAMPLE.MP4'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 700));
    final saved =
        await repository.load((await repository.listProjectIds()).single);
    expect(saved!.assets.single.id, 'sample-video');
    expect(
      saved.tracks.any(
        (track) => track.clips.any(
          (clip) => clip.assetId == 'sample-video',
        ),
      ),
      isTrue,
    );

    await tester.runAsync(() async {
      await mediaFile.parent.delete(recursive: true);
    });
  }, timeout: const Timeout(Duration(seconds: 45)));

  testWidgets('horizontal swipe over a clip scrolls timeline without moving clip',
      (tester) async {
    final repository = _MemoryProjectStore();
    await tester.pumpWidget(
      MaterialApp(
        home: EditorScreen(
          repository: repository,
          autoSaveNewProject: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 800));

    final projectIds = await repository.listProjectIds();
    expect(projectIds, hasLength(1));
    final beforeProject = await repository.load(projectIds.single);
    expect(beforeProject, isNotNull);
    final firstClip = beforeProject!.tracks
        .expand((track) => track.clips)
        .first;
    final clipFinder =
        find.byKey(ValueKey('timeline-clip-${firstClip.id}'));
    await tester.ensureVisible(clipFinder);
    await tester.pumpAndSettle();

    final rulerScrollable = find.descendant(
      of: find.byKey(const ValueKey('timeline-ruler-scroll')),
      matching: find.byType(Scrollable),
    );
    final beforeOffset =
        tester.state<ScrollableState>(rulerScrollable).position.pixels;
    await tester.drag(clipFinder, const Offset(-72, 0));
    await tester.pumpAndSettle();
    final afterOffset =
        tester.state<ScrollableState>(rulerScrollable).position.pixels;
    expect(afterOffset, greaterThan(beforeOffset + 20));

    await tester.pump(const Duration(milliseconds: 800));
    final afterProject = await repository.load(projectIds.single);
    expect(afterProject, isNotNull);
    final afterClip = afterProject!.tracks
        .expand((track) => track.clips)
        .firstWhere((clip) => clip.id == firstClip.id);
    expect(afterClip.startFrame, firstClip.startFrame);
  });

  testWidgets('timeline ruler shows individual frame ticks at maximum zoom',
      (tester) async {
    final repository = _MemoryProjectStore();
    await tester.pumpWidget(
      MaterialApp(home: EditorScreen(repository: repository)),
    );
    await tester.pumpAndSettle();

    final zoomIn = find.byKey(const ValueKey('timeline-zoom-control'));
    for (var i = 0; i < 40; i++) {
      await tester.tap(zoomIn);
      await tester.pump();
    }

    final zoomLabel = tester.widget<Text>(
      find.byKey(const ValueKey('timeline-zoom-value')),
    );
    expect(int.parse(zoomLabel.data!.replaceAll('%', '')), greaterThan(400));
    expect(find.byKey(const ValueKey('timeline-frame-tick-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('timeline-frame-tick-2')), findsOneWidget);
    final hairlineTickFinder =
        find.byKey(const ValueKey('timeline-frame-tick-2'));
    final hairlineTick =
        tester.widget<Container>(hairlineTickFinder);
    expect(tester.getSize(hairlineTickFinder).width, 0.5);
    expect(hairlineTick.color, Colors.white);
  });


  testWidgets('long press moves a clip into another compatible category lane',
      (tester) async {
    final repository = _MemoryProjectStore();
    const project = EditorProject(
      id: 'vertical-lane-drag',
      name: 'Vertical lane drag',
      width: 1920,
      height: 1080,
      frameRateNumerator: 30,
      durationFrames: 300,
      tracks: [
        TimelineTrack(
          id: 'text-lane-a',
          name: 'Text 1',
          kind: TrackKind.text,
          clips: [
            TimelineClip(
              id: 'moving-text',
              startFrame: 0,
              durationFrames: 30,
              text: 'Move me',
            ),
          ],
        ),
        TimelineTrack(
          id: 'text-lane-b',
          name: 'Text 2',
          kind: TrackKind.text,
          clips: [
            TimelineClip(
              id: 'existing-text',
              startFrame: 60,
              durationFrames: 30,
              text: 'Stay here',
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: EditorScreen(
          repository: repository,
          initialProject: project,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final clip = find.byKey(const ValueKey('timeline-clip-moving-text'));
    final start = tester.getRect(clip).center;
    final gesture = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 550));
    await gesture.moveBy(const Offset(0, 35));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 800));

    final saved = await repository.load(project.id);
    expect(saved, isNotNull);
    final movedTrack = saved!.tracks.firstWhere(
      (track) => track.clips.any((item) => item.id == 'moving-text'),
    );
    expect(movedTrack.id, 'text-lane-b');
    expect(movedTrack.clips, hasLength(2));
    final moved = movedTrack.clips.firstWhere(
      (item) => item.id == 'moving-text',
    );
    final neighbour = movedTrack.clips.firstWhere(
      (item) => item.id == 'existing-text',
    );
    expect(
      moved.startFrame < neighbour.endFrame &&
          moved.endFrame > neighbour.startFrame,
      isFalse,
    );
  });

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


  testWidgets(
    'inactive video selection and empty projects keep the Preview canvas blank',
    (tester) async {
      const project = EditorProject(
        id: 'preview-inactive-selection',
        name: 'Preview inactive selection',
        width: 1920,
        height: 1080,
        frameRateNumerator: 30,
        durationFrames: 300,
        tracks: [
          TimelineTrack(
            id: 'future-video-track',
            name: 'Future Footage',
            kind: TrackKind.video,
            clips: [
              TimelineClip(
                id: 'future-video-clip',
                startFrame: 150,
                durationFrames: 120,
              ),
            ],
          ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: EditorScreen(
            repository: _MemoryProjectStore(),
            initialProject: project,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final canvas = find.byKey(const ValueKey('preview-canvas'));
      expect(
        find.descendant(
          of: canvas,
          matching: find.text('YOUR NEXT FRAME STARTS HERE'),
        ),
        findsNothing,
      );

      await tester.tap(
        find.byKey(const ValueKey('timeline-track-header-future-video-track')),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: canvas,
          matching: find.text('Future Footage'),
        ),
        findsNothing,
      );

      final laneViewport = tester.getRect(
        find.byKey(const ValueKey('timeline-track-scroll-future-video-track')),
      );
      await tester.tapAt(
        Offset(laneViewport.left + 40, laneViewport.center.dy),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: canvas,
          matching: find.text('YOUR NEXT FRAME STARTS HERE'),
        ),
        findsNothing,
      );
    },
  );

  testWidgets('selected track can be deleted and restored with Undo',
      (tester) async {
    final repository = _MemoryProjectStore();
    await tester.pumpWidget(
      MaterialApp(
        home: EditorScreen(
          repository: repository,
          autoSaveNewProject: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 800));

    final projectId = (await repository.listProjectIds()).single;
    final original = await repository.load(projectId);
    expect(original, isNotNull);
    final track = original!.tracks.first;

    await tester.tap(
      find.byKey(ValueKey('timeline-track-header-${track.id}')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('editor-tool-delete track')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('editor-tool-delete track')));
    await tester.pumpAndSettle();
    expect(find.text('Delete track?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('confirm-delete-track')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 800));

    final deleted = await repository.load(projectId);
    expect(deleted, isNotNull);
    expect(deleted!.tracks.any((item) => item.id == track.id), isFalse);

    await tester.tap(find.byTooltip('Undo'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 800));
    final restored = await repository.load(projectId);
    expect(restored, isNotNull);
    expect(restored!.tracks.any((item) => item.id == track.id), isTrue);
  });



  testWidgets(
    'active text and shape layers remain in Preview after selection is cleared',
    (tester) async {
      const project = EditorProject(
        id: 'preview-generated-layers',
        name: 'Generated layer composition',
        width: 1920,
        height: 1080,
        frameRateNumerator: 30,
        durationFrames: 300,
        tracks: [
          TimelineTrack(
            id: 'caption-track',
            name: 'Caption',
            kind: TrackKind.text,
            clips: [
              TimelineClip(
                id: 'caption-clip',
                startFrame: 0,
                durationFrames: 240,
                text: 'Ini adalah aku',
              ),
            ],
          ),
          TimelineTrack(
            id: 'shape-track',
            name: 'Accent',
            kind: TrackKind.shape,
            clips: [
              TimelineClip(
                id: 'shape-clip',
                startFrame: 0,
                durationFrames: 240,
              ),
            ],
          ),
          TimelineTrack(
            id: 'audio-track',
            name: 'Audio',
            kind: TrackKind.audio,
            clips: [
              TimelineClip(
                id: 'audio-clip',
                startFrame: 0,
                durationFrames: 240,
              ),
            ],
          ),
          TimelineTrack(
            id: 'adjustment-track',
            name: 'Adjustment',
            kind: TrackKind.adjustment,
            clips: [
              TimelineClip(
                id: 'adjustment-clip',
                startFrame: 0,
                durationFrames: 240,
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: EditorScreen(
            repository: _MemoryProjectStore(),
            initialProject: project,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final canvas = find.byKey(const ValueKey('preview-canvas'));
      expect(
        find.descendant(of: canvas, matching: find.text('Ini adalah aku')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: canvas,
          matching: find.byKey(
            const ValueKey('preview-shape-content-shape-clip'),
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: canvas, matching: find.text('Audio')),
        findsNothing,
      );
      expect(
        find.descendant(of: canvas, matching: find.text('Adjustment')),
        findsNothing,
      );

      final lane = tester.getRect(
        find.byKey(const ValueKey('timeline-track-scroll-caption-track')),
      );
      await tester.tapAt(Offset(lane.left + 40, lane.center.dy));
      await tester.pumpAndSettle();

      // Selection outlines and handles disappear, but evaluated visual layers
      // remain visible until their timeline ranges end.
      expect(
        find.descendant(of: canvas, matching: find.text('Ini adalah aku')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: canvas,
          matching: find.byKey(
            const ValueKey('preview-unified-transform-control'),
          ),
        ),
        findsNothing,
      );
    },
  );


  testWidgets('Preview magnet snaps an object to the canvas centre',
      (tester) async {
    const project = EditorProject(
      id: 'preview-centre-magnet',
      name: 'Preview centre magnet',
      width: 1920,
      height: 1080,
      frameRateNumerator: 30,
      durationFrames: 300,
      tracks: [
        TimelineTrack(
          id: 'center-text-track',
          name: 'Text',
          kind: TrackKind.text,
          clips: [
            TimelineClip(
              id: 'center-text-clip',
              startFrame: 0,
              durationFrames: 240,
              text: 'Center me',
              transform: TransformData(x: 18, y: 0),
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: EditorScreen(
          repository: _MemoryProjectStore(),
          initialProject: project,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final object = find.byKey(
      const ValueKey('preview-object-interaction-center-text-clip'),
    );
    final gesture = await tester.startGesture(tester.getRect(object).center);
    await gesture.moveBy(const Offset(-13, 0));
    await tester.pump();

    expect(
      find.byKey(const ValueKey('preview-center-snap-indicator')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('preview-guide-overlay')),
      findsOneWidget,
    );

    await gesture.moveBy(const Offset(-20, 0));
    await tester.pump();
    expect(
      find.byKey(const ValueKey('preview-center-snap-indicator')),
      findsNothing,
    );
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets(
    'an inactive text clip is not rendered at an earlier playhead position',
    (tester) async {
      const project = EditorProject(
        id: 'preview-text-outside-range',
        name: 'Text outside range',
        width: 1920,
        height: 1080,
        frameRateNumerator: 30,
        durationFrames: 300,
        tracks: [
          TimelineTrack(
            id: 'future-caption-track',
            name: 'Future Caption',
            kind: TrackKind.text,
            clips: [
              TimelineClip(
                id: 'future-caption',
                startFrame: 150,
                durationFrames: 100,
                text: 'Too early',
              ),
            ],
          ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: EditorScreen(
            repository: _MemoryProjectStore(),
            initialProject: project,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byKey(const ValueKey('preview-canvas')),
          matching: find.text('Too early'),
        ),
        findsNothing,
      );
    },
  );



  testWidgets('an empty project keeps the Preview canvas blank',
      (tester) async {
    const project = EditorProject(
      id: 'empty-preview',
      name: 'Empty Preview',
      width: 1920,
      height: 1080,
      frameRateNumerator: 30,
      durationFrames: 300,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: EditorScreen(
          repository: _MemoryProjectStore(),
          initialProject: project,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('preview-canvas')),
        matching: find.text('YOUR NEXT FRAME STARTS HERE'),
      ),
      findsNothing,
    );
  });


  testWidgets('home search filters saved projects by name and canvas size',
      (tester) async {
    final repository = _MemoryProjectStore();
    await repository.save(const EditorProject(
      id: 'home-search-project',
      name: 'Portrait edit',
      width: 1080,
      height: 1920,
      frameRateNumerator: 30,
      durationFrames: 300,
    ));
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(repository: repository)),
    );
    await tester.pumpAndSettle();

    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('Portrait edit'), 260, scrollable: scrollable);
    expect(find.text('Portrait edit'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('home-project-search-field')));
    await tester.enterText(find.byKey(const ValueKey('home-project-search-field')), '1080x1920');
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Portrait edit'), 220, scrollable: scrollable);
    expect(find.text('Portrait edit'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('home-project-search-field')));
    await tester.enterText(find.byKey(const ValueKey('home-project-search-field')), 'no matching draft');
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('No matching projects'), 220, scrollable: scrollable);
    expect(find.text('No matching projects'), findsOneWidget);
  });

}
