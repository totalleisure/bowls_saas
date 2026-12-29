import 'package:flutter/material.dart';

/// Owns its input until the dialog's closing animation has finished.
class ExternalPreselectNameDialog extends StatefulWidget {
  const ExternalPreselectNameDialog({
    super.key,
    required this.title,
    required this.roleLabel,
    required this.initialName,
    required this.canClear,
  });

  final String title;
  final String roleLabel;
  final String initialName;
  final bool canClear;

  @override
  State<ExternalPreselectNameDialog> createState() =>
      _ExternalPreselectNameDialogState();
}

class _ExternalPreselectNameDialogState
    extends State<ExternalPreselectNameDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: _controller,
      autofocus: true,
      textCapitalization: TextCapitalization.words,
      decoration: InputDecoration(
        labelText: '${widget.roleLabel} name',
        hintText: 'Enter an external ${widget.roleLabel.toLowerCase()} name',
        border: const OutlineInputBorder(),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      if (widget.canClear)
        TextButton(
          onPressed: () => Navigator.pop(context, ''),
          child: const Text('Clear'),
        ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _controller.text.trim()),
        child: const Text('Use name'),
      ),
    ],
  );
}
