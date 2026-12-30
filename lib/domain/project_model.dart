import 'dart:convert';

import 'animation_effect_model.dart';

/// Canonical timeline positions are integer frames, never floating-point seconds.
class FrameTime {
  const FrameTime(this.frames) : assert(frames >= 0);
  final int frames;

  Duration toDuration({required int fpsNumerator, int fpsDenominator = 1}) {
    if (fpsNumerator <= 0 || fpsDenominator <= 0) {
      throw ArgumentError('Frame rate must be positive.');
    }
    return Duration(microseconds: frames * fpsDenominator *
        Duration.microsecondsPerSecond ~/ fpsNumerator);
  }

  static FrameTime fromDuration(Duration duration,
      {required int fpsNumerator, int fpsDenominator = 1}) {
    if (duration.isNegative || fpsNumerator <= 0 || fpsDenominator <= 0) {
      throw ArgumentError('Invalid duration or frame rate.');
    }
    return FrameTime(duration.inMicroseconds * fpsNumerator ~/
        (Duration.microsecondsPerSecond * fpsDenominator));
  }
}

enum TrackKind { video, audio, image, text, shape, adjustment }

class TransformData {
  const TransformData({
    this.x = 0, this.y = 0, this.scaleX = 1, this.scaleY = 1,
    this.rotationDegrees = 0, this.opacity = 1,
  }) : assert(opacity >= 0 && opacity <= 1);
  final double x, y, scaleX, scaleY, rotationDegrees, opacity;

  Map<String, Object> toJson() => {
    'x': x, 'y': y, 'scaleX': scaleX, 'scaleY': scaleY,
    'rotationDegrees': rotationDegrees, 'opacity': opacity,
  };

  factory TransformData.fromJson(Map<String, dynamic> j) => TransformData(
    x: _number(j, 'x', 0), y: _number(j, 'y', 0),
    scaleX: _number(j, 'scaleX', 1), scaleY: _number(j, 'scaleY', 1),
    rotationDegrees: _number(j, 'rotationDegrees', 0),
    opacity: _number(j, 'opacity', 1),
  );
}

class AssetReference {
  const AssetReference({
    required this.id,
    required this.uri,
    required this.kind,
    this.displayName,
    this.durationFrames,
    this.durationMilliseconds,
    this.width,
    this.height,
    this.fileSizeBytes,
    this.mimeType,
    this.thumbnailUri,
    this.frameRate,
    this.sampleRate,
    this.audioChannels,
    this.codec,
  });

  final String id, uri;
  final TrackKind kind;
  final String? displayName, mimeType, thumbnailUri, codec;
  final int? durationFrames, durationMilliseconds, width, height;
  final int? fileSizeBytes, sampleRate, audioChannels;
  final double? frameRate;

  Map<String, Object?> toJson() => {
    'id': id,
    'uri': uri,
    'kind': kind.name,
    'displayName': displayName,
    'durationFrames': durationFrames,
    'durationMilliseconds': durationMilliseconds,
    'width': width,
    'height': height,
    'fileSizeBytes': fileSizeBytes,
    'mimeType': mimeType,
    'thumbnailUri': thumbnailUri,
    'frameRate': frameRate,
    'sampleRate': sampleRate,
    'audioChannels': audioChannels,
    'codec': codec,
  };

  factory AssetReference.fromJson(Map<String, dynamic> j) => AssetReference(
    id: _string(j, 'id'),
    uri: _string(j, 'uri'),
    kind: _enumValue(TrackKind.values, j['kind']),
    displayName: j['displayName'] as String?,
    durationFrames: j['durationFrames'] as int?,
    durationMilliseconds: j['durationMilliseconds'] as int?,
    width: j['width'] as int?,
    height: j['height'] as int?,
    fileSizeBytes: j['fileSizeBytes'] as int?,
    mimeType: j['mimeType'] as String?,
    thumbnailUri: j['thumbnailUri'] as String?,
    frameRate: _optionalNumber(j, 'frameRate'),
    sampleRate: j['sampleRate'] as int?,
    audioChannels: j['audioChannels'] as int?,
    codec: j['codec'] as String?,
  );
}

