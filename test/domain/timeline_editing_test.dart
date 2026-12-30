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


  test('horizontal clip movement clamps before same-lane neighbours', () {
    final project = EditorProject(
      id: 'no-overlap-move',
      name: 'No overlap move',
      width: 1920,
      height: 1080,
      frameRateNumerator: 30,
      durationFrames: 300,
      tracks: const [
        TimelineTrack(
          id: 'text-line',
          name: 'Text',
          kind: TrackKind.text,
          clips: [
            TimelineClip(id: 'moving', startFrame: 0, durationFrames: 30),
            TimelineClip(id: 'next', startFrame: 60, durationFrames: 30),
          ],
        ),
      ],
    );

    final movedRight = TimelineEditing.moveClip(
      project,
      trackId: 'text-line',
      clipId: 'moving',
      startFrame: 80,
    );
    expect(
      movedRight.tracks.single.clips
          .firstWhere((clip) => clip.id == 'moving').endFrame,
      60,
    );

    final movedLeft = TimelineEditing.moveClip(
      movedRight,
      trackId: 'text-line',
      clipId: 'next',
      startFrame: 0,
    );
    expect(
      movedLeft.tracks.single.clips
          .firstWhere((clip) => clip.id == 'next').startFrame,
      60,
    );
    expect(movedLeft.validate(), isEmpty);
  });

  test('clip edge trims cannot overlap adjacent clips', () {
    final project = EditorProject(
      id: 'no-overlap-trim',
      name: 'No overlap trim',
      width: 1920,
      height: 1080,
      frameRateNumerator: 30,
      durationFrames: 300,
      tracks: const [
        TimelineTrack(
          id: 'text-line',
          name: 'Text',
          kind: TrackKind.text,
          clips: [
            TimelineClip(id: 'left', startFrame: 0, durationFrames: 30),
            TimelineClip(id: 'middle', startFrame: 60, durationFrames: 30),
            TimelineClip(id: 'right', startFrame: 120, durationFrames: 30),
          ],
        ),
      ],
    );
    final extendedLeft = TimelineEditing.trimClipEnd(
      project,
      trackId: 'text-line',
      clipId: 'left',
      durationDeltaFrames: 100,
    );
    expect(
      extendedLeft.tracks.single.clips
          .firstWhere((clip) => clip.id == 'left').endFrame,
      60,
    );
    final extendedMiddleLeft = TimelineEditing.trimClipStart(
      project,
      trackId: 'text-line',
      clipId: 'middle',
      deltaFrames: -100,
    );
    expect(
      extendedMiddleLeft.tracks.single.clips
          .firstWhere((clip) => clip.id == 'middle').startFrame,
      30,
    );
  });

  test('adding a clip directly to a line rejects an overlap', () {
    final project = EditorProject(
      id: 'no-overlap-add',
      name: 'No overlap add',
      width: 1920,
      height: 1080,
      frameRateNumerator: 30,
      durationFrames: 300,
      tracks: const [
        TimelineTrack(
          id: 'audio-line',
          name: 'Audio',
          kind: TrackKind.audio,
          clips: [
            TimelineClip(id: 'existing', startFrame: 30, durationFrames: 60),
          ],
        ),
      ],
    );
    final next = TimelineEditing.addClipToTrack(
      project,
      trackId: 'audio-line',
      clip: const TimelineClip(
        id: 'overlap',
        startFrame: 60,
        durationFrames: 60,
      ),
    );
    expect(next, same(project));
  });

  test('adjacent clips share a line while overlapping clips use another', () {
    final project = EditorProject(
      id: 'lane-packing',
      name: 'Lane packing',
      width: 1920,
      height: 1080,
      frameRateNumerator: 30,
      durationFrames: 300,
      tracks: const [
        TimelineTrack(
          id: 'text-line-1',
          name: 'Text 1',
          kind: TrackKind.text,
          clips: [
            TimelineClip(id: 'text-a', startFrame: 0, durationFrames: 60),
          ],
        ),
        TimelineTrack(
          id: 'text-line-2',
          name: 'Text 2',
          kind: TrackKind.text,
          clips: [
            TimelineClip(id: 'text-b', startFrame: 60, durationFrames: 60),
          ],
        ),
      ],
    );

    expect(
      TimelineEditing.findAvailableTrackId(
        project,
        candidateTrackIds: const ['text-line-1', 'text-line-2'],
        startFrame: 60,
        durationFrames: 30,
      ),
      'text-line-1',
    );
    expect(
      TimelineEditing.findAvailableTrackId(
        project,
        candidateTrackIds: const ['text-line-1', 'text-line-2'],
        startFrame: 30,
        durationFrames: 30,
      ),
      'text-line-2',
    );
    expect(
      TimelineEditing.findAvailableTrackId(
        project,
        candidateTrackIds: const ['text-line-1', 'text-line-2'],
        startFrame: 30,
        durationFrames: 50,
      ),
      isNull,
    );
  });

  test('moving a clip between lines preserves its Preview transform', () {
    final project = EditorProject(
      id: 'lane-move',
      name: 'Lane move',
      width: 1920,
      height: 1080,
      frameRateNumerator: 30,
      durationFrames: 300,
      tracks: const [
        TimelineTrack(
          id: 'text-line-1',
          name: 'Text 1',
          kind: TrackKind.text,
          clips: [
            TimelineClip(
              id: 'moving-text',
              startFrame: 0,
              durationFrames: 30,
              text: 'Keep transform',
              transform: TransformData(
                x: 17,
                y: -8,
                scaleX: 1.2,
                scaleY: 1.2,
                rotationDegrees: 4,
              ),
            ),
          ],
        ),
        TimelineTrack(
          id: 'text-line-2',
          name: 'Text 2',
          kind: TrackKind.text,
          clips: [
            TimelineClip(id: 'other-text', startFrame: 60, durationFrames: 30),
          ],
        ),
      ],
    );
    final moved = TimelineEditing.moveClipToTrack(
      project,
      sourceTrackId: 'text-line-1',
      clipId: 'moving-text',
      targetTrackId: 'text-line-2',
    );
    expect(moved.tracks, hasLength(1));
    final clip = moved.tracks.single.clips.firstWhere(
      (item) => item.id == 'moving-text',
    );
    expect(clip.transform.x, 17);
    expect(clip.transform.y, -8);
    expect(clip.transform.scaleX, 1.2);
    expect(clip.transform.rotationDegrees, 4);
    expect(moved.validate(), isEmpty);
  });

  test('primary video cannot be moved into an overlay line', () {
    final project = EditorProject(
      id: 'primary-video-lane',
      name: 'Primary video',
      width: 1920,
      height: 1080,
      frameRateNumerator: 30,
      durationFrames: 300,
      tracks: const [
        TimelineTrack(
          id: 'main-video',
          name: 'Main video',
          kind: TrackKind.video,
          isPrimaryVideo: true,
          clips: [
            TimelineClip(
              id: 'main-video-clip',
              startFrame: 0,
              durationFrames: 120,
            ),
          ],
        ),
        TimelineTrack(
          id: 'overlay-video',
          name: 'Overlay video',
          kind: TrackKind.video,
          clips: [
            TimelineClip(
              id: 'overlay-video-clip',
              startFrame: 150,
              durationFrames: 60,
            ),
          ],
        ),
      ],
    );
    expect(
      TimelineEditing.moveClipToTrack(
        project,
        sourceTrackId: 'main-video',
        clipId: 'main-video-clip',
        targetTrackId: 'overlay-video',
      ),
      same(project),
    );
  });

  test('still image can extend past nominal asset duration', () {
    final project = EditorProject(
      id: 'still-image-trim',
      name: 'Still image trim',
      width: 1920,
      height: 1080,
      frameRateNumerator: 30,
      durationFrames: 100,
      assets: const [
        AssetReference(
          id: 'still-image',
          uri: '/media/still.jpg',
          kind: TrackKind.image,
          durationFrames: 30,
        ),
      ],
      tracks: const [
        TimelineTrack(
          id: 'overlay-line',
          name: 'Overlay 1',
          kind: TrackKind.image,
          clips: [
            TimelineClip(
              id: 'still-clip',
              startFrame: 60,
              durationFrames: 30,
              assetId: 'still-image',
            ),
          ],
        ),
      ],
    );
    final extended = TimelineEditing.trimClipEnd(
      project,
      trackId: 'overlay-line',
      clipId: 'still-clip',
      durationDeltaFrames: 60,
    );
    expect(extended.tracks.single.clips.single.durationFrames, 90);
    expect(extended.durationFrames, 150);
    expect(extended.validate(), isEmpty);
  });

  test('main video transitions are separate and survive serialization', () {
    final project = EditorProject(
      id: 'video-transitions',
      name: 'Video transitions',
      width: 1920,
      height: 1080,
      frameRateNumerator: 30,
      durationFrames: 90,
      tracks: const [
        TimelineTrack(
          id: 'main-video',
          name: 'Main video',
          kind: TrackKind.video,
          isPrimaryVideo: true,
          clips: [
            TimelineClip(id: 'video-left', startFrame: 0, durationFrames: 45),
            TimelineClip(id: 'video-right', startFrame: 45, durationFrames: 45),
          ],
        ),
      ],
    );
    final withTransition = TimelineEditing.addTransition(
      project,
      trackId: 'main-video',
      transition: const TimelineTransition(
        id: 'transition-1',
        fromClipId: 'video-left',
        toClipId: 'video-right',
        durationFrames: 15,
        preset: 'Dissolve',
      ),
    );
    expect(withTransition.tracks.single.transitions, hasLength(1));
    final restored = EditorProject.decode(withTransition.encode());
    expect(restored.tracks.single.isPrimaryVideo, isTrue);
    expect(restored.tracks.single.transitions.single.preset, 'Dissolve');
    expect(restored.validate(), isEmpty);
  });


  test('visual stack reorders between group lanes without changing timing or audio', () {
    const project = EditorProject(id: 'visual-stack', name: 'Visual stack', width: 1920, height: 1080,
      frameRateNumerator: 30, durationFrames: 120, visualStackOrder: ['main-clip', 'overlay-clip'],
      tracks: [
        TimelineTrack(id: 'main', name: 'Main Video', kind: TrackKind.video, isPrimaryVideo: true,
          clips: [TimelineClip(id: 'main-clip', startFrame: 0, durationFrames: 90)]),
        TimelineTrack(id: 'overlay', name: 'Overlay', kind: TrackKind.image,
          clips: [TimelineClip(id: 'overlay-clip', startFrame: 15, durationFrames: 45)]),
        TimelineTrack(id: 'audio', name: 'Audio', kind: TrackKind.audio,
          clips: [TimelineClip(id: 'audio-clip', startFrame: 0, durationFrames: 90)]),
      ]);
    final reordered = TimelineEditing.bringClipToFront(project, 'main-clip');
    expect(reordered.visualStackOrder, ['overlay-clip', 'main-clip']);
    expect(reordered.tracks.map((track) => track.id).toList(), ['main', 'overlay', 'audio']);
    expect(reordered.tracks.first.clips.single.startFrame, 0);
    expect(reordered.visualStackOrder, isNot(contains('audio-clip')));
    expect(reordered.evaluateAtFrame(20).map((item) => item.clip.id).toList(),
      ['overlay-clip', 'main-clip', 'audio-clip']);
    final restored = EditorProject.decode(reordered.encode());
    expect(restored.resolvedVisualStackOrder, ['overlay-clip', 'main-clip']);
    expect(restored.validate(), isEmpty);
  });

  test('track and clip lock/visibility remain independent', () {
    final project = _project();
    final locked = TimelineEditing.setClipLocked(project, trackId: 'track', clipId: 'clip', locked: true);
    expect(TimelineEditing.moveClip(locked, trackId: 'track', clipId: 'clip', startFrame: 90), same(locked));
    final hiddenClip = TimelineEditing.setClipVisibility(locked, trackId: 'track', clipId: 'clip', visible: false);
    expect(hiddenClip.tracks.single.clips.single.locked, isTrue);
    expect(hiddenClip.evaluateAtFrame(40), isEmpty);
    final hiddenTrack = TimelineEditing.setTrackVisibility(project, trackId: 'track', visible: false);
    expect(hiddenTrack.tracks.single.visible, isFalse);
    expect(hiddenTrack.tracks.single.clips.single.visible, isTrue);
    expect(hiddenTrack.evaluateAtFrame(40), isEmpty);
    final lockedTrack = TimelineEditing.setTrackLocked(project, trackId: 'track', locked: true);
    expect(TimelineEditing.moveClip(lockedTrack, trackId: 'track', clipId: 'clip', startFrame: 90), same(lockedTrack));
  });

  test('playhead attraction handles either edge with zoom-aware screen threshold', () {
    int snap(int proposed, double width) => TimelineEditing.snapClipStartToPlayhead(
      proposedStartFrame: proposed, durationFrames: 30, playheadFrame: 100,
      projectDurationFrames: 300, contentWidth: width, thresholdLogicalPixels: 8);
    expect(snap(94, 300), 100);
    expect(snap(76, 300), 70);
    expect(snap(90, 300), 90);
    expect(snap(97, 600), 100);
    expect(snap(90, 600), 90);
    expect(snap(94, 0), 94);
  });


  test('split keeps both visual segments at the same explicit stack depth', () {
    const project = EditorProject(
      id: 'split-stack',
      name: 'Split stack',
      width: 1920,
      height: 1080,
      frameRateNumerator: 30,
      durationFrames: 120,
      visualStackOrder: ['back', 'split-me', 'front'],
      tracks: [
        TimelineTrack(
          id: 'video',
          name: 'Main Video',
          kind: TrackKind.video,
          isPrimaryVideo: true,
          clips: [
            TimelineClip(id: 'back', startFrame: 0, durationFrames: 30),
            TimelineClip(id: 'split-me', startFrame: 30, durationFrames: 60),
            TimelineClip(id: 'front', startFrame: 90, durationFrames: 30),
          ],
        ),
      ],
    );
    final split = TimelineEditing.splitClip(
      project,
      trackId: 'video',
      clipId: 'split-me',
      splitFrame: 60,
      newClipId: 'split-right',
    );
    expect(split, isNotNull);
    expect(split!.visualStackOrder, ['back', 'split-me', 'split-right', 'front']);
    expect(split.validate(), isEmpty);
    expect(EditorProject.decode(split.encode()).resolvedVisualStackOrder,
      ['back', 'split-me', 'split-right', 'front']);
  });

  test('deleting visual clips or tracks prunes dangling stack IDs', () {
    const project = EditorProject(
      id: 'delete-stack',
      name: 'Delete stack',
      width: 1920,
      height: 1080,
      frameRateNumerator: 30,
      durationFrames: 120,
      visualStackOrder: ['main-clip', 'overlay-clip'],
      tracks: [
        TimelineTrack(
          id: 'main',
          name: 'Main Video',
          kind: TrackKind.video,
          isPrimaryVideo: true,
          clips: [TimelineClip(id: 'main-clip', startFrame: 0, durationFrames: 90)],
        ),
        TimelineTrack(
          id: 'overlay',
          name: 'Overlay',
          kind: TrackKind.image,
          clips: [TimelineClip(id: 'overlay-clip', startFrame: 20, durationFrames: 40)],
        ),
      ],
    );
    final deletedClip = TimelineEditing.deleteClip(
      project, trackId: 'overlay', clipId: 'overlay-clip',
    );
    expect(deletedClip.visualStackOrder, ['main-clip']);
    expect(deletedClip.validate(), isEmpty);

    final deletedTrack = TimelineEditing.deleteTrack(
      project, trackId: 'overlay',
    );
    expect(deletedTrack.visualStackOrder, ['main-clip']);
    expect(deletedTrack.validate(), isEmpty);
  });

  test('text styling persists and survives clip splitting', () {
    final project = EditorProject(
      id: 'styled-text-project',
      name: 'Styled text',
      width: 1920,
      height: 1080,
      frameRateNumerator: 30,
      durationFrames: 120,
      tracks: const [
        TimelineTrack(
          id: 'text-track',
          name: 'Text',
          kind: TrackKind.text,
          clips: [
            TimelineClip(
              id: 'text-clip',
              startFrame: 0,
              durationFrames: 90,
              text: 'Typography',
            ),
          ],
        ),
      ],
    );
    final styled = TimelineEditing.updateClipTextStyle(
      project,
      trackId: 'text-track',
      clipId: 'text-clip',
      fontFamily: 'serif',
      fontSize: 42,
      fontWeight: 600,
      textColor: 0xFFFFD166,
      textAlign: 'left',
      letterSpacing: 1.5,
      isItalic: true,
    );
    final clip = styled.tracks.single.clips.single;
    expect(clip.fontFamily, 'serif');
    expect(clip.fontSize, 42);
    expect(clip.fontWeight, 600);
    expect(clip.textColor, 0xFFFFD166);
    expect(clip.textAlign, 'left');
    expect(clip.letterSpacing, 1.5);
    expect(clip.isItalic, isTrue);

    final restored = EditorProject.decode(styled.encode());
    final restoredClip = restored.tracks.single.clips.single;
    expect(restoredClip.fontFamily, 'serif');
    expect(restoredClip.fontSize, 42);
    expect(restoredClip.fontWeight, 600);
    expect(restoredClip.textColor, 0xFFFFD166);
    expect(restoredClip.textAlign, 'left');
    expect(restoredClip.letterSpacing, 1.5);
    expect(restoredClip.isItalic, isTrue);
    expect(restored.validate(), isEmpty);

    final split = TimelineEditing.splitClip(
      restored,
      trackId: 'text-track',
      clipId: 'text-clip',
      splitFrame: 45,
      newClipId: 'text-clip-right',
    );
    expect(split, isNotNull);
    expect(split!.tracks.single.clips.last.fontFamily, 'serif');
    expect(split.tracks.single.clips.last.textColor, 0xFFFFD166);
    expect(split.tracks.single.clips.last.isItalic, isTrue);
  });

  test('track mute is persisted only for audio tracks', () {
    final audioProject = EditorProject(
      id: 'audio-project',
      name: 'Audio',
      width: 1920,
      height: 1080,
      frameRateNumerator: 30,
      durationFrames: 120,
      tracks: const [
        TimelineTrack(id: 'audio-track', name: 'Music', kind: TrackKind.audio),
      ],
    );
    final muted = TimelineEditing.setTrackMuted(
      audioProject,
      trackId: 'audio-track',
      muted: true,
    );
    expect(muted.tracks.single.muted, isTrue);
    expect(EditorProject.decode(muted.encode()).tracks.single.muted, isTrue);
    expect(
      TimelineEditing.setTrackMuted(_project(), trackId: 'track', muted: true),
      same(_project()),
    );
  });

}
