import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A screen holding edits that must not be lost silently.
abstract interface class Editor {
  String get name;
  bool get dirty;
  bool get mounted;
  BuildContext get context;
  Future<bool> save();
}

/// The editors on screen, oldest first, so that whoever closes something can ask them.
final editorsProvider = Provider((_) => Editors());

class Editors {
  final _open = <Editor>[];
  List<Editor> get all => [..._open];
  void add(Editor editor) => _open.add(editor);
  void remove(Editor editor) => _open.remove(editor);

  Iterable<Editor> _below(BuildContext context) => all.where((e) => e.mounted && _isBelow(e.context, context));

  bool anyDirty(BuildContext context) => _below(context).any((e) => e.dirty);

  /// Asks about unsaved edits below [context], the newest first. False when the user wants to stay.
  Future<bool> mayLeave(BuildContext context) async {
    for (final editor in _below(context).toList().reversed) {
      if (!await confirmDiscard(context, editor) || !context.mounted) return false;
    }
    return true;
  }

  static bool _isBelow(BuildContext inner, BuildContext outer) {
    var found = false;
    inner.visitAncestorElements((e) => !(found = identical(e, outer)));
    return found;
  }
}

/// Returns false if the user wants to stay.
Future<bool> confirmDiscard(BuildContext context, Editor editor) async {
  if (!editor.dirty) return true;
  final answer = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(content: Text('Save changes to ${editor.name}?'), actions: [
            TextButton(onPressed: () => Navigator.pop(c, 'discard'), child: const Text("Don't Save")),
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(c, 'save'), child: const Text('Save')),
          ]));
  if (answer == 'discard') return true;
  return answer == 'save' && await editor.save() && !editor.dirty;
}
