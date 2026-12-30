import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frame/domain/animation_effect_model.dart';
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


  test('schema v3 projects migrate with empty Phase 5 clip data', () {
    final legacy = <String, Object?>{
      'schemaVersion': 3,
      'id': 'legacy-v3',
      'name': 'Legacy v3',
      'width': 1920,
      'height': 1080,
      'frameRate': {'numerator': 30, 'denominator': 1},
      'durationFrames': 300,
      'tracks': [
        {
          'id': 'video-track',
          'name': 'Video',
          'kind': 'video',
          'clips': [
            {'id': 'legacy-clip', 'startFrame': 0, 'durationFrames': 60, 'transform': {}},
          ],
        },
      ],
      'assets': <Object?>[],
    };
    final project = EditorProject.decode(jsonEncode(legacy));
    final clip = project.tracks.single.clips.single;
    expect(project.schemaVersion, EditorProject.currentSchemaVersion);
    expect(clip.animationTracks, isEmpty);
    expect(clip.effectGraph.validate(), isEmpty);
    expect(project.validate(), isEmpty);
  });

  test('round-trips clip animation and effect graph in canonical project JSON', () {
    const animation = AnimationKeyframeTrack(
      id: 'opacity',
      propertyPath: 'transform.opacity',
      keyframes: [
        ScalarKeyframe(frame: 0, value: 0),
        ScalarKeyframe(frame: 20, value: 1),
      ],
    );
    const graph = EffectGraph(
      nodes: [
        EffectGraphNode(id: 'source', kind: EffectNodeKind.source),
        EffectGraphNode(id: 'blur', kind: EffectNodeKind.blur, inputs: ['source'], parameters: {'radius': 2.5}),
        EffectGraphNode(id: 'output', kind: EffectNodeKind.output, inputs: ['blur']),
      ],
      outputNodeId: 'output',
    );
    const project = EditorProject(
      id: 'phase5-project',
      name: 'Phase 5',
      width: 1920,
      height: 1080,
      frameRateNumerator: 30,
      durationFrames: 90,
      tracks: [
        TimelineTrack(
          id: 'video-track',
          name: 'Video',
          kind: TrackKind.video,
          clips: [
            TimelineClip(
              id: 'clip-1',
              startFrame: 10,
              durationFrames: 40,
              animationTracks: [animation],
              effectGraph: graph,
            ),
          ],
        ),
      ],
    );
    final restored = EditorProject.decode(project.encode());
    final clip = restored.tracks.single.clips.single;
    expect(clip.animationTracks.single.toJson(), animation.toJson());
    expect(clip.effectGraph.toJson(), graph.toJson());
    expect(clip.evaluateAnimatedValuesAt(15)['transform.opacity'], 0.25);
    expect(project.validate(), isEmpty);
    expect(restored.validate(), isEmpty);
  });

}
