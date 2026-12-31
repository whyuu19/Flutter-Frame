import 'package:flutter/material.dart' hide Text;

import '../l10n/indonesian_text.dart';

import '../data/clip_preset_repository.dart';
import '../domain/clip_attribute_model.dart';
import '../domain/project_model.dart';

class ClipPresetLibrarySheet extends StatefulWidget {
  const ClipPresetLibrarySheet({
    super.key, required this.repository, required this.currentKind,
    required this.currentSnapshot,
  });
  final ClipPresetRepository repository;
  final TrackKind currentKind;
  final ClipAttributeSnapshot currentSnapshot;
  @override
  State<ClipPresetLibrarySheet> createState() => _ClipPresetLibrarySheetState();
}

class _ClipPresetLibrarySheetState extends State<ClipPresetLibrarySheet> {
  List<ClipPreset> _items = const [];
  String _filter = 'all';
  bool _loading = true;
  String? _message;

  @override
  void initState() { super.initState(); _refresh(); }

  Future<void> _refresh() async {
    try {
      final values = await widget.repository.load();
      if (mounted) setState(() { _items = values; _loading = false; });
    } catch (error) {
      if (mounted) setState(() { _message = error.toString(); _loading = false; });
    }
  }

  Future<void> _save() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Save clip preset'),
        content: TextField(controller: controller, autofocus: true, maxLength: 48,
          decoration: InputDecoration(labelText: translateUiText('Preset name'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Save')),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.trim().isEmpty) return;
    try {
      await widget.repository.save(name, widget.currentSnapshot);
      await _refresh();
      if (mounted) setState(() => _message = 'Preset saved.');
    } catch (error) {
      if (mounted) setState(() => _message = error.toString());
    }
  }

  Future<void> _apply(ClipPreset item) async {
    if (item.snapshot.kind != widget.currentKind) {
      setState(() => _message = 'Preset only applies to ${item.snapshot.kind.name}.');
      return;
    }
    await widget.repository.markRecent(item.id);
    if (mounted) Navigator.pop(context, item.snapshot);
  }

  @override
  Widget build(BuildContext context) {
    final visible = _items.where((item) {
      if (item.snapshot.kind != widget.currentKind) return false;
      if (_filter == 'favorites') return item.favorite;
      if (_filter == 'recent') return item.lastUsedAtMs > 0;
      return true;
    }).toList();
    if (_filter == 'recent') visible.sort((a,b) => b.lastUsedAtMs.compareTo(a.lastUsedAtMs));
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * .72,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Expanded(child: Text('CLIP PRESET LIBRARY',
                style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.1))),
              IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
            ]),
            Text('Compatible with: ${widget.currentKind.name}',
              style: const TextStyle(color: Colors.white54, fontSize: 11)),
            Wrap(spacing: 7, children: [
              for (final item in const [('all','All'),('favorites','Favorites'),('recent','Recent')])
                ChoiceChip(label: Text(item.$2), selected: _filter == item.$1,
                  onSelected: (_) => setState(() => _filter = item.$1)),
            ]),
            Row(children: [
              Expanded(child: FilledButton.icon(
                onPressed: _loading ? null : _save,
                icon: const Icon(Icons.bookmark_add_outlined),
                label: const Text('Save current attributes'),
              )),
              IconButton(onPressed: _loading ? null : _refresh, icon: const Icon(Icons.refresh)),
            ]),
            if (_message != null) Text(_message!,
              style: const TextStyle(color: Colors.white60, fontSize: 11)),
            if (_loading) const LinearProgressIndicator(minHeight: 2),
            Expanded(child: visible.isEmpty
              ? const Center(child: Text('No compatible presets yet.', style: TextStyle(color: Colors.white54)))
              : ListView.builder(
                  itemCount: visible.length,
                  itemBuilder: (context, index) {
                    final item = visible[index];
                    return Card(
                      color: const Color(0xFF252331),
                      child: ListTile(
                        leading: IconButton(
                          tooltip: item.favorite ? 'Remove favorite' : 'Add favorite',
                          onPressed: () async {
                            await widget.repository.setFavorite(item.id, !item.favorite);
                            await _refresh();
                          },
                          icon: Icon(item.favorite ? Icons.star : Icons.star_border,
                            color: const Color(0xFFFFD166)),
                        ),
                        title: Text(item.name, translate: false),
                        subtitle: Text(item.snapshot.kind.name,
                          style: const TextStyle(color: Colors.white54, fontSize: 10)),
                        trailing: Wrap(children: [
                          IconButton(tooltip: translateUiText('Delete preset'), onPressed: () async {
                            await widget.repository.delete(item.id); await _refresh();
                          }, icon: const Icon(Icons.delete_outline, size: 19)),
                          IconButton(tooltip: translateUiText('Apply preset'), onPressed: () => _apply(item),
                            icon: const Icon(Icons.check_circle_outline, size: 19)),
                        ]),
                        onTap: () => _apply(item),
                      ),
                    );
                  },
                )),
          ]),
        ),
      ),
    );
  }
}
