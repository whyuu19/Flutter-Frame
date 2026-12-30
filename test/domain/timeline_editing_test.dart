import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frame/domain/project_model.dart';
import 'package:flutter_frame/domain/timeline_editing.dart';

EditorProject _project() => const EditorProject(
  id: 'project',
  name: 'Timeline test',
  width: 1920,
  height: 1080,
  frameRateNumerator: 30,
  durationFrames: 300,
  assets: [
    AssetReference(
      id: 'asset',
      uri: 'content://asset/1',
      kind: TrackKind.video,
      durationFrames: 300,
    ),
  ],
  tracks: [
    TimelineTrack(
      id: 'track',
      name: 'Video',
      kind: TrackKind.video,
      clips: [
        TimelineClip(
          id: 'clip',
          startFrame: 30,
          durationFrames: 120,
          assetId: 'asset',
          sourceInFrame: 15,
        ),
      ],
    ),
  ],
);

TimelineClip _clip(EditorProject project) => project.tracks.single.clips.first;

void main() {
  test('moves a clip while clamping it to the composition', () {
    final moved = TimelineEditing.moveClip(
      _project(),
      trackId: 'track',
      clipId: 'clip',
      startFrame: 250,
    );
    expect(_clip(moved).startFrame, 180);
    expect(moved.validate(), isEmpty);
  });

  test('trims clip start and advances its source in-point', () {
    final trimmed = TimelineEditing.trimClipStart(
      _project(),
      trackId: 'track',
      clipId: 'clip',
      deltaFrames: 15,
    );
    expect(_clip(trimmed).startFrame, 45);
    expect(_clip(trimmed).durationFrames, 105);
    expect(_clip(trimmed).sourceInFrame, 30);
    expect(trimmed.validate(), isEmpty);
  });

  test('extends a generated clip start without making source time negative', () {
    final generated = EditorProject(
      id: 'generated-project',
      name: 'Generated clip',
      width: 1920,
      height: 1080,
      frameRateNumerator: 30,
      durationFrames: 300,
      tracks: const [
        TimelineTrack(
          id: 'shape-track',
          name: 'Shape',
          kind: TrackKind.shape,
          clips: [
            TimelineClip(
              id: 'shape-clip',
              startFrame: 30,
              durationFrames: 90,
            ),
          ],
        ),
      ],
    );
    final extended = TimelineEditing.trimClipStart(
      generated,
      trackId: 'shape-track',
      clipId: 'shape-clip',
      deltaFrames: -15,
    );
    final clip = extended.tracks.single.clips.single;
    expect(clip.startFrame, 15);
    expect(clip.durationFrames, 105);
    expect(clip.sourceInFrame, 0);
    expect(extended.validate(), isEmpty);
  });

  test('trims clip end without allowing a zero duration', () {
    final trimmed = TimelineEditing.trimClipEnd(
      _project(),
      trackId: 'track',
      clipId: 'clip',
      durationDeltaFrames: -500,
    );
    expect(_clip(trimmed).durationFrames, 1);
    expect(trimmed.validate(), isEmpty);
  });

  test('extends a generated clip and grows the composition duration', () {
    final project = EditorProject(
      id: 'text-project',
      name: 'Text duration',
      width: 1920,
      height: 1080,
      frameRateNumerator: 30,
      durationFrames: 100,
      tracks: const [
        TimelineTrack(
          id: 'text-track',
          name: 'Text',
          kind: TrackKind.text,
          clips: [
            TimelineClip(
              id: 'text-clip',
              startFrame: 60,
              durationFrames: 40,
            ),
          ],
        ),
      ],
    );
    final extended = TimelineEditing.trimClipEnd(
      project,
      trackId: 'text-track',
      clipId: 'text-clip',
      durationDeltaFrames: 30,
    );
    expect(extended.tracks.single.clips.single.durationFrames, 70);
    expect(extended.durationFrames, 130);
    expect(extended.validate(), isEmpty);
  });

  test('updates text content and preserves it through serialization', () {
    final edited = TimelineEditing.updateClipText(
      _project(),
      trackId: 'track',
      clipId: 'clip',
      text: 'Hello Flutter Frame',
    );
    expect(_clip(edited).text, 'Hello Flutter Frame');
    final restored = EditorProject.decode(edited.encode());
    expect(_clip(restored).text, 'Hello Flutter Frame');
    expect(restored.validate(), isEmpty);
  });

  test('extends a generated clip and grows the composition duration', () {
    final project = EditorProject(
      id: 'text-project',
      name: 'Text duration',
      width: 1920,
      height: 1080,
      frameRateNumerator: 30,
      durationFrames: 100,
      tracks: const [
        TimelineTrack(
          id: 'text-track',
          name: 'Text',
          kind: TrackKind.text,
          clips: [
            TimelineClip(
              id: 'text-clip',
              startFrame: 60,
              durationFrames: 40,
            ),
          ],
        ),
      ],
    );
    final extended = TimelineEditing.trimClipEnd(
      project,
      trackId: 'text-track',
      clipId: 'text-clip',
      durationDeltaFrames: 30,
    );
    expect(extended.tracks.single.clips.single.durationFrames, 70);
    expect(extended.durationFrames, 130);
    expect(extended.validate(), isEmpty);
  });

  test('splits clip and preserves continuous source frames', () {
    final split = TimelineEditing.splitClip(
      _project(),
      trackId: 'track',
      clipId: 'clip',
      splitFrame: 90,
      newClipId: 'clip-right',
    );
    expect(split, isNotNull);
    final clips = split!.tracks.single.clips;
    expect(clips, hasLength(2));
    expect(clips[0].endFrame, clips[1].startFrame);
    expect(clips[0].sourceInFrame + clips[0].durationFrames,
        clips[1].sourceInFrame);
    expect(split.validate(), isEmpty);
  });

  test('rejects split at a clip boundary', () {
    final split = TimelineEditing.splitClip(
      _project(),
      trackId: 'track',
      clipId: 'clip',
      splitFrame: 30,
      newClipId: 'clip-right',
    );
    expect(split, isNull);
  });

  test('moves only one split clip into a new adjacent track', () {
    final split = TimelineEditing.splitClip(
      _project(),
      trackId: 'track',
      clipId: 'clip',
      splitFrame: 90,
      newClipId: 'clip-right',
    )!;
    final layered = TimelineEditing.moveClipToNewTrack(
      split,
      trackId: 'track',
      clipId: 'clip-right',
      newTrackId: 'track-layer',
      newTrackName: 'Text • Layer 2',
      insertAbove: true,
    );

    expect(layered.tracks, hasLength(2));
    expect(layered.tracks.first.id, 'track-layer');
    expect(layered.tracks.first.clips.single.id, 'clip-right');
    expect(layered.tracks.last.id, 'track');
    expect(layered.tracks.last.clips.single.id, 'clip');
    expect(layered.tracks.last.clips.single.startFrame, 30);
    expect(layered.assets.single.id, 'asset');
    expect(layered.validate(), isEmpty);
  });

  test('deletes a clip but preserves its track', () {
    final deleted = TimelineEditing.deleteClip(
      _project(),
      trackId: 'track',
      clipId: 'clip',
    );
    expect(deleted.tracks.single.clips, isEmpty);
    expect(deleted.validate(), isEmpty);
  });

  test('deletes a track and preserves imported assets in the library', () {
    final deleted = TimelineEditing.deleteTrack(
      _project(),
      trackId: 'track',
    );
    expect(deleted.tracks, isEmpty);
    expect(deleted.assets.single.id, 'asset');
    expect(deleted.validate(), isEmpty);
    expect(
      TimelineEditing.deleteTrack(deleted, trackId: 'missing-track'),
      same(deleted),
    );
  });

  test('renames a track and adds a placeholder track', () {
    final renamed = TimelineEditing.renameTrack(
      _project(),
      trackId: 'track',
      name: 'Main footage',
    );
    expect(renamed.tracks.single.name, 'Main footage');
    final added = TimelineEditing.addTrack(
      renamed,
      trackId: 'text-track',
      name: 'Text 1',
      kind: TrackKind.text,
      initialClip: const TimelineClip(
        id: 'text-clip',
        startFrame: 0,
        durationFrames: 90,
      ),
    );
    expect(added.tracks, hasLength(2));
    expect(added.validate(), isEmpty);
  });
  test('adds imported assets to the library without changing timeline tracks', () {
    final imported = const AssetReference(
      id: 'imported-video',
      uri: '/app/media/clip.mp4',
      kind: TrackKind.video,
      displayName: 'clip.mp4',
      durationFrames: 900,
      durationMilliseconds: 30000,
      width: 1920,
      height: 1080,
      fileSizeBytes: 1024,
      mimeType: 'video/mp4',
      thumbnailUri: '/app/media/clip-thumb.jpg',
      frameRate: 30,
    );
    final next = TimelineEditing.addAssetsToLibrary(_project(), [imported]);
    expect(next.assets, hasLength(2));
    expect(next.tracks, same(_project().tracks));
    expect(next.assets.last.thumbnailUri, '/app/media/clip-thumb.jpg');
    expect(next.validate(), isEmpty);
    expect(
      TimelineEditing.addAssetsToLibrary(next, [imported]),
      same(next),
    );
  });

  test('places imported media on a track and extends the composition', () {
    final imported = const AssetReference(
      id: 'long-video',
      uri: '/app/media/long.mp4',
      kind: TrackKind.video,
      displayName: 'long.mp4',
      durationFrames: 900,
    );
    final withAsset = TimelineEditing.addAssetsToLibrary(_project(), [imported]);
    final placed = TimelineEditing.placeAssetOnTimeline(
      withAsset,
      assetId: 'long-video',
      trackId: 'long-video-track',
      clipId: 'long-video-clip',
      startFrame: 250,
      fallbackDurationFrames: 150,
    );
    expect(placed.tracks.last.clips.single.assetId, 'long-video');
    expect(placed.tracks.last.clips.single.startFrame, 250);
    expect(placed.durationFrames, 1150);
    expect(placed.validate(), isEmpty);
  });

  test('reorders tracks without changing their clips', () {
    final withAudio = TimelineEditing.addTrack(
      _project(),
      trackId: 'audio-track',
      name: 'Audio',
      kind: TrackKind.audio,
      initialClip: const TimelineClip(
        id: 'audio-clip',
        startFrame: 0,
        durationFrames: 90,
      ),
    );
    final withText = TimelineEditing.addTrack(
      withAudio,
      trackId: 'text-track',
      name: 'Text',
      kind: TrackKind.text,
      initialClip: const TimelineClip(
        id: 'text-clip',
        startFrame: 30,
        durationFrames: 60,
      ),
    );

    final reordered = TimelineEditing.reorderTrack(
      withText,
      trackId: 'track',
      newIndex: 2,
    );

    expect(
      reordered.tracks.map((track) => track.id).toList(),
      ['audio-track', 'text-track', 'track'],
    );
    expect(reordered.tracks.last.clips.single.id, 'clip');
    expect(reordered.validate(), isEmpty);
    expect(
      TimelineEditing.reorderTrack(
        reordered,
        trackId: 'missing-track',
        newIndex: 0,
      ),
      same(reordered),
    );
  });

}
