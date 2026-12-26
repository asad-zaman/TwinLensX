import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/compare_controller.dart';
import '../../application/compare_state.dart';
import '../../application/settings.dart';
import '../../domain/comparison.dart';
import '../../domain/insight.dart';
import '../../domain/settings.dart';
import '../shared/code_line.dart';
import 'row_layout.dart';

/// The text box of the line being typed in, coloured like the lines around it.
class LineFieldController extends TextEditingController {
  List<TextSpan> Function(String text)? paint;

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) =>
      paint == null
          ? super.buildTextSpan(context: context, style: style, withComposing: withComposing)
          : TextSpan(style: style, children: paint!(text));
}

/// Joins the hands of the user to the comparison: scrolling, focus, the cursor and the
/// mouse. What the files are and how they differ is the controller's business.
class CompareInteraction {
  CompareInteraction(this.ref, this.context, this.request);
  final WidgetRef ref;
  final BuildContext context;
  final CompareRequest request;

  static const gutterWidth = 44.0;

  CompareState get state => ref.read(compareProvider(request));
  CompareController get controller => ref.read(compareProvider(request).notifier);
  CodeView get code => ref.read(codeViewProvider);

  final vertical = ScrollController(), horizontal = ScrollController();
  final focus = FocusNode();
  final field = LineFieldController();
  final editFocus = FocusNode();
  final query = TextEditingController(), lineNumber = TextEditingController();
  final queryFocus = FocusNode(), lineFocus = FocusNode();

  // Characters that fit across a pane.
  var columns = 100;
  var _dragging = false;

  void dispose() {
    for (final part in [vertical, horizontal, focus, field, editFocus, query, lineNumber, queryFocus, lineFocus]) {
      part.dispose();
    }
  }

  // --- Layout and scrolling ---

  RowLayout? _layout;
  Comparison? _measured;

  /// Up to date even before the rows are drawn anew.
  RowLayout get layout {
    final s = state, view = code, wrapAt = view.wrap ? columns : null, last = _layout;
    if (last != null &&
        identical(last.view, s.view) &&
        identical(_measured, s.comparison) &&
        last.rowHeight == view.rowHeight &&
        last.wrapAt == wrapAt) {
      return last;
    }
    _measured = s.comparison;
    return _layout = RowLayout(s.view, s.comparison, rowHeight: view.rowHeight, wrapAt: wrapAt);
  }

  /// One width for both panes, so equal lines stay level with each other.
  double get textStart => code.numberWidth(max(state.files[0].lines.length, state.files[1].lines.length));

  /// Scrolls to a place on screen, counting rows that are about to be laid out.
  void scrollTo(double offset) {
    final end = max(0.0, layout.height - vertical.position.viewportDimension);
    vertical.jumpTo(offset.clamp(0.0, end));
  }

  /// Scrolls just enough to keep a row on screen.
  void reveal(int row) {
    if (!vertical.hasClients) return;
    controller.unhide(row);
    final v = state.viewOf[row], top = layout.topOf(v), bottom = layout.topOf(v + 1);
    final p = vertical.position;
    if (top < p.pixels) {
      scrollTo(top);
    } else if (bottom > p.pixels + p.viewportDimension) {
      scrollTo(bottom - p.viewportDimension);
    }
  }

  /// Centres a row and selects it.
  void showRow(int row) {
    commit();
    if (row < 0 || row >= state.comparison.rows.length || !vertical.hasClients) return;
    controller.goTo(row);
    scrollTo(layout.topOf(state.viewOf[row]) - vertical.position.viewportDimension / 2);
  }

  void jump(int direction) {
    final row = state.comparison.nextDifference(state.selected, direction);
    if (row == null) return;
    showRow(row);
    final comparison = state.comparison;
    if (row >= comparison.rows.length || comparison.lineAt(row, 0) == null || comparison.lineAt(row, 1) == null) {
      return revealParts(const []);
    }
    final (x, y) = comparison.changedParts(row);
    revealParts([if (x.isNotEmpty) (row, 0, x.first), if (y.isNotEmpty) (row, 1, y.first)]);
  }

  void jumpToFirst() {
    if (state.comparison.hunks.isNotEmpty) jump(1);
  }