class TimelineClip {
  const TimelineClip({required this.id, required this.startFrame,
    required this.durationFrames, this.assetId, this.sourceInFrame = 0,
    this.transform = const TransformData(), this.text,
    this.fontFamily = 'sans-serif', this.fontSize = 28,
    this.fontWeight = 800, this.textColor = 0xFFFFFFFF,
    this.textAlign = 'center', this.letterSpacing = 0,
    this.isItalic = false, this.effects = const [],
    this.animationTracks = const [], this.effectGraph = const EffectGraph(),
    this.shapeType = 'roundedRectangle',
    this.shapeFillColor = 0xFF8B7CFF,
    this.shapeStrokeColor = 0xFFFFFFFF,
    this.shapeStrokeWidth = 0,
    this.shapeCornerRadius = 14,
    this.visible = true, this.locked = false});
  final String id;
  final int startFrame, durationFrames, sourceInFrame;
  final String? assetId;
  final String? text;
  /// Platform-safe typography tokens persisted with the canonical clip.
  final String fontFamily, textAlign;
  final double fontSize, letterSpacing;
  final int fontWeight, textColor;
  final bool isItalic;
  final TransformData transform;
  /// Legacy effect payloads remain readable while existing projects migrate.
  final List<Map<String, Object?>> effects;
  final List<AnimationKeyframeTrack> animationTracks;
  final EffectGraph effectGraph;
  /// Persisted declarative Shape presentation.
  final String shapeType;
  final int shapeFillColor, shapeStrokeColor;
  final double shapeStrokeWidth, shapeCornerRadius;
  final bool visible;
  final bool locked;
  int get endFrame => startFrame + durationFrames;

  /// Evaluates enabled clip-local animation tracks at a timeline frame.
  Map<String, double> evaluateAnimatedValuesAt(int timelineFrame) {
    final localFrame = timelineFrame - startFrame;
    if (localFrame < 0 || localFrame >= durationFrames) return const {};
    final values = <String, double>{};
    for (final track in animationTracks) {
      final value = track.evaluateAt(localFrame);
      if (value != null) values[track.propertyPath] = value;
    }
    return Map.unmodifiable(values);
  }

  /// Resolves animated scalar properties on top of the saved base transform.
  /// Timeline, Preview, and future export all use this deterministic path.
  TransformData transformAtFrame(int timelineFrame) {
    final values = evaluateAnimatedValuesAt(timelineFrame);
    double value(String path, double fallback) => values[path] ?? fallback;
    return TransformData(
      x: value('transform.x', transform.x),
      y: value('transform.y', transform.y),
      scaleX: value('transform.scaleX', transform.scaleX)
          .clamp(0.25, 4.0).toDouble(),
      scaleY: value('transform.scaleY', transform.scaleY)
          .clamp(0.25, 4.0).toDouble(),
      rotationDegrees: value('transform.rotationDegrees', transform.rotationDegrees),
      opacity: value('transform.opacity', transform.opacity)
          .clamp(0.0, 1.0).toDouble(),
    );
  }

  Map<String, Object?> toJson() => {
    'id': id, 'startFrame': startFrame, 'durationFrames': durationFrames,
    'assetId': assetId, 'sourceInFrame': sourceInFrame, 'text': text,
    'fontFamily': fontFamily, 'fontSize': fontSize,
    'fontWeight': fontWeight, 'textColor': textColor,
    'textAlign': textAlign, 'letterSpacing': letterSpacing,
    'isItalic': isItalic,
    'transform': transform.toJson(), 'effects': effects,
    'animationTracks': animationTracks.map((track) => track.toJson()).toList(),
    'effectGraph': effectGraph.toJson(),
    'shapeType': shapeType,
    'shapeFillColor': shapeFillColor,
    'shapeStrokeColor': shapeStrokeColor,
    'shapeStrokeWidth': shapeStrokeWidth,
    'shapeCornerRadius': shapeCornerRadius,
    'visible': visible,
    'locked': locked,
  };

