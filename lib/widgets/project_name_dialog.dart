import 'package:flutter/material.dart' hide Text;

import '../l10n/indonesian_text.dart';

/// A shared project-name dialog with an explicitly managed input focus.
///
/// Requesting focus after the dialog's first layout avoids racing the route's
/// autofocus traversal against the Android window/IME transition.
Future<String?> showProjectNameDialog({
  required BuildContext context,
  required String title,
  String label = 'Nama proyek',
  String hintText = 'Beri nama untuk ide berikutnya',
  String initialValue = '',
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _ProjectNameDialog(
      title: title,
      label: label,
      hintText: hintText,
      initialValue: initialValue,
    ),
  );
}

class _ProjectNameDialog extends StatefulWidget {
  const _ProjectNameDialog({
    required this.title,
    required this.label,
    required this.hintText,
    required this.initialValue,
  });

  final String title;
  final String label;
  final String hintText;
  final String initialValue;

  @override
  State<_ProjectNameDialog> createState() => _ProjectNameDialogState();
}

class _ProjectNameDialogState extends State<_ProjectNameDialog> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
    _focusNode = FocusNode(debugLabel: 'project-name-input');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _focusNode.canRequestFocus) {
        _focusNode.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    if (name.isNotEmpty) Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        focusNode: _focusNode,
        autofocus: false,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(
          labelText: translateUiText(widget.label),
          hintText: widget.hintText.isEmpty ? null : translateUiText(widget.hintText),
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Create'),
        ),
      ],
    );
  }
}