  /// Scrolls sideways, no further than needed, until these parts of lines can be seen.
  /// With none, or when they fit anyway, lines are shown from their start.
  void revealParts(List<(int row, int side, Range part)> parts) {
    if (code.wrap || !horizontal.hasClients) return;
    int column(int row, int side, int at) {
      final before = state.comparison.textAt(row, side).substring(0, at);
      return before.length + 3 * '\t'.allMatches(before).length;
    }

    var from = 1 << 30, to = 0;
    for (final (row, side, (a, b)) in parts) {
      from = min(from, column(row, side, a));
      to = max(to, column(row, side, b));
    }
    final needed = to + 4 <= columns ? 0 : max(0, min(from - 2, to + 4 - columns));
    horizontal.jumpTo((needed * code.charWidth(context)).clamp(0, horizontal.position.maxScrollExtent));
  }

  void scrollSideways(double delta) {
    if (!horizontal.hasClients) return;
    horizontal.jumpTo((horizontal.offset + delta).clamp(0, horizontal.position.maxScrollExtent));
  }

  void toggleFolding() {
    commit();
    // Stay at the same place in the file.
    final before = layout;
    final top = !vertical.hasClients || before.view.isEmpty ? 0 : before.view[before.viewAt(vertical.offset)].start;
    controller.toggleFolding();
    if (vertical.hasClients && state.view.isNotEmpty) scrollTo(layout.topOf(state.viewOf[top]));
  }

  // --- Finding ---

  void openFind([bool line = false]) {
    commit();
    controller.openFind();
    (line ? lineFocus : queryFocus).requestFocus();
    if (!line) query.selection = TextSelection(baseOffset: 0, extentOffset: query.text.length);
  }

  void closeFind() {
    controller.closeFind();
    focus.requestFocus();
  }

  void step(int direction) {
    commit();
    final place = controller.step(direction);
    if (place == null) return;
    final (row, side) = place;
    showRow(row);
    final found = placesOf(state.query, state.comparison.textAt(row, side));
    if (found.isNotEmpty) revealParts([(row, side, found.first)]);
    queryFocus.requestFocus();
  }

  /// Goes to a line of the side last clicked.
  void goToLine(int number) {
    final side = state.activeSide, count = state.files[side].lines.length;
    if (count == 0) return;
    showLine(side, number.clamp(1, count) - 1);
    focus.requestFocus();
  }

  void showLine(int side, int line) {
    controller.activate(side);
    final row = state.comparison.rowOf(side, line);
    if (row >= 0) showRow(row);
    revealParts(const []);
  }

  // --- The line being typed in ---

  /// Leaves the line being typed in.
  void commit() {
    if (state.editing == null) return;
    controller.commit();
    focus.requestFocus();
  }

  /// Puts the cursor on a row.
  void startEdit(int row, int side, int column) {
    final text = controller.startEdit(row, side);
    if (text == null) return;
    field.value = TextEditingValue(
        text: text, selection: TextSelection.collapsed(offset: column.clamp(0, text.length)));
    editFocus.requestFocus();
    reveal(row);
  }

  bool _moveTo(Cursor? cursor) {
    if (cursor != null) startEdit(cursor.row, cursor.side, cursor.column);
    return cursor != null;
  }

  /// Enter and paste: puts [added] where the cursor or the selected text is.
  void insert(String added) {
    final at = field.selection, end = field.text.length;
    _moveTo(controller.insert(added, at.isValid ? at.start : end, at.isValid ? at.end : end));
  }

