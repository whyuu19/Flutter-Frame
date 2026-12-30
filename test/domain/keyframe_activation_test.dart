import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frame/domain/project_model.dart';
import 'package:flutter_frame/domain/timeline_editing.dart';

void main() {
  group('transform keyframe authoring and evaluation', () {
    EditorProject createProject() => const EditorProject(
          id: 'keyframe-project',
          name: 'Keyframe test',
          width: 1920,
          height: 1080,
          frameRateNumerator: 30,
          durationFrames: 90,
          tracks: [
            TimelineTrack(
              id: 'video-track',
              name: 'Main Video',
              kind: TrackKind.video,
              isPrimaryVideo: true,
              clips: [
                TimelineClip(
                  id: 'video-clip',
                  startFrame: 10,
                  durationFrames: 60,
                ),
              ],
            ),
          ],
        );

    TimelineClip selected(EditorProject project) =>
        project.tracks.single.clips.single;

    test('writes six transform tracks and interpolates the resolved Preview transform', () {
      final first = TimelineEditing.setTransformKeyframesAtFrame(
        createProject(),
        trackId: 'video-track',
        clipId: 'video-clip',
        timelineFrame: 10,
        transform: const TransformData(
          x: 0,
          y: 10,
          scaleX: 1,
          scaleY: 1,
          rotationDegrees: 0,
          opacity: 1,
        ),
      );
      final second = TimelineEditing.setTransformKeyframesAtFrame(
        first,
        trackId: 'video-track',
        clipId: 'video-clip',
        timelineFrame: 40,
        transform: const TransformData(
          x: 120,
          y: 50,
          scaleX: 2,
          scaleY: 1.5,
          rotationDegrees: 90,
          opacity: .5,
        ),
      );

      expect(selected(second).animationTracks, hasLength(6));
      final middle = selected(second).transformAtFrame(25);
      expect(middle.x, closeTo(60, .000001));
      expect(middle.y, closeTo(30, .000001));
      expect(middle.scaleX, closeTo(1.5, .000001));
      expect(middle.scaleY, closeTo(1.25, .000001));
      expect(middle.rotationDegrees, closeTo(45, .000001));
      expect(middle.opacity, closeTo(.75, .000001));
    });

    test('direct transform editing writes a value at the active playhead', () {
      final first = TimelineEditing.setTransformKeyframesAtFrame(
        createProject(),
        trackId: 'video-track',
        clipId: 'video-clip',
        timelineFrame: 10,
        transform: const TransformData(x: 0),
      );
      final second = TimelineEditing.setTransformKeyframesAtFrame(
        first,
        trackId: 'video-track',
        clipId: 'video-clip',
        timelineFrame: 40,
        transform: const TransformData(x: 120),
      );
      final edited = TimelineEditing.updateClipTransformAtFrame(
        second,
        trackId: 'video-track',
        clipId: 'video-clip',
        timelineFrame: 25,
        transform: const TransformData(x: 60),
      );
      expect(selected(edited).transformAtFrame(25).x, closeTo(60, .000001));
      final xTrack = selected(edited).animationTracks
          .firstWhere((item) => item.propertyPath == 'transform.x');
      expect(xTrack.keyframes.map((item) => item.frame), [0, 15, 30]);
    });

    test('same-frame writes update points and removal preserves other frames', () {
      final first = TimelineEditing.setTransformKeyframesAtFrame(
        createProject(),
        trackId: 'video-track',
        clipId: 'video-clip',
        timelineFrame: 20,
        transform: const TransformData(x: 10),
      );
      final updated = TimelineEditing.setTransformKeyframesAtFrame(
        first,
        trackId: 'video-track',
        clipId: 'video-clip',
        timelineFrame: 20,
        transform: const TransformData(x: 25),
      );
      final xTrack = selected(updated).animationTracks
          .firstWhere((item) => item.propertyPath == 'transform.x');
      expect(xTrack.keyframes, hasLength(1));
      expect(xTrack.keyframes.single.value, 25);

      final later = TimelineEditing.setTransformKeyframesAtFrame(
        updated,
        trackId: 'video-track',
        clipId: 'video-clip',
        timelineFrame: 30,
        transform: const TransformData(x: 50),
      );
      final removed = TimelineEditing.removeTransformKeyframesAtFrame(
        later,
        trackId: 'video-track',
        clipId: 'video-clip',
        timelineFrame: 20,
      );
      final remainingX = selected(removed).animationTracks
          .firstWhere((item) => item.propertyPath == 'transform.x');
      expect(remainingX.keyframes, hasLength(1));
      expect(remainingX.keyframes.single.frame, 20);
    });

    test('rejects frames outside the owning clip without changing the project', () {
      final original = createProject();
      final result = TimelineEditing.setTransformKeyframesAtFrame(
        original,
        trackId: 'video-track',
        clipId: 'video-clip',
        timelineFrame: 70,
        transform: const TransformData(x: 25),
      );
      expect(result, same(original));
    });

    test('serialized keyframes survive a project round trip', () {
      final keyed = TimelineEditing.setTransformKeyframesAtFrame(
        createProject(),
        trackId: 'video-track',
        clipId: 'video-clip',
        timelineFrame: 22,
        transform: const TransformData(x: 40, opacity: .7),
      );
      final restored = EditorProject.decode(keyed.encode());
      expect(
        selected(restored).transformAtFrame(22).x,
        closeTo(40, .000001),
      );
      expect(
        selected(restored).transformAtFrame(12).opacity,
        closeTo(.7, .000001),
      );
    });
  });
}
