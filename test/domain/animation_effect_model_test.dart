import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frame/domain/animation_effect_model.dart';

void main() {
  group('AnimationKeyframeTrack', () {
    test('evaluates linear values at integer clip-local frames', () {
      const track = AnimationKeyframeTrack(
        id: 'opacity',
        propertyPath: 'transform.opacity',
        keyframes: [
          ScalarKeyframe(frame: 0, value: 0),
          ScalarKeyframe(frame: 10, value: 1),
        ],
      );
      expect(track.validate(), isEmpty);
      expect(track.evaluateAt(5), closeTo(0.5, 0.000001));
      expect(track.evaluateAt(0), 0);
      expect(track.evaluateAt(20), 1);
    });

    test('supports hold and deterministic easing modes', () {
      const hold = AnimationKeyframeTrack(
        id: 'hold',
        propertyPath: 'transform.x',
        keyframes: [
          ScalarKeyframe(frame: 0, value: 2, interpolation: KeyframeInterpolation.hold),
          ScalarKeyframe(frame: 10, value: 8),
        ],
      );
      const easeIn = AnimationKeyframeTrack(
        id: 'ease-in',
        propertyPath: 'transform.x',
        keyframes: [
          ScalarKeyframe(frame: 0, value: 0, interpolation: KeyframeInterpolation.easeIn),
          ScalarKeyframe(frame: 10, value: 1),
        ],
      );
      const easeOut = AnimationKeyframeTrack(
        id: 'ease-out',
        propertyPath: 'transform.x',
        keyframes: [
          ScalarKeyframe(frame: 0, value: 0, interpolation: KeyframeInterpolation.easeOut),
          ScalarKeyframe(frame: 10, value: 1),
        ],
      );
      const easeInOut = AnimationKeyframeTrack(
        id: 'ease-in-out',
        propertyPath: 'transform.x',
        keyframes: [
          ScalarKeyframe(frame: 0, value: 0, interpolation: KeyframeInterpolation.easeInOut),
          ScalarKeyframe(frame: 10, value: 1),
        ],
      );
      expect(hold.evaluateAt(5), 2);
      expect(easeIn.evaluateAt(5), closeTo(0.25, 0.000001));
      expect(easeOut.evaluateAt(5), closeTo(0.75, 0.000001));
      expect(easeInOut.evaluateAt(5), closeTo(0.5, 0.000001));
    });

    test('returns null when disabled or empty and rejects negative frames', () {
      const disabled = AnimationKeyframeTrack(
        id: 'disabled',
        propertyPath: 'transform.opacity',
        enabled: false,
        keyframes: [ScalarKeyframe(frame: 0, value: 1)],
      );
      const empty = AnimationKeyframeTrack(
        id: 'empty',
        propertyPath: 'transform.opacity',
        keyframes: [],
      );
      expect(disabled.evaluateAt(0), isNull);
      expect(empty.evaluateAt(0), isNull);
      expect(() => empty.evaluateAt(-1), throwsArgumentError);
    });

    test('validation catches duplicate, unordered, and non-finite keyframes', () {
      const invalid = AnimationKeyframeTrack(
        id: 'invalid',
        propertyPath: 'transform.opacity',
        keyframes: [
          ScalarKeyframe(frame: 4, value: 0),
          ScalarKeyframe(frame: 4, value: double.infinity),
          ScalarKeyframe(frame: 2, value: 1),
        ],
      );
      expect(invalid.validate(), isNotEmpty);
    });

    test('round-trips keyframe track JSON', () {
      const track = AnimationKeyframeTrack(
        id: 'position-x',
        propertyPath: 'transform.x',
        keyframes: [
          ScalarKeyframe(frame: 0, value: -10, interpolation: KeyframeInterpolation.easeInOut),
          ScalarKeyframe(frame: 24, value: 10),
        ],
      );
      final restored = AnimationKeyframeTrack.fromJson(
        Map<String, dynamic>.from(track.toJson()),
      );
      expect(restored.toJson(), track.toJson());
      expect(restored.evaluateAt(12), closeTo(0, 0.000001));
    });
  });

  group('EffectGraph', () {
    test('validates and orders nodes from upstream to output', () {
      const graph = EffectGraph(
        nodes: [
          EffectGraphNode(id: 'output', kind: EffectNodeKind.output, inputs: ['blur']),
          EffectGraphNode(id: 'blur', kind: EffectNodeKind.blur, inputs: ['source'], parameters: {'radius': 4}),
          EffectGraphNode(id: 'source', kind: EffectNodeKind.source),
        ],
        outputNodeId: 'output',
      );
      expect(graph.validate(), isEmpty);
      expect(graph.topologicalOrder().map((node) => node.id).toList(), ['source', 'blur', 'output']);
      final restored = EffectGraph.fromJson(Map<String, dynamic>.from(graph.toJson()));
      expect(restored.toJson(), graph.toJson());
    });

    test('rejects missing references and cycles', () {
      const missingInput = EffectGraph(
        nodes: [
          EffectGraphNode(id: 'blur', kind: EffectNodeKind.blur, inputs: ['missing']),
          EffectGraphNode(id: 'output', kind: EffectNodeKind.output, inputs: ['blur']),
        ],
        outputNodeId: 'output',
      );
      const cycle = EffectGraph(
        nodes: [
          EffectGraphNode(id: 'a', kind: EffectNodeKind.blur, inputs: ['b']),
          EffectGraphNode(id: 'b', kind: EffectNodeKind.blur, inputs: ['a']),
          EffectGraphNode(id: 'output', kind: EffectNodeKind.output, inputs: ['a']),
        ],
        outputNodeId: 'output',
      );
      expect(missingInput.validate(), isNotEmpty);
      expect(cycle.validate(), contains('Effect graph must be acyclic.'));
      expect(() => cycle.topologicalOrder(), throwsStateError);
    });
  });
}
