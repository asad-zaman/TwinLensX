import 'package:material_ui/material_ui.dart';

import '../../domain/comparison.dart';
import '../../domain/settings.dart';
import '../../domain/text_file.dart';
import '../shared/code_line.dart';
import '../shared/scrollbars.dart';
import '../shared/theme.dart';
import 'start.dart';

/// A side without a file: a box to type or paste text in, with a card over it while empty.
class TypingPane extends StatelessWidget {
  const TypingPane(this.side,
      {super.key, required this.box, required this.boxKey, required this.scroll, required this.code, required this.starting, required this.onTyped, required this.onPick});
  final int side;
  final TextEditingController box;

  /// Keeps the text box, and its cursor, when the start page gives way to the two panes.
  final GlobalKey boxKey;
  final ScrollController scroll;
  final CodeView code;
  final bool starting;
  final void Function(String before, String now) onTyped;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    var before = box.text;
    final content = Stack(children: [
      // Around the box instead of in it, so that the bar reaches the edges of the pane.
      Positioned.fill(
        child: BentScrollbar(
          controller: scroll,
          child: TextField(
            key: boxKey,
            controller: box,
            scrollController: scroll,
            expands: true,
            maxLines: null,
            textAlignVertical: TextAlignVertical.top,
            style: code.style,
            onChanged: (now) {
              final was = before;
              before = now;
              onTyped(was, now);
            },
            decoration: const InputDecoration(border: InputBorder.none, contentPadding: EdgeInsets.all(14)),
          ),
        ),
      ),
      if (before.isEmpty)
        Positioned.fill(
            child: EmptySide(side,
                onPick: onPick,
                // Once the path bars are there, their buttons carry this.
                tooltip: starting ? 'Choose ${side == 0 ? 'left' : 'right'} file or folder' : null)),
    ]);
    // On dark, a solid card would be a black hole in the start screen's glow.
    final lit = starting && Theme.of(context).brightness == Brightness.dark;
    return Glass(solid: !lit, tint: lit ? (side == 0 ? brandBlue : brandViolet) : null, child: content);
  }
}

/// A file already chosen, while the other side is still missing.
class WaitingPane extends StatelessWidget {
  const WaitingPane(this.comparison, this.side, {super.key, required this.code, required this.isText, required this.textStart});
  final Comparison comparison;
  final int side;
  final CodeView code;
  final bool isText;
  final double textStart;

  @override
  Widget build(BuildContext context) => Glass(
        solid: true,
        child: !isText
            ? const Center(child: Text('Now choose the other file to compare.'))
            : ListView.builder(
                primary: false,
                itemExtent: code.rowHeight,
                itemCount: comparison.lines[side].length,
                itemBuilder: (context, i) => CodeLine(
                    code: code,
                    number: i + 1,
                    start: textStart,
                    spans: codeSpans(context, TextFile.content(comparison.lines[side][i]), comparison.colors[side][i], marks: code.spaces)),
              ),
      );
}
