import 'animation_effect_model.dart';
import 'project_model.dart';

/// Style-only clipboard/preset model. Timing, clip identity, source offsets and
/// asset references are intentionally excluded.
class ClipAttributeSnapshot {
  const ClipAttributeSnapshot({
    required this.kind,
    this.transform = const TransformData(),
    this.fontFamily = 'sans-serif',
    this.fontSize = 28,
    this.fontWeight = 800,
    this.textColor = 0xFFFFFFFF,
    this.textAlign = 'center',
    this.letterSpacing = 0,
    this.isItalic = false,
    this.effects = const [],
    this.effectGraph = const EffectGraph(),
    this.shapeType = 'roundedRectangle',
    this.shapeFillColor = 0xFF8B7CFF,
    this.shapeStrokeColor = 0xFFFFFFFF,
    this.shapeStrokeWidth = 0,
    this.shapeCornerRadius = 14,
  });

  final TrackKind kind;
  final TransformData transform;
  final String fontFamily, textAlign;
  final double fontSize, letterSpacing;
  final int fontWeight, textColor;
  final bool isItalic;
  final List<Map<String, Object?>> effects;
  final EffectGraph effectGraph;
  final String shapeType;
  final int shapeFillColor, shapeStrokeColor;
  final double shapeStrokeWidth, shapeCornerRadius;

  factory ClipAttributeSnapshot.fromClip(TrackKind kind, TimelineClip clip) =>
      ClipAttributeSnapshot(
        kind: kind, transform: clip.transform, fontFamily: clip.fontFamily,
        fontSize: clip.fontSize, fontWeight: clip.fontWeight,
        textColor: clip.textColor, textAlign: clip.textAlign,
        letterSpacing: clip.letterSpacing, isItalic: clip.isItalic,
        effects: clip.effects.map((e) => Map<String, Object?>.from(e)).toList(),
        effectGraph: clip.effectGraph, shapeType: clip.shapeType,
        shapeFillColor: clip.shapeFillColor,
        shapeStrokeColor: clip.shapeStrokeColor,
        shapeStrokeWidth: clip.shapeStrokeWidth,
        shapeCornerRadius: clip.shapeCornerRadius,
      );

  Map<String, Object?> toJson() => {
    'kind': kind.name, 'transform': transform.toJson(),
    'fontFamily': fontFamily, 'fontSize': fontSize,
    'fontWeight': fontWeight, 'textColor': textColor,
    'textAlign': textAlign, 'letterSpacing': letterSpacing,
    'isItalic': isItalic, 'effects': effects,
    'effectGraph': effectGraph.toJson(), 'shapeType': shapeType,
    'shapeFillColor': shapeFillColor, 'shapeStrokeColor': shapeStrokeColor,
    'shapeStrokeWidth': shapeStrokeWidth, 'shapeCornerRadius': shapeCornerRadius,
  };

  factory ClipAttributeSnapshot.fromJson(Map<String, dynamic> json) =>
      ClipAttributeSnapshot(
        kind: TrackKind.values.firstWhere((e) => e.name == json['kind']),
        transform: TransformData.fromJson(
          Map<String, dynamic>.from(json['transform'] as Map? ?? const {}),
        ),
        fontFamily: json['fontFamily'] as String? ?? 'sans-serif',
        fontSize: _readNumber(json, 'fontSize', 28),
        fontWeight: _readInt(json, 'fontWeight', 800),
        textColor: _readInt(json, 'textColor', 0xFFFFFFFF),
        textAlign: json['textAlign'] as String? ?? 'center',
        letterSpacing: _readNumber(json, 'letterSpacing', 0),
        isItalic: json['isItalic'] as bool? ?? false,
        effects: (json['effects'] as List<dynamic>? ?? const [])
            .map((e) => Map<String, Object?>.from(e as Map)).toList(),
        effectGraph: EffectGraph.fromJson(
          Map<String, dynamic>.from(json['effectGraph'] as Map? ?? const {}),
        ),
        shapeType: json['shapeType'] as String? ?? 'roundedRectangle',
        shapeFillColor: _readInt(json, 'shapeFillColor', 0xFF8B7CFF),
        shapeStrokeColor: _readInt(json, 'shapeStrokeColor', 0xFFFFFFFF),
        shapeStrokeWidth: _readNumber(json, 'shapeStrokeWidth', 0),
        shapeCornerRadius: _readNumber(json, 'shapeCornerRadius', 14),
      );
}

class ClipPreset {
  const ClipPreset({
    required this.id, required this.name, required this.snapshot,
    required this.createdAtMs, this.favorite = false, this.lastUsedAtMs = 0,
  });

  final String id, name;
  final ClipAttributeSnapshot snapshot;
  final int createdAtMs;
  final bool favorite;
  final int lastUsedAtMs;

  ClipPreset copyWith({bool? favorite, int? lastUsedAtMs}) => ClipPreset(
    id: id, name: name, snapshot: snapshot, createdAtMs: createdAtMs,
    favorite: favorite ?? this.favorite,
    lastUsedAtMs: lastUsedAtMs ?? this.lastUsedAtMs,
  );

  Map<String, Object?> toJson() => {
    'id': id, 'name': name, 'snapshot': snapshot.toJson(),
    'createdAtMs': createdAtMs, 'favorite': favorite,
    'lastUsedAtMs': lastUsedAtMs,
  };

  factory ClipPreset.fromJson(Map<String, dynamic> json) => ClipPreset(
    id: json['id'] as String, name: json['name'] as String,
    snapshot: ClipAttributeSnapshot.fromJson(
      Map<String, dynamic>.from(json['snapshot'] as Map),
    ),
    createdAtMs: json['createdAtMs'] as int,
    favorite: json['favorite'] as bool? ?? false,
    lastUsedAtMs: json['lastUsedAtMs'] as int? ?? 0,
  );
}

double _readNumber(Map<String, dynamic> j, String key, double fallback) {
  final value = j[key] ?? fallback;
  if (value is! num || !value.isFinite) throw FormatException('Invalid number: $key');
  return value.toDouble();
}
int _readInt(Map<String, dynamic> j, String key, int fallback) {
  final value = j[key] ?? fallback;
  if (value is! int) throw FormatException('Invalid integer: $key');
  return value;
}