  factory TimelineClip.fromJson(Map<String, dynamic> j) => TimelineClip(
    id: _string(j, 'id'), startFrame: _integer(j, 'startFrame'),
    durationFrames: _integer(j, 'durationFrames'),
    assetId: j['assetId'] as String?,
    sourceInFrame: _integer(j, 'sourceInFrame', fallback: 0),
    text: j['text'] as String?,
    fontFamily: j['fontFamily'] as String? ?? 'sans-serif',
    fontSize: _number(j, 'fontSize', 28),
    fontWeight: _integer(j, 'fontWeight', fallback: 800),
    textColor: _integer(j, 'textColor', fallback: 0xFFFFFFFF),
    textAlign: j['textAlign'] as String? ?? 'center',
    letterSpacing: _number(j, 'letterSpacing', 0),
    isItalic: j['isItalic'] as bool? ?? false,
    transform: TransformData.fromJson(Map<String, dynamic>.from(
      j['transform'] as Map? ?? const {})),
    effects: (j['effects'] as List<dynamic>? ?? const [])
      .map((e) => Map<String, Object?>.from(e as Map)).toList(),
    animationTracks: (j['animationTracks'] as List<dynamic>? ?? const [])
      .map((value) => AnimationKeyframeTrack.fromJson(
        Map<String, dynamic>.from(value as Map),
      )).toList(),
    effectGraph: EffectGraph.fromJson(Map<String, dynamic>.from(
      j['effectGraph'] as Map? ?? const {},
    )),
    shapeType: j['shapeType'] as String? ?? 'roundedRectangle',
    shapeFillColor: _integer(j, 'shapeFillColor', fallback: 0xFF8B7CFF),
    shapeStrokeColor: _integer(j, 'shapeStrokeColor', fallback: 0xFFFFFFFF),
    shapeStrokeWidth: _number(j, 'shapeStrokeWidth', 0),
    shapeCornerRadius: _number(j, 'shapeCornerRadius', 14),
    visible: j['visible'] as bool? ?? true,
    locked: j['locked'] as bool? ?? false,
  );
}

class TimelineTransition {
  const TimelineTransition({
    required this.id,
    required this.fromClipId,
    required this.toClipId,
    required this.durationFrames,
    this.preset = 'Dissolve',
  });

  final String id;
  final String fromClipId;
  final String toClipId;
  final int durationFrames;
  final String preset;

  Map<String, Object?> toJson() => {
        'id': id,
        'fromClipId': fromClipId,
        'toClipId': toClipId,
        'durationFrames': durationFrames,
        'preset': preset,
      };

  factory TimelineTransition.fromJson(Map<String, dynamic> json) =>
      TimelineTransition(
        id: _string(json, 'id'),
        fromClipId: _string(json, 'fromClipId'),
        toClipId: _string(json, 'toClipId'),
        durationFrames: _integer(json, 'durationFrames'),
        preset: json['preset'] as String? ?? 'Dissolve',
      );
}

class TimelineTrack {
  const TimelineTrack({
    required this.id,
    required this.name,
    required this.kind,
    this.visible = true,
    this.muted = false,
    this.locked = false,
    this.isPrimaryVideo = false,
    this.clips = const [],
    this.transitions = const [],
  });

  final String id;
  final String name;
  final TrackKind kind;
  final bool visible;
  final bool muted;
  final bool locked;
  final bool isPrimaryVideo;
  final List<TimelineClip> clips;
  final List<TimelineTransition> transitions;

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'kind': kind.name,
        'visible': visible,
        'muted': muted,
        'locked': locked,
        'isPrimaryVideo': isPrimaryVideo,
        'clips': clips.map((clip) => clip.toJson()).toList(),
        'transitions': transitions.map((transition) => transition.toJson()).toList(),
      };

  factory TimelineTrack.fromJson(Map<String, dynamic> json) => TimelineTrack(
        id: _string(json, 'id'),
        name: _string(json, 'name'),
        kind: _enumValue(TrackKind.values, json['kind']),
        visible: json['visible'] as bool? ?? true,
        muted: json['muted'] as bool? ?? false,
        locked: json['locked'] as bool? ?? false,
        isPrimaryVideo: json['isPrimaryVideo'] as bool? ?? false,
        clips: (json['clips'] as List<dynamic>? ?? const [])
            .map((clip) => TimelineClip.fromJson(
                  Map<String, dynamic>.from(clip as Map),
                ))
            .toList(),
        transitions: (json['transitions'] as List<dynamic>? ?? const [])
            .map((transition) => TimelineTransition.fromJson(
                  Map<String, dynamic>.from(transition as Map),
                ))
            .toList(),
      );
}

class EditorProject {
  const EditorProject({required this.id, required this.name, required this.width,
    required this.height, required this.frameRateNumerator,
    this.frameRateDenominator = 1, required this.durationFrames,
    this.schemaVersion = currentSchemaVersion, this.tracks = const [],
    this.assets = const [], this.visualStackOrder = const []});
  static const currentSchemaVersion = 7;

