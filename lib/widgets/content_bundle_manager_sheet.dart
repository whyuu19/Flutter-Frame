import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide Text;

import '../l10n/indonesian_text.dart';

import '../data/content_bundle_repository.dart';
import '../domain/content_bundle_model.dart';

class ContentBundleManagerSheet extends StatefulWidget {
  const ContentBundleManagerSheet({super.key, required this.repository});
  final ContentBundleRepository repository;
  @override
  State<ContentBundleManagerSheet> createState() => _ContentBundleManagerSheetState();
}

class _ContentBundleManagerSheetState extends State<ContentBundleManagerSheet> {
  List<ContentBundleManifest> _installed = const [];
  final List<ContentBundleManifest> _imports = [];
  bool _loading = true;
  String? _message;

  @override
  void initState() { super.initState(); _refresh(); }

  Future<void> _refresh() async {
    try {
      final values = await widget.repository.listInstalled();
      if (mounted) setState(() { _installed = values; _loading = false; });
    } catch (error) {
      if (mounted) setState(() { _message = error.toString(); _loading = false; });
    }
  }

  Future<void> _install(ContentBundleManifest item) async {
    setState(() => _loading = true);
    try {
      await widget.repository.install(item);
      await _refresh();
      if (mounted) setState(() => _message = '${item.name} installed for offline use.');
    } catch (error) {
      if (mounted) setState(() { _loading = false; _message = error.toString(); });
    }
  }

  Future<void> _uninstall(ContentBundleManifest item) async {
    setState(() => _loading = true);
    try {
      await widget.repository.uninstall(item.id);
      await _refresh();
      if (mounted) setState(() => _message = '${item.name} removed.');
    } catch (error) {
      if (mounted) setState(() { _loading = false; _message = error.toString(); });
    }
  }

  Future<void> _import() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['json'],
      );
      if (file == null) return;
      final source = utf8.decode(await file.readAsBytes());
      final decoded = jsonDecode(source);
      final manifest = ContentBundleManifest.fromJson(Map<String, dynamic>.from(decoded as Map));
      final errors = manifest.validate(installedIds: _installed.map((e) => e.id).toSet());
      if (errors.isNotEmpty) throw FormatException(errors.join(' '));
      setState(() {
        _imports.removeWhere((e) => e.id == manifest.id);
        _imports.add(manifest);
        _message = 'Manifest preview loaded. Review its details before install.';
      });
    } catch (error) {
      if (mounted) setState(() => _message = error.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = [...ContentBundleManifest.builtIns, ..._imports];
    final installedIds = _installed.map((e) => e.id).toSet();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * .82,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Expanded(child: Text('CONTENT BUNDLE MANAGER',
                style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.1))),
              IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
            ]),
            const Text('Effects • Animations • Transitions • Filters • Text • Shapes • Overlays',
              style: TextStyle(color: Colors.white54, fontSize: 10)),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: OutlinedButton.icon(
                onPressed: _loading ? null : _import,
                icon: const Icon(Icons.file_open_outlined),
                label: const Text('Preview JSON manifest'),
              )),
              IconButton(onPressed: _loading ? null : _refresh, icon: const Icon(Icons.refresh)),
            ]),
            if (_message != null) Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Text(_message!, style: const TextStyle(color: Colors.white70, fontSize: 11)),
            ),
            if (_loading) const LinearProgressIndicator(minHeight: 2),
            const SizedBox(height: 8),
            Expanded(child: ListView(children: [
              const Text('AVAILABLE BUNDLES', style: TextStyle(
                color: Color(0xFFC58AFF), fontSize: 10, fontWeight: FontWeight.w800)),
              for (final item in items)
                Card(
                  color: const Color(0xFF252331),
                  child: ExpansionTile(
                    key: PageStorageKey('bundle-${item.id}'),
                    leading: Icon(_icon(item.family), color: const Color(0xFFC58AFF)),
                    title: Text(item.name, translate: false, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text('${item.family.name} • v${item.version} • ${(item.estimatedBytes / 1024).toStringAsFixed(1)} KB',
                      style: const TextStyle(color: Colors.white54, fontSize: 10)),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    children: [
                      Align(alignment: Alignment.centerLeft, child: Text(item.description, translate: false,
                        style: const TextStyle(color: Colors.white70, fontSize: 12))),
                      const SizedBox(height: 5),
                      Align(alignment: Alignment.centerLeft, child: Text(
                        'License: ${item.license} • Schema ${item.minProjectSchema}–${item.maxProjectSchema}',
                        style: const TextStyle(color: Colors.white38, fontSize: 10))),
                      const SizedBox(height: 5),
                      Align(alignment: Alignment.centerLeft, child: Text(
                        'Manifest data: ${jsonEncode(item.data)}',
                        style: const TextStyle(color: Colors.white54, fontSize: 10))),
                      Row(children: [
                        Expanded(child: Text(installedIds.contains(item.id) ? 'INSTALLED' : 'AVAILABLE',
                          style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: Colors.white54))),
                        if (installedIds.contains(item.id))
                          TextButton(onPressed: _loading ? null : () => _uninstall(item), child: const Text('Uninstall'))
                        else
                          FilledButton.tonal(onPressed: _loading ? null : () => _install(item), child: const Text('Install offline')),
                      ]),
                    ],
                  ),
                ),
            ])),
            Text('${_installed.length} installed • offline app-private storage • declarative payloads only',
              style: const TextStyle(color: Colors.white38, fontSize: 10)),
          ]),
        ),
      ),
    );
  }

  IconData _icon(ContentBundleFamily family) => switch (family) {
    ContentBundleFamily.effects => Icons.auto_awesome,
    ContentBundleFamily.animations => Icons.animation,
    ContentBundleFamily.transitions => Icons.compare_arrows,
    ContentBundleFamily.filters => Icons.tune,
    ContentBundleFamily.textStyles => Icons.text_fields,
    ContentBundleFamily.shapes => Icons.category,
    ContentBundleFamily.overlays => Icons.layers,
  };
}
