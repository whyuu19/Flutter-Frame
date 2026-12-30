/// Typed, deterministic animation and effect-graph data for Phase 5.
///
/// Keyframe positions are clip-local integer frames. Validate edited data
/// before evaluation or persistence.
enum KeyframeInterpolation { hold, linear, easeIn, easeOut, easeInOut }

class ScalarKeyframe {
  const ScalarKeyframe({
    required this.frame,
    required this.value,
    this.interpolation = KeyframeInterpolation.linear,
  });

  final int frame;
  final double value;

  /// Interpolation used from this keyframe toward the next keyframe.
  final KeyframeInterpolation interpolation;

  Map<String, Object?> toJson() => {
        'frame': frame,
        'value': value,
        'interpolation': interpolation.name,
      };

  factory ScalarKeyframe.fromJson(Map<String, dynamic> json) =>
      ScalarKeyframe(
        frame: _readInt(json, 'frame'),
        value: _readDouble(json, 'value'),
        interpolation: _readEnum(
          KeyframeInterpolation.values,
          json['interpolation'],
        ),
      );
}

/// One animated scalar property on a clip, evaluated in clip-local frames.
class AnimationKeyframeTrack {
  const AnimationKeyframeTrack({
    required this.id,
    required this.propertyPath,
    required this.keyframes,
    this.enabled = true,
  });

  final String id;
  final String propertyPath;
  final List<ScalarKeyframe> keyframes;
  final bool enabled;

  /// Returns null when disabled or empty. Values outside the keyed range
  /// hold the nearest endpoint. Call validate before evaluation.
  double? evaluateAt(int localFrame) {
    if (localFrame < 0) {
      throw ArgumentError.value(localFrame, 'localFrame', 'Must be >= 0.');
    }
    if (!enabled || keyframes.isEmpty) return null;
    if (localFrame <= keyframes.first.frame) return keyframes.first.value;

    for (var index = 1; index < keyframes.length; index++) {
      final right = keyframes[index];
      if (localFrame <= right.frame) {
        final left = keyframes[index - 1];
        final span = right.frame - left.frame;
        if (span <= 0) {
          throw StateError('Keyframes must be strictly increasing.');
        }
        final t = (localFrame - left.frame) / span;
        final amount = _interpolate(left.interpolation, t);
        return left.value + (right.value - left.value) * amount;
      }
    }
    return keyframes.last.value;
  }

  List<String> validate() {
    final errors = <String>[];
    if (id.trim().isEmpty) errors.add('Animation track ID must not be empty.');
    if (propertyPath.trim().isEmpty) {
      errors.add('Animation property path must not be empty.');
    }
    for (var index = 0; index < keyframes.length; index++) {
      final keyframe = keyframes[index];
      if (keyframe.frame < 0) {
        errors.add('Keyframe positions must be non-negative.');
      }
      if (!keyframe.value.isFinite) {
        errors.add('Keyframe values must be finite.');
      }
      if (index > 0 && keyframe.frame <= keyframes[index - 1].frame) {
        errors.add('Keyframes must be strictly ordered with unique frames.');
      }
    }
    return errors;
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'propertyPath': propertyPath,
        'enabled': enabled,
        'keyframes': keyframes.map((keyframe) => keyframe.toJson()).toList(),
      };

  factory AnimationKeyframeTrack.fromJson(Map<String, dynamic> json) =>
      AnimationKeyframeTrack(
        id: _readString(json, 'id'),
        propertyPath: _readString(json, 'propertyPath'),
        enabled: json['enabled'] as bool? ?? true,
        keyframes: (json['keyframes'] as List<dynamic>? ?? const [])
            .map((value) => ScalarKeyframe.fromJson(
                  Map<String, dynamic>.from(value as Map),
                ))
            .toList(),
      );
}

enum EffectNodeKind { source, colorAdjust, blur, opacity, blend, output }

/// Declarative effect data only. Runtime code and platform resources do not
/// belong in project serialization.
class EffectGraphNode {
  const EffectGraphNode({
    required this.id,
    required this.kind,
    this.inputs = const [],
    this.parameters = const {},
  });

  final String id;
  final EffectNodeKind kind;
  final List<String> inputs;
  final Map<String, double> parameters;

  Map<String, Object?> toJson() => {
        'id': id,
        'kind': kind.name,
        'inputs': inputs,
        'parameters': parameters,
      };

  factory EffectGraphNode.fromJson(Map<String, dynamic> json) {
    final rawParameters = Map<String, dynamic>.from(
      json['parameters'] as Map? ?? const {},
    );
    final parameters = <String, double>{};
    for (final entry in rawParameters.entries) {
      final value = entry.value;
      if (value is! num || !value.isFinite) {
        throw FormatException(
          'Effect parameter "${entry.key}" must be a finite number.',
        );
      }
      parameters[entry.key] = value.toDouble();
    }

    final rawInputs = json['inputs'] as List<dynamic>? ?? const [];
    if (rawInputs.any((value) => value is! String)) {
      throw const FormatException('Effect node inputs must be string IDs.');
    }

    return EffectGraphNode(
      id: _readString(json, 'id'),
      kind: _readEnum(EffectNodeKind.values, json['kind']),
      inputs: rawInputs.cast<String>(),
      parameters: parameters,
    );
  }
}

/// Immutable directed acyclic graph for a clip's effect stack.
class EffectGraph {
  const EffectGraph({
    this.nodes = const [],
    this.outputNodeId,
  });

  final List<EffectGraphNode> nodes;
  final String? outputNodeId;

  Map<String, Object?> toJson() => {
        'nodes': nodes.map((node) => node.toJson()).toList(),
        'outputNodeId': outputNodeId,
      };

