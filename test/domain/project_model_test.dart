import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frame/domain/project_model.dart';

void main() {
  test('migrates schema v1 assets to schema v2 with metadata defaults', () {
    final legacy = <String, Object?>{
      'schemaVersion': 1,
      'id': 'legacy-project',
      'name': 'Legacy',
      'width': 1920,
      'height': 1080,
      'frameRate': {'numerator': 30, 'denominator': 1},
      'durationFrames': 300,
      'tracks': <Object?>[],
      'assets': [
        {
          'id': 'legacy-asset',
          'uri': '/media/legacy.mp4',
          'kind': 'video',
          'displayName': 'legacy.mp4',
          'durationFrames': 120,
          'width': 1280,
          'height': 720,
        },
      ],
    };

    final project = EditorProject.decode(jsonEncode(legacy));

    expect(project.schemaVersion, EditorProject.currentSchemaVersion);
    expect(project.assets.single.id, 'legacy-asset');
    expect(project.assets.single.mimeType, isNull);
    expect(project.assets.single.thumbnailUri, isNull);
    expect(project.validate(), isEmpty);
  });

  test('round-trips imported media metadata through project JSON', () {
    const asset = AssetReference(
      id: 'video-asset',
      uri: '/private/media/video.mp4',
      kind: TrackKind.video,
      displayName: 'video.mp4',
      durationFrames: 900,
      durationMilliseconds: 30000,
      width: 1920,
      height: 1080,
      fileSizeBytes: 123456,
      mimeType: 'video/mp4',
      thumbnailUri: '/private/media/video-thumb.jpg',
      frameRate: 30,
      sampleRate: 48000,
      audioChannels: 2,
      codec: 'h264',
    );
    const project = EditorProject(
      id: 'media-project',
      name: 'Media project',
      width: 1920,
      height: 1080,
      frameRateNumerator: 30,
      durationFrames: 900,
      assets: [asset],
    );

    final restored = EditorProject.decode(project.encode());

    expect(restored.assets.single.toJson(), asset.toJson());
    expect(restored.validate(), isEmpty);
  });
}