  final String id, name;
  final int width, height, frameRateNumerator, frameRateDenominator;
  final int durationFrames, schemaVersion;
  final List<TimelineTrack> tracks;
  final List<AssetReference> assets;
  /// Back-to-front order for drawable visual clips; audio/adjustment are excluded.
  final List<String> visualStackOrder;

  /// Resolves missing legacy entries deterministically, keeping Main Video as base.
  List<String> get resolvedVisualStackOrder {
    final visualTracks = tracks.where((track) =>
      track.kind == TrackKind.video || track.kind == TrackKind.image ||
      track.kind == TrackKind.text || track.kind == TrackKind.shape).toList();
    final primary = visualTracks.where((track) =>
      track.kind == TrackKind.video && track.isPrimaryVideo).firstOrNull;
    final legacyPrimary = visualTracks.where((track) =>
      track.kind == TrackKind.video && track.clips.any((clip) => clip.assetId != null)).firstOrNull ??
      visualTracks.where((track) => track.kind == TrackKind.video).firstOrNull;
    final base = primary ?? legacyPrimary;
    final defaults = <String>[
      if (base != null) ...base.clips.map((clip) => clip.id),
      for (final track in visualTracks.where((track) => track.id != base?.id))
        ...track.clips.map((clip) => clip.id),
    ];
    if (visualStackOrder.isEmpty) return List.unmodifiable(defaults);
    final valid = defaults.toSet();
    final resolved = <String>[];
    for (final id in visualStackOrder) {
      if (valid.contains(id) && !resolved.contains(id)) resolved.add(id);
    }
    for (final id in defaults) {
      if (!resolved.contains(id)) resolved.add(id);
    }
    return List.unmodifiable(resolved);
  }

  Map<String, Object?> toJson() => {
    'schemaVersion': schemaVersion, 'id': id, 'name': name,
    'width': width, 'height': height,
    'frameRate': {'numerator': frameRateNumerator,
      'denominator': frameRateDenominator},
    'durationFrames': durationFrames,
    'visualStackOrder': visualStackOrder,
    'tracks': tracks.map((t) => t.toJson()).toList(),
    'assets': assets.map((a) => a.toJson()).toList(),
  };
  String encode() => jsonEncode(toJson());

  factory EditorProject.decode(String source) {
    final value = jsonDecode(source);
    if (value is! Map<String, dynamic>) {
      throw const FormatException('Project root must be a JSON object.');
    }
    return EditorProject.fromJson(value);
  }

  factory EditorProject.fromJson(Map<String, dynamic> j) {
    final version = _integer(j, 'schemaVersion');
    // Schemas v1-v6 remain readable. v4 added animation/effect data, v5 Visual
    // Stack, v6 text typography, and v7 persisted Shape styling. Missing fields
    // use deterministic defaults so existing projects remain readable.
    if (version < 1 || version > currentSchemaVersion) {
      throw FormatException('Unsupported project schema version: $version');
    }
    final rate = Map<String, dynamic>.from(j['frameRate'] as Map);
    return EditorProject(
      schemaVersion: currentSchemaVersion, id: _string(j, 'id'), name: _string(j, 'name'),
      width: _integer(j, 'width'), height: _integer(j, 'height'),
      frameRateNumerator: _integer(rate, 'numerator'),
      frameRateDenominator: _integer(rate, 'denominator'),
      durationFrames: _integer(j, 'durationFrames'),
      visualStackOrder: (j['visualStackOrder'] as List<dynamic>? ?? const []).whereType<String>().toList(),
      tracks: (j['tracks'] as List<dynamic>? ?? const [])
        .map((t) => TimelineTrack.fromJson(Map<String, dynamic>.from(t as Map)))
        .toList(),
      assets: (j['assets'] as List<dynamic>? ?? const [])
        .map((a) => AssetReference.fromJson(Map<String, dynamic>.from(a as Map)))
        .toList(),
    );
  }