  factory EffectGraph.fromJson(Map<String, dynamic> json) => EffectGraph(
        nodes: (json['nodes'] as List<dynamic>? ?? const [])
            .map((value) => EffectGraphNode.fromJson(
                  Map<String, dynamic>.from(value as Map),
                ))
            .toList(),
        outputNodeId: json['outputNodeId'] as String?,
      );

  List<String> validate() {
    final errors = <String>[];
    if (nodes.isEmpty) {
      if (outputNodeId != null) {
        errors.add('An empty effect graph cannot reference an output node.');
      }
      return errors;
    }

    final byId = <String, EffectGraphNode>{};
    for (final node in nodes) {
      if (node.id.trim().isEmpty || byId.containsKey(node.id)) {
        errors.add('Effect node IDs must be non-empty and unique.');
        continue;
      }
      byId[node.id] = node;
      if (node.parameters.entries.any(
        (entry) => entry.key.trim().isEmpty || !entry.value.isFinite,
      )) {
        errors.add('Effect node parameters must have names and finite values.');
      }
      if (node.inputs.toSet().length != node.inputs.length) {
        errors.add('Effect node inputs must not contain duplicate IDs.');
      }

      final expectedInputCount = switch (node.kind) {
        EffectNodeKind.source => 0,
        EffectNodeKind.output => 1,
        EffectNodeKind.blend => -1,
        _ => 1,
      };
      if (expectedInputCount >= 0 &&
          node.inputs.length != expectedInputCount) {
        errors.add(
          'Effect node "${node.id}" has an invalid number of inputs.',
        );
      }
      if (node.kind == EffectNodeKind.blend && node.inputs.length < 2) {
        errors.add('Blend nodes require at least two inputs.');
      }
    }

    for (final node in nodes) {
      for (final inputId in node.inputs) {
        if (!byId.containsKey(inputId)) {
          errors.add(
            'Effect node "${node.id}" references missing input "$inputId".',
          );
        }
      }
    }

    if (outputNodeId == null || outputNodeId!.trim().isEmpty) {
      errors.add('A non-empty effect graph must select an output node.');
    } else {
      final output = byId[outputNodeId];
      if (output == null) {
        errors.add('Effect graph output references a missing node.');
      } else if (output.kind != EffectNodeKind.output) {
        errors.add('Effect graph output must reference an output node.');
      }
    }

    final outputNodes =
        nodes.where((node) => node.kind == EffectNodeKind.output).toList();
    if (outputNodes.length > 1) {
      errors.add('An effect graph may contain only one output node.');
    } else if (outputNodes.length == 1 &&
        outputNodeId != outputNodes.single.id) {
      errors.add('The selected output ID must match the graph output node.');
    }

    if (byId.length == nodes.length &&
        nodes.every((node) => node.inputs.every(byId.containsKey))) {
      final visiting = <String>{};
      final visited = <String>{};

      bool visit(String id) {
        if (visiting.contains(id)) return false;
        if (visited.contains(id)) return true;
        visiting.add(id);
        for (final dependency in byId[id]!.inputs) {
          if (!visit(dependency)) return false;
        }
        visiting.remove(id);
        visited.add(id);
        return true;
      }

      for (final node in nodes) {
        if (!visit(node.id)) {
          errors.add('Effect graph must be acyclic.');
          break;
        }
      }
    }
    return errors;
  }

  /// Returns a deterministic upstream-to-downstream evaluation order.
  List<EffectGraphNode> topologicalOrder() {
    final errors = validate();
    if (errors.isNotEmpty) throw StateError(errors.join(' '));
    if (nodes.isEmpty) return const [];

    final byId = {for (final node in nodes) node.id: node};
    final inDegree = {for (final node in nodes) node.id: node.inputs.length};
    final outgoing = <String, List<String>>{
      for (final node in nodes) node.id: <String>[],
    };
    for (final node in nodes) {
      for (final inputId in node.inputs) {
        outgoing[inputId]!.add(node.id);
      }
    }

    final ready = <String>[
      for (final node in nodes)
        if (inDegree[node.id] == 0) node.id,
    ];
    final ordered = <EffectGraphNode>[];
    for (var index = 0; index < ready.length; index++) {
      final id = ready[index];
      ordered.add(byId[id]!);
      for (final downstreamId in outgoing[id]!) {
        final remaining = inDegree[downstreamId]! - 1;
        inDegree[downstreamId] = remaining;
        if (remaining == 0) ready.add(downstreamId);
      }
    }
    if (ordered.length != nodes.length) {
      throw StateError('Effect graph must be acyclic.');
    }
    return List.unmodifiable(ordered);
  }
}

double _interpolate(KeyframeInterpolation interpolation, double t) {
  return switch (interpolation) {
    KeyframeInterpolation.hold => 0,
    KeyframeInterpolation.linear => t,
    KeyframeInterpolation.easeIn => t * t,
    KeyframeInterpolation.easeOut => 1 - (1 - t) * (1 - t),
    KeyframeInterpolation.easeInOut =>
      t < 0.5 ? 2 * t * t : 1 - _square(-2 * t + 2) / 2,
  };
}

double _square(double value) => value * value;

int _readInt(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! int) throw FormatException('Expected integer field: $key');
  return value;
}

double _readDouble(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! num || !value.isFinite) {
    throw FormatException('Expected finite numeric field: $key');
  }
  return value.toDouble();
}

String _readString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! String || value.isEmpty) {
    throw FormatException('Expected non-empty string field: $key');
  }
  return value;
}

T _readEnum<T extends Enum>(List<T> values, Object? raw) {
  for (final value in values) {
    if (value.name == raw) return value;
  }
  throw FormatException('Unknown enum value: $raw');
}
