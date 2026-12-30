import 'dart:convert';

enum ContentBundleFamily { effects, animations, transitions, filters, textStyles, shapes, overlays }

class ContentBundleManifest {
  const ContentBundleManifest({
    required this.id, required this.name, required this.family,
    required this.version, required this.description, required this.license,
    this.minProjectSchema = 1, this.maxProjectSchema = 7,
    this.dependencies = const [], this.data = const {},
    this.assetsBase64 = const {},
  });

  final String id, name, version, description, license;
  final ContentBundleFamily family;
  final int minProjectSchema, maxProjectSchema;
  final List<String> dependencies;
  final Map<String, Object?> data;
  final Map<String, String> assetsBase64;
  int get estimatedBytes => utf8.encode(jsonEncode(toJson())).length;

  Map<String, Object?> toJson() => {
    'format': 'flutter-frame-bundle', 'schemaVersion': 1,
    'id': id, 'name': name, 'family': family.name, 'version': version,
    'description': description, 'license': license,
    'minProjectSchema': minProjectSchema, 'maxProjectSchema': maxProjectSchema,
    'dependencies': dependencies, 'data': data, 'assetsBase64': assetsBase64,
  };

  factory ContentBundleManifest.fromJson(Map<String, dynamic> json) {
    if (json['format'] != 'flutter-frame-bundle' || json['schemaVersion'] != 1) {
      throw const FormatException('Unsupported Flutter Frame bundle manifest.');
    }
    final family = ContentBundleFamily.values.where((e) => e.name == json['family']).firstOrNull;
    if (family == null) throw const FormatException('Unknown bundle family.');
    final assets = Map<String, dynamic>.from(json['assetsBase64'] as Map? ?? const {});
    if (assets.values.any((value) => value is! String)) {
      throw const FormatException('Bundle assets must be base64 strings.');
    }
    return ContentBundleManifest(
      id: json['id'] as String, name: json['name'] as String, family: family,
      version: json['version'] as String, description: json['description'] as String? ?? '',
      license: json['license'] as String? ?? 'Unspecified',
      minProjectSchema: json['minProjectSchema'] as int? ?? 1,
      maxProjectSchema: json['maxProjectSchema'] as int? ?? 7,
      dependencies: (json['dependencies'] as List<dynamic>? ?? const []).cast<String>(),
      data: Map<String, Object?>.from(json['data'] as Map? ?? const {}),
      assetsBase64: assets.cast<String, String>(),
    );
  }

  List<String> validate({Set<String>? installedIds}) {
    final errors = <String>[];
    if (!RegExp(r'^[a-z0-9][a-z0-9._-]{1,63}$').hasMatch(id)) errors.add('Invalid bundle ID.');
    if (name.trim().isEmpty || name.length > 80) errors.add('Invalid bundle name.');
    if (!RegExp(r'^\d+\.\d+\.\d+(?:[-+][a-zA-Z0-9.-]+)?$').hasMatch(version)) errors.add('Invalid bundle version.');
    if (license.trim().isEmpty || description.length > 1000) errors.add('Invalid bundle metadata.');
    if (minProjectSchema < 1 || maxProjectSchema < minProjectSchema) errors.add('Invalid schema range.');
    if (installedIds != null) {
      for (final dependency in dependencies) {
        if (dependency == id || !installedIds.contains(dependency)) {
          errors.add('Missing or circular dependency: $dependency.');
        }
      }
    }
    const blocked = {'script','code','executable','plugin','native','library','command','shell','javascript','dart'};
    bool hasExecutableField(Object? value) {
      if (value is Map) {
        for (final e in value.entries) {
          if (blocked.contains(e.key.toString().toLowerCase()) || hasExecutableField(e.value)) return true;
        }
      } else if (value is List) {
        return value.any(hasExecutableField);
      }
      return false;
    }
    if (hasExecutableField(data)) errors.add('Executable or dynamic payloads are forbidden.');
    var size = 0;
    for (final entry in assetsBase64.entries) {
      final path = entry.key;
      final safe = path.startsWith('assets/') && !path.contains('..') &&
        !path.contains('\\') && !path.startsWith('/') &&
        const ['.png','.jpg','.jpeg','.webp','.json'].any(path.endsWith);
      if (!safe) {
        errors.add('Unsafe or unsupported asset path: $path.');
        continue;
      }
      try { size += base64.decode(entry.value).length; }
      catch (_) { errors.add('Invalid base64 asset: $path.'); }
    }
    if (size > 5 * 1024 * 1024 || estimatedBytes > 6 * 1024 * 1024) errors.add('Bundle package exceeds the size limit.');
    return errors;
  }

  static List<ContentBundleManifest> get builtIns => [
    ContentBundleManifest(id:'starter-effects',name:'Starter Effects',family:ContentBundleFamily.effects,version:'1.0.0',description:'Blur and glow effect definitions.',license:'Flutter Frame sample',data:{'preset':'soft-blur'}),
    ContentBundleManifest(id:'starter-animations',name:'Starter Animations',family:ContentBundleFamily.animations,version:'1.0.0',description:'Simple in, out and loop motion definitions.',license:'Flutter Frame sample',data:{'preset':'fade-in'}),
    ContentBundleManifest(id:'starter-transitions',name:'Starter Transitions',family:ContentBundleFamily.transitions,version:'1.0.0',description:'Basic cut and dissolve transition definitions.',license:'Flutter Frame sample',data:{'preset':'dissolve'}),
    ContentBundleManifest(id:'starter-filters',name:'Starter Filters',family:ContentBundleFamily.filters,version:'1.0.0',description:'Color and tone adjustment definitions.',license:'Flutter Frame sample',data:{'preset':'warm'}),
    ContentBundleManifest(id:'starter-text',name:'Starter Text Styles',family:ContentBundleFamily.textStyles,version:'1.0.0',description:'Reusable typography combinations.',license:'Flutter Frame sample',data:{'preset':'title'}),
    ContentBundleManifest(id:'starter-shapes',name:'Starter Shapes',family:ContentBundleFamily.shapes,version:'1.0.0',description:'Geometry and shape style definitions.',license:'Flutter Frame sample',data:{'preset':'roundedRectangle'}),
    ContentBundleManifest(id:'starter-overlays',name:'Starter Overlays',family:ContentBundleFamily.overlays,version:'1.0.0',description:'Declarative overlay layout templates.',license:'Flutter Frame sample',data:{'preset':'frame'}),
  ];
}
