import 'package:material_ui/material_ui.dart';

Future<void> showMessage(BuildContext context, String text) => showDialog(
    context: context,
    builder: (c) => AlertDialog(content: Text(text), actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))
        ]));

Future<bool> confirm(BuildContext context, String text, String action) async =>
    await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(content: Text(text), actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(action)),
            ])) ??
    false;
