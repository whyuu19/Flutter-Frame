import 'dart:convert';
import 'dart:io';

import '../domain/content_bundle_model.dart';

class ContentBundleRepository {
  ContentBundleRepository({required this.directory});
  final Directory directory;

  Future<List<ContentBundleManifest>> listInstalled() async {
    if (!await directory.exists()) return const [];
    final values = <ContentBundleManifest>[];
    await for (final item in directory.list()) {
      if (item is! File || !item.path.endsWith('.json')) continue;
      try {
        final decoded = jsonDecode(await item.readAsString());
        final bundle = ContentBundleManifest.fromJson(Map<String, dynamic>.from(decoded as Map));
        if (bundle.validate().isEmpty) values.add(bundle);
      } catch (_) {
        // Ignore incomplete staging/corrupt manifests; reinstall can recover.
      }
    }
    final ids = values.map((e) => e.id).toSet();
    return values.where((e) => e.validate(installedIds: ids).isEmpty).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
  }

  Future<void> install(ContentBundleManifest bundle) async {
    final current = await listInstalled();
    final ids = current.map((e) => e.id).toSet();
    final errors = bundle.validate(installedIds: ids);
    if (bundle.minProjectSchema > 7 || bundle.maxProjectSchema < 7) {
      throw StateError('Bundle tidak kompatibel dengan schema project ini.');
    }
    if (errors.isNotEmpty) throw FormatException(errors.join(' '));
    if (!ids.contains(bundle.id) &&
        current.fold<int>(0, (sum, item) => sum + item.estimatedBytes) + bundle.estimatedBytes > 25 * 1024 * 1024) {
      throw StateError('Local bundle storage limit (25 MiB) reached.');
    }
    await directory.create(recursive: true);
    final target = File('${directory.path}/${bundle.id}.json');
    final temp = File('${target.path}.staging');
    final backup = File('${target.path}.backup');
    await temp.writeAsString(jsonEncode(bundle.toJson()), flush: true);
    final verified = ContentBundleManifest.fromJson(
      Map<String, dynamic>.from(jsonDecode(await temp.readAsString()) as Map),
    );
    if (verified.validate().isNotEmpty) {
      await temp.delete();
      throw const FormatException('Bundle integrity verification failed.');
    }
    if (await backup.exists()) await backup.delete();
    if (await target.exists()) await target.rename(backup.path);
    try {
      await temp.rename(target.path);
      if (await backup.exists()) await backup.delete();
    } catch (_) {
      if (!await target.exists() && await backup.exists()) await backup.rename(target.path);
      rethrow;
    }
  }

  Future<void> uninstall(String id) async {
    final values = await listInstalled();
    final dependents = values.where((item) => item.dependencies.contains(id));
    if (dependents.isNotEmpty) throw StateError('Dipakai oleh: ${dependents.map((e) => e.name).join(', ')}');
    final file = File('${directory.path}/$id.json');
    if (!await file.exists()) return;
    final removing = File('${file.path}.removing');
    await file.rename(removing.path);
    try {
      await removing.delete();
    } catch (_) {
      if (!await file.exists() && await removing.exists()) await removing.rename(file.path);
      rethrow;
    }
  }
}
