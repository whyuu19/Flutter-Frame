import 'dart:convert';
import 'dart:io';

import '../domain/clip_attribute_model.dart';

class ClipPresetRepository {
  ClipPresetRepository({required this.directory});
  final Directory directory;
  File get _file => File('${directory.path}/clip-presets.json');

  Future<List<ClipPreset>> load() async {
    if (!await _file.exists()) return const [];
    final value = jsonDecode(await _file.readAsString());
    if (value is! List) throw const FormatException('Preset library is invalid.');
    final presets = value.map((e) =>
      ClipPreset.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    presets.sort((a, b) {
      if (a.favorite != b.favorite) return a.favorite ? -1 : 1;
      return b.lastUsedAtMs.compareTo(a.lastUsedAtMs);
    });
    return presets;
  }

  Future<ClipPreset> save(String name, ClipAttributeSnapshot snapshot) async {
    final clean = name.trim();
    if (clean.isEmpty || clean.length > 48) throw ArgumentError('Nama preset harus 1–48 karakter.');
    final values = [...await load()];
    final now = DateTime.now().millisecondsSinceEpoch;
    final preset = ClipPreset(
      id: 'preset_${now}_${values.length}', name: clean,
      snapshot: snapshot, createdAtMs: now,
    );
    values.add(preset);
    await _write(values);
    return preset;
  }

  Future<void> setFavorite(String id, bool value) async {
    final presets = (await load()).map((p) =>
      p.id == id ? p.copyWith(favorite: value) : p).toList();
    await _write(presets);
  }

  Future<void> markRecent(String id) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final presets = (await load()).map((p) =>
      p.id == id ? p.copyWith(lastUsedAtMs: now) : p).toList();
    await _write(presets);
  }

  Future<void> delete(String id) async {
    final presets = (await load()).where((p) => p.id != id).toList();
    await _write(presets);
  }

  Future<void> _write(List<ClipPreset> presets) async {
    await directory.create(recursive: true);
    final temp = File('${_file.path}.tmp');
    final backup = File('${_file.path}.bak');
    await temp.writeAsString(jsonEncode(presets.map((p) => p.toJson()).toList()), flush: true);
    if (await backup.exists()) await backup.delete();
    if (await _file.exists()) await _file.rename(backup.path);
    try {
      await temp.rename(_file.path);
      if (await backup.exists()) await backup.delete();
    } catch (_) {
      if (!await _file.exists() && await backup.exists()) await backup.rename(_file.path);
      rethrow;
    }
  }
}
