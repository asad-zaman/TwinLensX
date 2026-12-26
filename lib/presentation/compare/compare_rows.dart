import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/compare_controller.dart';
import '../../application/compare_state.dart';
import '../../application/settings.dart';
import '../../domain/insight.dart';
import '../../domain/comparison.dart';
import '../../domain/line_diff.dart';
import '../../domain/settings.dart';
import '../../domain/syntax.dart';
import '../../domain/text_file.dart';
import '../shared/code_line.dart';
import '../shared/scrollbars.dart';
import '../shared/theme.dart';
import 'compare_interaction.dart';
import 'overview.dart';
import 'row_layout.dart';

/// The two files line by line, the strip between them, and the overview beside them.
class CompareRows extends ConsumerStatefulWidget {
  const CompareRows(this.hands, {super.key});
  final CompareInteraction hands;

  @override
  ConsumerState<CompareRows> createState() => _CompareRowsState();
}

class _CompareRowsState extends ConsumerState<CompareRows> {
  static const gutterWidth = CompareInteraction.gutterWidth, paneTop = 6.0;

  CompareInteraction get hands => widget.hands;
  final corner = SharedCorner();
  // Moves the text box, with its cursor, when a new difference shifts the rows.
  final editorKey = GlobalKey();

  // What is being drawn: set at the start of every build.
  late CompareState s;
  late CodeView code;
  RowLayout? drawn;
  Comparison get comparison => s.comparison;
  RowLayout get layout => drawn!;

