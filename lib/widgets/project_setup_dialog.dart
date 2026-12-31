import 'package:flutter/material.dart' hide Text;

import '../l10n/indonesian_text.dart';

class ProjectSetupData {
  const ProjectSetupData({
    required this.name,
    required this.width,
    required this.height,
    required this.frameRate,
  });

  final String name;
  final int width;
  final int height;
  final int frameRate;
}

class _ProjectResolution {
  const _ProjectResolution(this.label, this.width, this.height);
  final String label;
  final int width;
  final int height;
}

const _resolutions = <_ProjectResolution>[
  _ProjectResolution('Full HD · Portrait · 9:16', 1080, 1920),
  _ProjectResolution('Full HD · Landscape · 16:9', 1920, 1080),
  _ProjectResolution('Square · 1:1', 1080, 1080),
  _ProjectResolution('HD · Landscape · 16:9', 1280, 720),
  _ProjectResolution('4K · Landscape · 16:9', 3840, 2160),
];
const _frameRates = <int>[24, 25, 30, 50, 60];

Future<ProjectSetupData?> showProjectSetupDialog({
  required BuildContext context,
  required String title,
  String initialName = '',
  int initialWidth = 1080,
  int initialHeight = 1920,
  int initialFrameRate = 30,
}) {
  return showDialog<ProjectSetupData>(
    context: context,
    builder: (_) => _ProjectSetupDialog(
      title: title,
      initialName: initialName,
      initialWidth: initialWidth,
      initialHeight: initialHeight,
      initialFrameRate: initialFrameRate,
    ),
  );
}

class _ProjectSetupDialog extends StatefulWidget {
  const _ProjectSetupDialog({
    required this.title,
    required this.initialName,
    required this.initialWidth,
    required this.initialHeight,
    required this.initialFrameRate,
  });

  final String title;
  final String initialName;
  final int initialWidth;
  final int initialHeight;
  final int initialFrameRate;

  @override
  State<_ProjectSetupDialog> createState() => _ProjectSetupDialogState();
}

class _ProjectSetupDialogState extends State<_ProjectSetupDialog> {
  late final TextEditingController _nameController;
  late final FocusNode _focusNode;
  late String _resolutionLabel;
  late int _frameRate;

  _ProjectResolution get _resolution => _resolutions.firstWhere(
        (item) => item.label == _resolutionLabel,
        orElse: () => _resolutions.first,
      );

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName);
    _focusNode = FocusNode(debugLabel: 'project-setup-name');
    final matching = _resolutions.where(
      (item) =>
          item.width == widget.initialWidth &&
          item.height == widget.initialHeight,
    );
    _resolutionLabel =
        matching.isEmpty ? _resolutions.first.label : matching.first.label;
    _frameRate = _frameRates.contains(widget.initialFrameRate)
        ? widget.initialFrameRate
        : 30;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _focusNode.canRequestFocus) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _focusNode.dispose();
    _nameController.dispose();
    super.dispose();
  }

  void _submit() {
    final enteredName = _nameController.text.trim();
    final name = enteredName.isEmpty ? 'Proyek Tanpa Nama' : enteredName;
    Navigator.of(context).pop(
      ProjectSetupData(
        name: name,
        width: _resolution.width,
        height: _resolution.height,
        frameRate: _frameRate,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: const Color(0xFF201C2A),
      insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: const Color(0xFF9C56E8).withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: const Icon(Icons.movie_creation_outlined,
                        color: Color(0xFFD6B2FF)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.title,
                            style: const TextStyle(
                                fontSize: 19, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 3),
                        const Text(
                          'Set up your canvas before the edit begins.',
                          style: TextStyle(color: Colors.white54, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),
              const Text('PROJECT NAME',
                  style: TextStyle(
                      color: Color(0xFFC9A0F5),
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2)),
              const SizedBox(height: 7),
              TextField(
                controller: _nameController,
                focusNode: _focusNode,
                autofocus: false,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  hintText: translateUiText('Name your next edit'),
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: 0.045),
                  prefixIcon: const Icon(Icons.edit_outlined, size: 18),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(13),
                    borderSide: const BorderSide(color: Colors.white12),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(13),
                    borderSide: const BorderSide(color: Colors.white12),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(13),
                    borderSide: const BorderSide(
                        color: Color(0xFFC79BFF), width: 1.3),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              const Text('CANVAS RESOLUTION',
                  style: TextStyle(
                      color: Color(0xFFC9A0F5),
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2)),
              const SizedBox(height: 7),
              DropdownButtonFormField<String>(
                initialValue: _resolutionLabel,
                isExpanded: true,
                decoration: InputDecoration(
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: 0.045),
                  prefixIcon: const Icon(Icons.aspect_ratio_rounded, size: 18),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(13),
                    borderSide: const BorderSide(color: Colors.white12),
                  ),
                ),
                items: _resolutions
                    .map((item) => DropdownMenuItem<String>(
                          value: item.label,
                          child: Text(
                            '${item.label} · ${item.width}×${item.height}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11),
                          ),
                        ))
                    .toList(),
                onChanged: (value) {
                  if (value != null) setState(() => _resolutionLabel = value);
                },
              ),
              const SizedBox(height: 18),
              const Text('FRAME RATE',
                  style: TextStyle(
                      color: Color(0xFFC9A0F5),
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2)),
              const SizedBox(height: 7),
              DropdownButtonFormField<int>(
                initialValue: _frameRate,
                decoration: InputDecoration(
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: 0.045),
                  prefixIcon: const Icon(Icons.speed_rounded, size: 18),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(13),
                    borderSide: const BorderSide(color: Colors.white12),
                  ),
                ),
                items: _frameRates
                    .map((fps) => DropdownMenuItem<int>(
                          value: fps,
                          child: Text('$fps FPS'),
                        ))
                    .toList(),
                onChanged: (value) {
                  if (value != null) setState(() => _frameRate = value);
                },
              ),
              const SizedBox(height: 22),
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      onPressed: _submit,
                      icon: const Icon(Icons.arrow_forward_rounded, size: 17),
                      label: const Text('Create'),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFD3ABFF),
                        foregroundColor: const Color(0xFF261535),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
