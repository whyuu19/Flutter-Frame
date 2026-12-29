import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frame/domain/project_model.dart';

void main() {
  test('frame time converts with rational frame rate', () {
    expect(const FrameTime(48).toDuration(fpsNumerator: 24).inSeconds, 2);
    expect(FrameTime.fromDuration(const Duration(seconds: 2),
      fpsNumerator: 24).frames, 48);
    expect(() => const FrameTime(1).toDuration(fpsNumerator: 0),
      throwsArgumentError);
  });

  final project = EditorProject(
    id: 'p1', name: 'Demo', width: 1920, height: 1080,
    frameRateNumerator: 30000, frameRateDenominator: 1001,
    durationFrames: 900,
    assets: const [AssetReference(id: 'a1', uri: 'content://video/1',
      kind: TrackKind.video)],
    tracks: const [TimelineTrack(id: 't1', name: 'Video 1',
      kind: TrackKind.video, clips: [TimelineClip(id: 'c1', startFrame: 30,
        durationFrames: 120, assetId: 'a1', sourceInFrame: 12,
        transform: TransformData(x: 12, opacity: 0.8))])],
  );

  test('project JSON round-trip preserves supported fields', () {
    final restored = EditorProject.decode(project.encode());
    expect(restored.toJson(), project.toJson());
    expect(restored.tracks.single.clips.single.endFrame, 150);
  });

  test('validates cross references and timeline boundaries', () {
    expect(project.validate(), isEmpty);
    final invalid = EditorProject(id: 'bad', name: 'Bad', width: 1280,
      height: 720, frameRateNumerator: 30, durationFrames: 60,
      tracks: const [TimelineTrack(id: 't', name: 'Video',
        kind: TrackKind.video, clips: [TimelineClip(id: 'c',
          startFrame: 50, durationFrames: 20, assetId: 'missing')])]);
    expect(invalid.validate(), hasLength(2));
  });

  test('rejects unsupported schema version', () {
    final json = project.toJson()..['schemaVersion'] = 999;
    expect(() => EditorProject.fromJson(json), throwsFormatException);
  });
}