  /// Keeps the same line at the top when the rows change height.
  void keepPlace(RowLayout? before) {
    final vertical = hands.vertical;
    if (before == null || before.sameHeights(layout) || !vertical.hasClients) return;
    // The list still has its old height here.
    final top = before.placeAt(vertical.offset).floor();
    if (top >= before.view.length) return;
    final row = before.view[top].start;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final viewOf = hands.state.viewOf;
      if (mounted && vertical.hasClients && row < viewOf.length) hands.scrollTo(hands.layout.topOf(viewOf[row]));
    });
  }

  Future<void> contextMenu(int row, int side, Offset at) async {
    hands.commit();
    if (row >= hands.state.comparison.rows.length) return;
    hands.controller.pressSecondary(row, side);
    final now = hands.state;
    PopupMenuItem<VoidCallback> item(String label, String keys, bool enabled, VoidCallback action) => PopupMenuItem(
        value: action,
        enabled: enabled,
        height: 32,
        child: Row(children: [Expanded(child: Text(label)), Text(keys, style: TextStyle(color: faintInk(context)))]));
    final mac = Theme.of(context).platform == TargetPlatform.macOS;
    String keys(String mine, String other) => mac ? mine : other;
    final screen = Overlay.of(context).context.findRenderObject() as RenderBox;
    at = screen.globalToLocal(at);
    final action = await showMenu<VoidCallback>(
      context: context,
      position: RelativeRect.fromRect(at & Size.zero, Offset.zero & screen.size),
      constraints: const BoxConstraints(minWidth: 240),
      items: [
        item('Copy', keys('⌘C', 'Ctrl+C'), now.selectedLines(side).isNotEmpty, () => hands.copyText(side)),
        item('Paste', keys('⌘V', 'Ctrl+V'), !now.readOnly, () => hands.paste(side)),
        item('Select All', keys('⌘A', 'Ctrl+A'), true, hands.selectAll),
        const PopupMenuDivider(),
        // Only away from the side that was clicked.
        side == 0
            ? item('Move Right', keys('⌥⌘→', 'Ctrl+Alt+→'), now.canMove, () => hands.moveSelection(0))
            : item('Move Left', keys('⌥⌘←', 'Ctrl+Alt+←'), now.canMove, () => hands.moveSelection(1)),
        const PopupMenuDivider(),
        item('Undo', keys('⌘Z', 'Ctrl+Z'), now.history.isNotEmpty, hands.undo),
      ],
    );
    if (mounted) action?.call();
  }

  Color? tint(DiffRow r, int side, {required bool moved, required bool selected}) {
    // Faint washes all but disappear on a dark background.
    final dark = Theme.of(context).brightness == Brightness.dark;
    Color? color;
    if (moved) {
      color = brandViolet.withValues(alpha: dark ? 0.42 : 0.2);
    } else if (r.hunk != null) {
      final both = r.left != null && r.right != null;
      color = (side == 0 ? r.left : r.right) == null
          ? Colors.grey.withValues(alpha: dark ? 0.1 : 0.18)
          : (both ? Colors.orange : side == 0 ? Colors.red : Colors.green)
              .withValues(alpha: !dark ? 0.18 : both ? 0.28 : side == 0 ? 0.5 : 0.34);
    }
    if (!selected) return color;
    // A selected difference keeps its colour, only stronger; [selectionEdge] marks where it is.
    if (color != null) return color.withValues(alpha: min(1, color.a * (dark ? 1.35 : 1.6)));
    return dark ? Colors.white.withValues(alpha: 0.1) : brandBlue.withValues(alpha: 0.12);
  }

  /// The outline around the selected rows, drawn row by row.
  Decoration? selectionEdge(int row) {
    if (!s.isSelected(row)) return null;
    final (first, last) = s.selection;
    final edge = BorderSide(color: Theme.of(context).colorScheme.primary, width: 1.5);
    return BoxDecoration(
        border: Border(
            top: row == first ? edge : BorderSide.none, bottom: row == last ? edge : BorderSide.none));
  }

  Widget lineEditor() => KeyedSubtree(
        key: editorKey,
        child: Actions(
          actions: {
            // A pasted block becomes lines; copying with nothing selected takes the line.
            PasteTextIntent: CallbackAction<PasteTextIntent>(onInvoke: (_) async {
              final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
              if (mounted && text != null) hands.insert(text);
              return null;
            }),
            CopySelectionTextIntent: CallbackAction<CopySelectionTextIntent>(onInvoke: (intent) {
              hands.copyInLine(cut: intent.collapseSelection);
              return null;
            }),
          },
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: hands.editKey,
            child: TextField(
              controller: hands.field,
              focusNode: hands.editFocus,
              autofocus: true,
              style: code.style,
              decoration: null,
              contextMenuBuilder: null,
              onChanged: hands.controller.type,
              onEditingComplete: () => hands.insert('\n'),
            ),
          ),
        ),
      );

  /// Syntax colours and the changed part, for the text as it is being typed.
  List<TextSpan> typedSpans(DiffRow r, int row, int side, String text) {
    var changed = const <Range>[];
    if (r.hunk != null && r.left != null && r.right != null) {
      final other = comparison.textAt(row, 1 - side);
      changed = side == 0 ? wordDiff(text, other).$1 : wordDiff(other, text).$2;
    }
    return codeSpans(context, text, highlight([text], comparison.language).first, changed: changed, expandTabs: false);
  }

  /// The first row of a table names its columns. A workbook has one under each sheet's name.
  bool isHeading(int index, int side) {
    if (hands.request.converted?.keys == null) return false;
    final lines = comparison.lines[side];
    return index == 0 || lines[index].startsWith('▌ ') || lines[index - 1].startsWith('▌ ');
  }

  Widget line(int row, int side, double textStart) {
    final r = comparison.rows[row];
    final index = comparison.lineAt(row, side), moved = comparison.isMoved(row, side), edited = s.editing == (row, side);
    var spans = <TextSpan>[];
    if (index != null) {
      final raw = TextFile.content(comparison.lines[side][index]);
      var changed = const <Range>[];
      if (r.hunk != null && r.left != null && r.right != null && !moved) {
        final (x, y) = comparison.changedParts(row);
        changed = side == 0 ? x : y;
      }
      spans = codeSpans(context, raw, comparison.colors[side][index],
          changed: changed, found: s.finding ? placesOf(s.query, raw) : const [], marks: code.spaces);
    }
    if (edited) hands.field.paint = (text) => typedSpans(r, row, side, text);
    final heading = index != null && isHeading(index, side);
    Widget content = CodeLine(
      code: code,
      number: index == null ? null : index + 1,
      start: textStart,
      bold: heading,
      spans: spans,
      shift: hands.horizontal,
      columns: layout.wrapAt,
      height: layout.heightOf(s.viewOf[row]),
      color: tint(r, side, moved: moved, selected: s.editing?.$1 != row && s.isSelected(row)) ??
          (heading ? Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.07) : null),
      hatched: index == null && r.hunk != null,
      child: edited ? lineEditor() : null,
    );
    if (moved) {
      content = Tooltip(
          message: side == 0
              ? 'Moved to line ${comparison.movedFrom[index]! + 1} on the right'
              : 'Moved from line ${comparison.movedTo[index]! + 1} on the left',
          waitDuration: const Duration(milliseconds: 600),
          child: content);
    }
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) => hands.clickLine(row, side, d.localPosition),
        onSecondaryTapDown: (d) => contextMenu(row, side, d.globalPosition),
        child: content,
      ),
    );
  }

  /// The bar standing for a stretch of unchanged lines.
  Widget foldRow(Shown item) => InkWell(
        onTap: () => hands.controller.openFold(item.start),
        child: ColoredBox(
          color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.08),
          child: Center(
              child: Text('•••   ${item.end - item.start} unchanged lines   •••',
                  style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.primary))),
        ),
      );

  /// The strip between the panes. Both arrows sit on the first line of each difference
  /// and, filled, on the first line of the user's selection.
  Widget gutter(int row) {
    final starts = !s.readOnly && comparison.startsHunk(row);
    final chosen = s.picked && row == s.selection.$1 && s.canMove;
    if (!chosen && !starts) return const SizedBox(width: gutterWidth);
    final colors = Theme.of(context).colorScheme, hunk = comparison.rows[row].hunk;
    final what = chosen ? 'selected lines' : 'this change';
    Widget arrow(IconData icon, String tip, int from) => Tooltip(
        message: tip,
        waitDuration: const Duration(milliseconds: 500),
        child: InkWell(
            borderRadius: BorderRadius.circular(9),
            onTap: () => chosen ? hands.moveSelection(from) : hands.moveHunk(hunk!, from),
            child: SizedBox(
                width: 20,
                height: code.rowHeight,
                child: Icon(icon, size: 15, color: chosen ? colors.onPrimary : sideColor(context, from)))));
    return SizedBox(
      width: gutterWidth,
      child: Center(
        child: DecoratedBox(
          decoration: BoxDecoration(color: chosen ? colors.primary : null, borderRadius: BorderRadius.circular(9)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            arrow(Icons.east, 'Move $what right', 0),
            arrow(Icons.west, 'Move $what left', 1),
          ]),
        ),
      ),
    );
  }

  Widget list(double textStart) {
    final view = s.view;
    return ListView.builder(
      controller: hands.vertical,
      itemExtent: layout.even ? code.rowHeight : null,
      itemExtentBuilder: layout.even ? null : (v, _) => v < view.length ? layout.heightOf(v) : null,
      itemCount: view.length,
      itemBuilder: (_, v) {
        final item = view[v], i = item.start;
        if (item.folded) return foldRow(item);
        final row = Row(children: [line(i, 0, textStart), gutter(i), line(i, 1, textStart)]);
        final edge = selectionEdge(i);
        return edge == null
            ? row
            : DecoratedBox(position: DecorationPosition.foreground, decoration: edge, child: row);
      },
    );
  }

  /// Both panes with the mouse at work in them.
  Widget panes(double textStart) => LayoutBuilder(builder: (_, box) {
        final fit = max(10, ((box.maxWidth - gutterWidth) / 2 - textStart) ~/ code.charWidth(context));
        if (fit != hands.columns) {
          hands.columns = fit;
          if (code.wrap) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) setState(() {});
            });
          }
        }
        return Listener(
          onPointerDown: (e) => hands.startSelection(e, box.biggest),
          onPointerMove: (e) => hands.dragSelection(e, box.biggest),
          onPointerUp: (_) => hands.endSelection(),
          onPointerSignal: (e) {
            if (e is PointerScrollEvent) hands.scrollSideways(e.scrollDelta.dx);
          },
          onPointerPanZoomUpdate: (e) => hands.scrollSideways(-e.panDelta.dx),
          child: Stack(clipBehavior: Clip.none, children: [
            Positioned(
              top: -paneTop, bottom: 0, left: 0, right: 0,
              child: Center(
                child: Container(
                  width: gutterWidth,
                  decoration: BoxDecoration(
                      gradient: LinearGradient(
                          colors: [brandBlue.withValues(alpha: 0.16), brandViolet.withValues(alpha: 0.16)])),
                ),
              ),
            ),
            // The strip beside it already shows and moves the place in the file.
            ScrollConfiguration(
                behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false), child: list(textStart)),
          ]),
        );
      });

  /// The bar along the bottom: both panes scroll sideways by the same amount.
  Widget sideways(double textStart) => LayoutBuilder(builder: (_, box) {
        final extra = max(0.0,
            comparison.longest * code.charWidth(context) + textStart + gutterWidth / 2 - box.maxWidth / 2);
        return ScrollsAlong(
          scroll: hands.vertical,
          child: BentScrollbar(
            controller: hands.horizontal,
            thumbVisibility: true,
            corner: corner,
            other: hands.vertical,
            beyond: 18,
            child: SingleChildScrollView(
              controller: hands.horizontal,
              scrollDirection: Axis.horizontal,
              child: SizedBox(width: box.maxWidth + extra, height: 14),
            ),
          ),
        );
      });

  @override
  Widget build(BuildContext context) {
    s = ref.watch(compareProvider(hands.request));
    code = ref.watch(codeViewProvider);
    final before = drawn;
    drawn = hands.layout;
    keepPlace(before);
    final textStart = hands.textStart, rows = comparison.rows, view = s.view;
    return Glass(
      solid: true,
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: Column(children: [
            // Keeps the first line clear of the rounded corners.
            Expanded(child: Padding(padding: const EdgeInsets.only(top: paneTop), child: panes(textStart))),
            if (!code.wrap) sideways(textStart),
          ]),
        ),
        // As high as the pane, so that it bends into both corners.
        Overview(
          rows: [for (final item in view) item.folded ? const DiffRow(null, null, null) : rows[item.start]],
          moved: {
            for (final item in view)
              if (!item.folded && (comparison.isMoved(item.start, 0) || comparison.isMoved(item.start, 1))) rows[item.start]
          },
          rowHeight: code.rowHeight,
          scroll: hands.vertical,
          sideways: code.wrap ? null : hands.horizontal,
          corner: corner,
          placeAt: layout.placeAt,
          onPick: (v) => hands.showRow(view[v].start),
        ),
      ]),
    );
  }
}