  /// Evaluates the composition at an integer frame without mutating the model.
  /// Visual clips are returned back-to-front; nonvisual clips follow in source order.
  List<EvaluatedClip> evaluateAtFrame(int frame) {
    if (frame < 0 || frame >= durationFrames) return const [];
    final active = <EvaluatedClip>[];
    for (final track in tracks) {
      if (!track.visible) continue;
      for (final clip in track.clips) {
        if (clip.visible && frame >= clip.startFrame && frame < clip.endFrame) {
          active.add(EvaluatedClip(
            track: track,
            clip: clip,
            sourceFrame: clip.sourceInFrame + frame - clip.startFrame,
          ));
        }
      }
    }
    final ranks = <String, int>{};
    final order = resolvedVisualStackOrder;
    for (var i = 0; i < order.length; i++) ranks[order[i]] = i;
    final original = <String, int>{};
    for (var i = 0; i < active.length; i++) original[active[i].clip.id] = i;
    active.sort((a, b) {
      final ar = ranks[a.clip.id];
      final br = ranks[b.clip.id];
      if (ar != null && br != null) return ar.compareTo(br);
      if (ar != null) return -1;
      if (br != null) return 1;
      return original[a.clip.id]!.compareTo(original[b.clip.id]!);
    });
    return active;
  }

  /// Checks scalar constraints, IDs, timeline bounds, and asset source ranges.
  List<String> validate() {
    final errors = <String>[];
    final trackIds = <String>{};
    final clipIds = <String>{};
    final assetIds = <String>{};
    if (id.trim().isEmpty) errors.add('Project ID must not be empty.');
    if (name.trim().isEmpty) errors.add('Project name must not be empty.');
    if (width <= 0 || height <= 0) errors.add('Project dimensions must be positive.');
    if (frameRateNumerator <= 0 || frameRateDenominator <= 0) {
      errors.add('Frame rate must be positive.');
    }
    if (durationFrames <= 0) errors.add('Project duration must be positive.');
    if (schemaVersion != currentSchemaVersion) errors.add('Unsupported schema version.');

    for (final asset in assets) {
      if (asset.id.trim().isEmpty || !assetIds.add(asset.id)) {
        errors.add('Asset IDs must be non-empty and unique.');
      }
      if (asset.uri.trim().isEmpty) errors.add('Asset URI must not be empty.');
      if (asset.durationFrames != null && asset.durationFrames! <= 0) {
        errors.add('Asset duration must be positive when provided.');
      }
      if (asset.durationMilliseconds != null &&
          asset.durationMilliseconds! <= 0) {
        errors.add('Asset duration milliseconds must be positive when provided.');
      }
      if (asset.fileSizeBytes != null && asset.fileSizeBytes! < 0) {
        errors.add('Asset file size must not be negative.');
      }
      if (asset.frameRate != null &&
          (!asset.frameRate!.isFinite || asset.frameRate! <= 0)) {
        errors.add('Asset frame rate must be positive when provided.');
      }
      if ((asset.sampleRate != null && asset.sampleRate! <= 0) ||
          (asset.audioChannels != null && asset.audioChannels! <= 0)) {
        errors.add('Audio metadata values must be positive when provided.');
      }
      if ((asset.width != null && asset.width! <= 0) ||
          (asset.height != null && asset.height! <= 0)) {
        errors.add('Asset dimensions must be positive when provided.');
      }
    }

    for (final track in tracks) {
      if (track.id.trim().isEmpty || !trackIds.add(track.id)) {
        errors.add('Track IDs must be non-empty and unique.');
      }
      if (track.name.trim().isEmpty) errors.add('Track name must not be empty.');
      if (track.isPrimaryVideo && track.kind != TrackKind.video) {
        errors.add('Only video tracks can be marked as the primary video.');
      }
      final trackClipIds = track.clips.map((clip) => clip.id).toSet();
      final transitionIds = <String>{};
      for (final transition in track.transitions) {
        if (transition.id.trim().isEmpty ||
            !transitionIds.add(transition.id)) {
          errors.add('Transition IDs must be non-empty and unique per track.');
        }
        if (transition.fromClipId == transition.toClipId ||
            !trackClipIds.contains(transition.fromClipId) ||
            !trackClipIds.contains(transition.toClipId)) {
          errors.add('Transition must reference two clips in its own track.');
        }
        if (transition.durationFrames <= 0) {
          errors.add('Transition duration must be positive.');
        }
      }
      for (final clip in track.clips) {
        if (clip.id.trim().isEmpty || !clipIds.add(clip.id)) {
          errors.add('Clip IDs must be non-empty and unique.');
        }
        if (clip.startFrame < 0 || clip.durationFrames <= 0 || clip.sourceInFrame < 0) {
          errors.add('Clip has invalid timeline or source bounds.');
        }
        if (clip.endFrame > durationFrames) errors.add('Clip exceeds project duration.');
        final asset = assets.where((a) => a.id == clip.assetId).firstOrNull;
        if (clip.assetId != null && asset == null) {
          errors.add('Clip references a missing asset.');
        } else if (asset?.kind != TrackKind.image &&
            asset?.durationFrames != null &&
            clip.sourceInFrame + clip.durationFrames > asset!.durationFrames!) {
          errors.add('Clip source range exceeds asset duration.');
        }
        final animationTrackIds = <String>{};
        for (final animationTrack in clip.animationTracks) {
          if (animationTrack.id.trim().isEmpty ||
              !animationTrackIds.add(animationTrack.id)) {
            errors.add('Animation track IDs must be non-empty and unique per clip.');
          }
          errors.addAll(animationTrack.validate().map(
            (error) => 'Clip ${clip.id}: $error',
          ));
          if (animationTrack.keyframes.any(
            (keyframe) => keyframe.frame >= clip.durationFrames,
          )) {
            errors.add('Clip animation keyframes must stay inside clip duration.');
          }
        }
        errors.addAll(clip.effectGraph.validate().map(
          (error) => 'Clip ${clip.id}: $error',
        ));
        if (track.kind == TrackKind.shape) {
          if (!const {'rectangle', 'roundedRectangle', 'ellipse'}.contains(clip.shapeType)) {
            errors.add('Clip ${clip.id}: unsupported shape type.');
          }
          if (!clip.shapeStrokeWidth.isFinite || !clip.shapeCornerRadius.isFinite ||
              clip.shapeStrokeWidth < 0 || clip.shapeStrokeWidth > 80 ||
              clip.shapeCornerRadius < 0 || clip.shapeCornerRadius > 240) {
            errors.add('Clip ${clip.id}: invalid shape dimensions.');
          }
        }
        final transform = clip.transform;
        final values = [transform.x, transform.y, transform.scaleX,
          transform.scaleY, transform.rotationDegrees, transform.opacity];
        if (values.any((value) => !value.isFinite) ||
            transform.opacity < 0 || transform.opacity > 1) {
          errors.add('Clip transform contains invalid values.');
        }
      }
    }
    final visualIds = tracks.where((track) =>
      track.kind == TrackKind.video || track.kind == TrackKind.image ||
      track.kind == TrackKind.text || track.kind == TrackKind.shape)
      .expand((track) => track.clips.map((clip) => clip.id)).toSet();
    final stackIds = <String>{};
    for (final clipId in visualStackOrder) {
      if (!stackIds.add(clipId)) errors.add('Visual stack IDs must be unique.');
      if (!visualIds.contains(clipId)) errors.add('Visual stack may only reference visual clips.');
    }
    return errors;
  }
}