  KeyEventResult editKey(FocusNode node, KeyEvent event) {
    final keys = HardwareKeyboard.instance;
    if (event is KeyUpEvent ||
        state.editing == null ||
        keys.isMetaPressed ||
        keys.isControlPressed ||
        keys.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final at = field.selection, key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowDown) {
      if (keys.isShiftPressed) return KeyEventResult.ignored;
      _moveTo(controller.moveCursor(key == LogicalKeyboardKey.arrowUp ? -1 : 1, at.extentOffset));
      return KeyEventResult.handled;
    }
    final joined = at.isCollapsed &&
        (key == LogicalKeyboardKey.backspace && at.start == 0 && _moveTo(controller.join(-1)) ||
            key == LogicalKeyboardKey.delete && at.start == field.text.length && _moveTo(controller.join(1)));
    return joined ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  /// Copies the selected text of the line, or the whole line when nothing is selected.
  void copyInLine({required bool cut}) {
    final at = field.selection;
    final text = at.isCollapsed
        ? '${field.text}${state.files[state.editing!.$2].newline}'
        : at.textInside(field.text);
    Clipboard.setData(ClipboardData(text: text));
    if (!cut || at.isCollapsed) return;
    field.value = TextEditingValue(
        text: field.text.replaceRange(at.start, at.end, ''), selection: TextSelection.collapsed(offset: at.start));
    controller.type(field.text);
  }

  /// The character of a line that was clicked, [x] pixels into its text. On a wrapped
  /// line [down] says how many rows below its first.
  int _columnAt(String raw, double x, int down) {
    final wide = raw.replaceAll('\t', '    ');
    final before = min(down * columns, wide.length);
    final painter = TextPainter(
        text: TextSpan(style: DefaultTextStyle.of(context).style.merge(code.style), text: wide.substring(before)),
        textDirection: TextDirection.ltr)
      ..layout();
    var column = before + painter.getPositionForOffset(Offset(x, code.rowHeight / 2)).offset;
    painter.dispose();
    // A tab is one character in the file and four on screen.
    var i = 0;
    for (; i < raw.length && column > 0; i++) {
      column -= raw[i] == '\t' ? 4 : 1;
    }
    return i;
  }

  void clickLine(int row, int side, Offset at) {
    final s = state;
    // A short drag still ends in a tap; it has selected lines and must keep them.
    if (HardwareKeyboard.instance.isShiftPressed || row >= s.comparison.rows.length || s.anchor != s.selected) return;
    final wrapped = code.wrap;
    final shift = !wrapped && horizontal.hasClients ? horizontal.offset : 0.0;
    final raw = s.comparison.textAt(row, side), line = s.comparison.lineAt(row, side);
    commit();
    startEdit(line == null ? row : state.comparison.rowOf(side, line), side,
        _columnAt(raw, at.dx - textStart + shift, wrapped ? at.dy ~/ code.rowHeight : 0));
  }

  // --- Selecting with the mouse ---

  /// The row under a point of the list, or null on the scrollbar.
  int? _rowAt(Offset at, Size size) {
    if (at.dx > size.width - 14 || (at.dx - size.width / 2).abs() <= gutterWidth / 2) return null;
    final v = layout.placeAt(at.dy + vertical.offset).floor(), view = state.view;
    return v < 0 || v >= view.length || view[v].folded ? null : view[v].start;
  }

  void startSelection(PointerDownEvent e, Size size) {
    _dragging = false;
    if (e.buttons != kPrimaryButton) return;
    final row = _rowAt(e.localPosition, size);
    if (row == null) return;
    _dragging = e.kind == PointerDeviceKind.mouse;
    final side = e.localPosition.dx < size.width / 2 ? 0 : 1;
    if (state.editing != (row, side)) commit();
    controller.press(row, side, extend: HardwareKeyboard.instance.isShiftPressed);
  }

  void dragSelection(PointerMoveEvent e, Size size) {
    if (!_dragging) return;
    // Dragging past the top or bottom scrolls one line at a time.
    final y = e.localPosition.dy, rowHeight = code.rowHeight;
    final step = y < 0 ? -rowHeight : y > size.height ? rowHeight : 0.0;
    if (step != 0) vertical.jumpTo((vertical.offset + step).clamp(0, vertical.position.maxScrollExtent));
    final item = state.view[layout.viewAt(y.clamp(0, size.height - 1) + vertical.offset)];
    if (item.folded || item.start == state.selected) return;
    commit();
    controller.extendTo(item.start);
  }

  void endSelection() => _dragging = false;

  // --- Whole lines ---

  /// Copies exactly the selected lines, one or many, to the other side.
  void moveSelection(int from) {
    commit();
    controller.moveSelection(from);
  }

  void moveHunk(int hunk, int from) {
    commit();
    controller.moveHunk(hunk, from);
  }

  void undo() {
    commit();
    controller.undo();
  }

  void selectAll() {
    commit();
    controller.selectAll();
  }

  Future<void> copyText(int side) async {
    final text = controller.selectedText(side);
    if (text != null) await Clipboard.setData(ClipboardData(text: text));
  }

  Future<void> paste(int side) async {
    commit();
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (context.mounted && text != null) controller.paste(side, text);
  }

  // --- The comparison as a whole ---

  void swap() {
    commit();
    controller.swap();
    jumpToFirst();
  }

  void ignore(IgnoreOptions options) {
    commit();
    controller.ignore(options);
  }
}
