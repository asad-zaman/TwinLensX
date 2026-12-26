import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../domain/outline_entries.dart';
import '../shared/theme.dart';
import '../shared/toolbar.dart';

/// The search and go-to-line strip.
class FindBar extends StatelessWidget {
  const FindBar(
      {super.key,
      required this.query,
      required this.queryFocus,
      required this.line,
      required this.lineFocus,
      required this.count,
      required this.current,
      required this.onChanged,
      required this.onStep,
      required this.onLine,
      required this.onClose});
  final TextEditingController query, line;
  final FocusNode queryFocus, lineFocus;
  final int count, current;
  final VoidCallback onChanged, onClose;
  final ValueChanged<int> onStep, onLine;

  Widget box(String hint, TextEditingController text, FocusNode focus, double width,
          {ValueChanged<String>? changed, required VoidCallback done}) =>
      SizedBox(
        width: width,
        child: TextField(
          controller: text,
          focusNode: focus,
          style: const TextStyle(fontSize: 13),
          onChanged: changed,
          onEditingComplete: done,
          decoration: InputDecoration(hintText: hint, border: InputBorder.none, isDense: true),
        ),
      );

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): onClose,
          const SingleActivator(LogicalKeyboardKey.enter, shift: true): () => onStep(-1),
        },
        child: Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Glass(
              radius: 20,
              padding: const EdgeInsets.only(left: 14, right: 4),
              child: SizedBox(
                height: Toolbar.height,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.search, size: 17),
                  const SizedBox(width: 8),
                  box('Find in both panes', query, queryFocus, 240, changed: (_) => onChanged(), done: () => onStep(1)),
                  SizedBox(
                      width: 70,
                      child: Text(query.text.isEmpty ? '' : count == 0 ? 'None' : '${current + 1} of $count',
                          style: const TextStyle(fontSize: 12))),
                  iconTool(Icons.keyboard_arrow_up, 'Previous match', () => onStep(-1)),
                  iconTool(Icons.keyboard_arrow_down, 'Next match', () => onStep(1)),
                  const SizedBox(width: 12),
                  box('Line number', line, lineFocus, 90, done: () {
                    final number = int.tryParse(line.text.trim());
                    if (number != null) onLine(number);
                  }),
                  iconTool(Icons.close, 'Close find', onClose),
                ]),
              ),
            ),
          ),
        ),
      );
}

class OutlinePanel extends StatelessWidget {
  const OutlinePanel({super.key, required this.title, required this.entries, required this.changedOnly, required this.onToggle, required this.onPick});
  final String title;
  final List<OutlineEntry> entries;
  final bool changedOnly;
  final VoidCallback onToggle;
  final ValueChanged<OutlineEntry> onPick;

  @override
  Widget build(BuildContext context) {
    final shown = [for (final e in entries) if (!changedOnly || e.change != null) e];
    // Indent only while what holds them is listed too.
    final several = entries.where((e) => e.symbol.container).length > 1;
    return Glass(
      solid: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 4),
          child: Text(title, maxLines: 1, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        ),
        InkWell(
          onTap: onToggle,
          child: Semantics(
            checked: changedOnly,
            child: Padding(
              // The box is drawn 2 pixels inside its icon; this puts it under the title.
              padding: const EdgeInsets.fromLTRB(12, 5, 10, 8),
              child: Row(children: [
                Icon(changedOnly ? Icons.check_box : Icons.check_box_outline_blank,
                    size: 16, color: changedOnly ? Theme.of(context).colorScheme.primary : faintInk(context)),
                const SizedBox(width: 6),
                const Text('Changed only', style: TextStyle(fontSize: 12)),
              ]),
            ),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: shown.isEmpty
              ? Center(child: Text(entries.isEmpty ? 'Nothing found' : 'Nothing changed', style: const TextStyle(fontSize: 12)))
              : ListView.builder(
                  primary: false,
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  itemExtent: 38,
                  itemCount: shown.length,
                  itemBuilder: (_, i) {
                    final e = shown[i];
                    return InkWell(
                      onTap: () => onPick(e),
                      child: Tooltip(
                        message: '${e.symbol.kind} ${e.symbol.name}${e.change == null ? '' : ' (${e.change})'}',
                        waitDuration: const Duration(milliseconds: 600),
                        child: Padding(
                          padding: EdgeInsets.only(left: several && e.symbol.nested ? 28 : 14, right: 10),
                          child: Row(children: [
                            changeMark(context, e.change == 'new' ? 'added' : e.change),
                            Expanded(
                              child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(e.symbol.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                                    Text('${e.symbol.kind} · line ${e.symbol.line + 1}',
                                        maxLines: 1, style: TextStyle(fontSize: 11, color: faintInk(context))),
                                  ]),
                            ),
                          ]),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}