/// Immutable result of evaluating one clip at a timeline frame.
class EvaluatedClip {
  const EvaluatedClip({required this.track, required this.clip, required this.sourceFrame});
  final TimelineTrack track;
  final TimelineClip clip;
  final int sourceFrame;
}

int _integer(Map<String, dynamic> j, String key, {int? fallback}) {
  final value = j[key] ?? fallback;
  if (value is! int) throw FormatException('Expected integer field: $key');
  return value;
}
double _number(Map<String, dynamic> j, String key, double fallback) {
  final value = j[key] ?? fallback;
  if (value is! num || !value.isFinite) {
    throw FormatException('Expected finite numeric field: $key');
  }
  return value.toDouble();
}
double? _optionalNumber(Map<String, dynamic> j, String key) {
  final value = j[key];
  if (value == null) return null;
  if (value is! num || !value.isFinite) {
    throw FormatException('Expected finite numeric field: $key');
  }
  return value.toDouble();
}
String _string(Map<String, dynamic> j, String key) {
  final value = j[key];
  if (value is! String || value.isEmpty) {
    throw FormatException('Expected non-empty string field: $key');
  }
  return value;
}
T _enumValue<T extends Enum>(List<T> values, Object? raw) {
  for (final value in values) {
    if (value.name == raw) return value;
  }
  throw FormatException('Unknown enum value: $raw');
}
