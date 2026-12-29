import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frame/data/project_repository.dart';
import 'package:flutter_frame/domain/project_model.dart';

void main() {
  late Directory tempDirectory;
  late ProjectRepository repository;

  final project = EditorProject(
    id: 'project-1', name: 'Repository test', width: 1920, height: 1080,
    frameRateNumerator: 30000, frameRateDenominator: 1001,
    durationFrames: 600,
    assets: const [AssetReference(id: 'asset-1',
      uri: 'content://media/video/1', kind: TrackKind.video)],
    tracks: const [TimelineTrack(id: 'track-1', name: 'Video',
      kind: TrackKind.video, clips: [TimelineClip(id: 'clip-1',
        startFrame: 10, durationFrames: 90, assetId: 'asset-1')])],
  );

  setUp(() async {
    tempDirectory = await Directory.systemTemp.createTemp('flutter_frame_');
    repository = ProjectRepository(directory: tempDirectory);
  });

  tearDown(() async {
    if (await tempDirectory.exists()) {
      await tempDirectory.delete(recursive: true);
    }
  });

  test('evaluates active clips deterministically at frame boundaries', () {
    final atStart = project.evaluateAtFrame(10);
    expect(atStart, hasLength(1));
    expect(atStart.single.sourceFrame, 0);
    expect(project.evaluateAtFrame(100), isEmpty);
    expect(project.evaluateAtFrame(600), isEmpty);
  });

  test('schema v1 projects migrate to the current schema with safe defaults', () {
    final legacy = project.toJson()..['schemaVersion'] = 1;
    final assets = (legacy['assets'] as List).cast<Map<String, Object?>>();
    assets.first.remove('thumbnailUri');
    assets.first.remove('fileSizeBytes');
    final migrated = EditorProject.fromJson(legacy);
    expect(migrated.schemaVersion, EditorProject.currentSchemaVersion);
    expect(migrated.assets.single.thumbnailUri, isNull);
    expect(migrated.assets.single.fileSizeBytes, isNull);
    expect(migrated.validate(), isEmpty);
  });

  test('save and load preserve the complete project', () async {
    await repository.save(project);
    final restored = await repository.load(project.id);
    expect(restored, isNotNull);
    expect(restored!.toJson(), project.toJson());
  });

  test('saving again replaces the previous document', () async {
    await repository.save(project);
    final changed = EditorProject(
      id: project.id, name: 'Updated title', width: project.width,
      height: project.height, frameRateNumerator: project.frameRateNumerator,
      frameRateDenominator: project.frameRateDenominator,
      durationFrames: project.durationFrames,
    );
    await repository.save(changed);
    expect((await repository.load(project.id))!.name, 'Updated title');
    expect(await repository.listProjectIds(), [project.id]);
    expect((await tempDirectory.list().toList()).where(
      (entry) => entry.path.endsWith('.tmp')), isEmpty);
  });

  test('missing projects return null and delete reports false', () async {
    expect(await repository.load('missing'), isNull);
    expect(await repository.delete('missing'), isFalse);
  });

  test('delete removes a saved project', () async {
    await repository.save(project);
    expect(await repository.delete(project.id), isTrue);
    expect(await repository.load(project.id), isNull);
    expect(await repository.listProjectIds(), isEmpty);
  });

  test('rejects path-like project IDs', () {
    expect(() => repository.load('../outside'), throwsArgumentError);
  });

  test('rejects source ranges that exceed known asset duration', () async {
    final invalid = EditorProject(
      id: 'source-range', name: 'Invalid source range', width: 1280, height: 720,
      frameRateNumerator: 30, durationFrames: 60,
      assets: const [AssetReference(id: 'short', uri: 'file:///short.mp4',
        kind: TrackKind.video, durationFrames: 20)],
      tracks: const [TimelineTrack(id: 'track', name: 'Video', kind: TrackKind.video,
        clips: [TimelineClip(id: 'clip', startFrame: 0, durationFrames: 15,
          sourceInFrame: 10, assetId: 'short')])],
    );
    expect(invalid.validate(), contains('Clip source range exceeds asset duration.'));
    expect(() => repository.save(invalid), throwsArgumentError);
  });

  test('refuses to save projects with invalid references', () async {
    final invalid = EditorProject(
      id: 'invalid', name: 'Invalid', width: 1280, height: 720,
      frameRateNumerator: 30, durationFrames: 30,
      tracks: const [TimelineTrack(id: 'track', name: 'Video',
        kind: TrackKind.video, clips: [TimelineClip(id: 'clip',
          startFrame: 20, durationFrames: 20, assetId: 'missing')])],
    );
    expect(() => repository.save(invalid), throwsArgumentError);
    expect(await repository.load('invalid'), isNull);
  });
}

