import 'dart:async';
import 'dart:math';

import 'package:riverpod/riverpod.dart';

import '../domain/comparison.dart';
import '../domain/documents.dart';
import '../domain/insight.dart';
import '../domain/outline_entries.dart';
import '../domain/paths.dart';
import '../domain/report.dart';
import '../domain/repositories.dart';
import '../domain/text_file.dart';
import 'compare_state.dart';
import 'services.dart';
import 'settings.dart';

final compareProvider = NotifierProvider.autoDispose
    .family<CompareController, CompareState, CompareRequest>(CompareController.new);

/// Where the cursor goes after an edit.
typedef Cursor = ({int row, int side, int column});

/// Loads, compares, edits and saves two files. It knows nothing of how they are drawn.
class CompareController extends Notifier<CompareState> {
  CompareController(this.request);
  final CompareRequest request;

  FileRepository get _disk => ref.read(fileRepositoryProvider);

  // When each file was last written, as far as this comparison knows, to notice others' changes.
  final _stamps = <Stamp?>[null, null];
  late List<List<String>>? _keys = request.converted?.keys;

  /// The text of the line being typed in, which is compared after a short pause.
  var draft = '';
  Timer? _pause;
  // Whether Undo already holds the files as they were before this line was typed in.
  var _recorded = false;

  @override
  CompareState build() {
    final paths = [request.left, request.right], converted = request.converted;
    final empty = [TextFile(''), TextFile('')];
    final blank = CompareState(
      readOnly: converted != null,
      paths: paths,
      typing: [for (final p in paths) p == null && converted == null],
      sides: request.sides,
      files: empty,
      saved: empty,
      comparison: Comparison([empty[0].lines, empty[1].lines]),
      outlineWanted: ref.read(settingsRepositoryProvider).outline,
    );
    try {
      final files = converted?.files ?? [for (final p in paths) p == null ? TextFile('') : _disk.read(p)];
      _stamps.setAll(0, [for (final p in paths) _stamp(p)]);
      if (converted == null) {
        final watch = Timer.periodic(const Duration(seconds: 2), (_) => _lookOutside());
        ref.onDispose(watch.cancel);
      }
      ref.onDispose(() => _pause?.cancel());
      return _compared(blank.copyWith(files: files, saved: files));
    } catch (e) {
      return blank.copyWith(error: '$e');
    }
  }

  // --- Comparing ---

  /// The state with its two files compared again.
  CompareState _compared(CompareState s, {IgnoreOptions? ignore}) {
    final now = Comparison([s.files[0].lines, s.files[1].lines],
        ignore: ignore ?? s.comparison.ignore, language: languageOf(s.paths, s.files), keys: _keys);
    final last = now.rows.length - 1;
    return _folded(_searched(s.copyWith(
        comparison: now, picked: false, selected: min(s.selected, last), anchor: min(s.anchor, last))));
  }

  CompareState _searched(CompareState s) {
    final hits = s.comparison.find(s.query);
    return s.copyWith(hits: hits, hit: min(s.hit, hits.length - 1));
  }

  CompareState _folded(CompareState s) {
    final rows = s.comparison.rows;
    final view = fold(rows.length, (i) => rows[i].hunk != null, hide: s.hideSame, open: s.openFolds);
    final viewOf = List.filled(rows.length, 0);
    for (final (v, item) in view.indexed) {
      for (var i = item.start; i <= (item.folded ? item.end - 1 : item.start); i++) {
        viewOf[i] = v;
      }
    }
    return s.copyWith(view: view, viewOf: viewOf);
  }

  /// Changes what counts as a difference.
  void ignore(IgnoreOptions options) {
    commit();
    state = _compared(state.copyWith(openFolds: const {}), ignore: options);
  }

  void swap() {
    commit();
    List<T> turned<T>(List<T> both) => [both[1], both[0]];
    _stamps.setAll(0, turned(_stamps));
    _keys = _keys == null ? null : turned(_keys!);
    final sides = state.sides;
    state = _compared(state.copyWith(
      paths: turned(state.paths),
      files: turned(state.files),
      saved: turned(state.saved),
      history: [for (final step in state.history) turned(step)],
      sides: sides == null ? null : (sides.$2, sides.$1),
      openFolds: const {},
      activeSide: 1 - state.activeSide,
      selected: -1,
      anchor: -1,
    ));
  }

  // --- Folding and selecting ---

  void toggleFolding() {
    commit();
    final now = _folded(state.copyWith(hideSame: !state.hideSame, openFolds: const {}));
    // A line clicked earlier does not keep unchanged code on screen.
    final gone = now.hasSelection && now.view[now.viewOf[now.selected]].folded;
    state = gone ? now.copyWith(selected: -1, anchor: -1) : now;
  }

  void openFold(int start) => state = _folded(state.copyWith(openFolds: {...state.openFolds, start}));

  /// Opens the fold a row is in, if any.
  void unhide(int row) {
    final item = state.view[state.viewOf[row]];
    if (item.folded) openFold(item.start);
  }

  /// Selects a row on the way to it, as jumping between differences does.
  void goTo(int row) {
    commit();
    state = state.copyWith(picked: false, anchor: row, selected: row);
    unhide(row);
  }

  void deselect() => state = state.copyWith(selected: -1, anchor: -1);

  void press(int row, int side, {required bool extend}) {
    if (state.editing != null && state.editing != (row, side)) commit();
    state = state.copyWith(
        activeSide: side, picked: true, selected: row, anchor: extend && state.anchor >= 0 ? state.anchor : row);
  }

  void extendTo(int row) {
    commit();
    state = state.copyWith(picked: true, selected: row);
  }

  /// A right click inside the selection keeps it.
  void pressSecondary(int row, int side) {
    commit();
    final keep = state.isSelected(row);
    state = state.copyWith(
        activeSide: side, picked: true, anchor: keep ? state.anchor : row, selected: keep ? state.selected : row);
  }

  void selectAll() {
    commit();
    final count = state.comparison.rows.length;
    if (count > 0) state = state.copyWith(picked: true, anchor: 0, selected: count - 1);
  }

  void activate(int side) => state = state.copyWith(activeSide: side);

  // --- Finding ---

  void openFind() {
    commit();
    state = _searched(state.copyWith(finding: true));
  }

  void closeFind() => state = state.copyWith(finding: false);

  void search(String query) => state = _searched(state.copyWith(query: query, hit: -1));

  /// Goes to the next or previous place found, and returns it.
  Place? step(int direction) {
    final count = state.hits.length;
    if (count == 0) return null;
    final hit = state.hit < 0 ? (direction > 0 ? 0 : count - 1) : (state.hit + direction) % count;
    state = state.copyWith(hit: hit, activeSide: state.hits[hit].$2);
    return state.hits[hit];
  }

  // --- Outline ---

  void toggleOutline() {
    final wanted = !state.outlineWanted;
    ref.read(settingsRepositoryProvider).outline = wanted;
    state = state.copyWith(outlineWanted: wanted);
  }

  void toggleOutlineChangedOnly() => state = state.copyWith(outlineChangedOnly: !state.outlineChangedOnly);

  // --- Editing ---

  List<List<String>> get _lines => [for (final f in state.files) f.lines];

  /// Puts new lines in place of [start]..[end] of one file, as one Undo step.
  void _replace(int side, int start, int end, List<String> added) {
    if (state.readOnly) return;
    state = _compared(state.copyWith(
        history: [...state.history, _lines], files: _with(side, state.files[side].replaced(start, end, added))));
  }

  List<TextFile> _with(int side, TextFile file) => [for (final i in [0, 1]) i == side ? file : state.files[i]];

  void undo() {
    commit();
    if (state.history.isEmpty) return;
    final previous = state.history.last;
    state = _compared(state.copyWith(
        history: state.history.sublist(0, state.history.length - 1),
        files: [for (final i in [0, 1]) state.files[i].withLines(previous[i])]));
  }

  /// Opens a row for typing and returns its text, or null when it cannot be edited.
  /// An empty place becomes a line once something is typed there.
  String? startEdit(int row, int side) {
    if (state.readOnly || row < 0 || row >= state.comparison.rows.length) return null;
    _recorded = false;
    draft = state.comparison.textAt(row, side);
    state = state.copyWith(editing: (row, side), activeSide: side, anchor: row, selected: row);
    return draft;
  }

  /// Called for every keystroke. A short pause keeps large files responsive.
  void type(String text) {
    draft = text;
    _pause?.cancel();
    _pause = Timer(const Duration(milliseconds: 200), () {
      if (ref.mounted) applyTyping();
    });
  }

  /// Writes the line being typed to its file and compares again, staying on that line.
  void applyTyping() {
    _pause?.cancel();
    final edit = state.editing;
    if (edit == null) return;
    final (row, side) = edit;
    final comparison = state.comparison;
    if (draft == comparison.textAt(row, side)) return;
    final index = comparison.lineAt(row, side), at = comparison.position(row, side), file = state.files[side];
    final ending = index == null ? file.newline : TextFile.terminator(file.lines[index]);
    // One Undo step for all the typing on a line.
    final history = _recorded ? state.history : [...state.history, _lines];
    _recorded = true;
    final now = _compared(state.copyWith(
        history: history, files: _with(side, file.replaced(at, index == null ? at : at + 1, [draft + ending]))));
    final moved = now.comparison.rowOf(side, at);
    state = now.copyWith(editing: (moved, side), anchor: moved, selected: moved);
    unhide(moved);
  }

  /// Leaves the line being typed in.
  void commit() {
    if (state.editing == null) return;
    applyTyping();
    state = state.copyWith(editing: null);
  }

  /// Replaces lines [start]..[end] of one file by [text], which may hold line breaks.
  /// The cursor goes [caret] characters into it.
  Cursor _rewrite(int side, int start, int end, String text, int caret) {
    final file = state.files[side];
    final parts = text.replaceAll('\r', '').split('\n');
    final ending = end > start ? TextFile.terminator(file.lines[end - 1]) : file.newline;
    final before = text.substring(0, caret).replaceAll('\r', '').split('\n');
    _pause?.cancel();
    state = state.copyWith(editing: null);
    _replace(side, start, end, [
      for (var i = 0; i < parts.length; i++) parts[i] + (i == parts.length - 1 ? ending : file.newline)
    ]);
    return (row: state.comparison.rowOf(side, start + before.length - 1), side: side, column: before.last.length);
  }

  /// Enter and paste: puts [added] in place of the characters [from]..[to] of the line.
  Cursor? insert(String added, int from, int to) {
    final edit = state.editing;
    if (edit == null) return null;
    final (row, side) = edit;
    final start = state.comparison.position(row, side);
    final end = start + (state.comparison.lineAt(row, side) == null ? 0 : 1);
    return _rewrite(side, start, end, draft.replaceRange(from, to, added), from + added.length);
  }

  /// Backspace at the start of a line, or Delete at its end. Null when there is nothing to join.
  Cursor? join(int direction) {
    applyTyping();
    final (row, side) = state.editing!;
    final index = state.comparison.lineAt(row, side), lines = state.files[side].lines;
    if (index == null) return null;
    final other = index + direction;
    if (other < 0 || other >= lines.length) return null;
    final neighbour = TextFile.content(lines[other]), back = direction < 0;
    final first = back ? other : index;
    return _rewrite(side, first, first + 2, back ? neighbour + draft : draft + neighbour,
        back ? neighbour.length : draft.length);
  }

  /// Arrow keys: the nearest line of the same file above or below, if there is one.
  Cursor? moveCursor(int direction, int column) {
    applyTyping();
    final (start, side) = state.editing!;
    final comparison = state.comparison;
    var row = start;
    do {
      row += direction;
    } while (row >= 0 && row < comparison.rows.length && comparison.lineAt(row, side) == null);
    if (row < 0 || row >= comparison.rows.length) return null;
    final line = comparison.lineAt(row, side)!;
    commit();
    return (row: state.comparison.rowOf(side, line), side: side, column: column);
  }

  // --- Moving lines between the files, copy and paste ---

  /// Copies exactly the selected lines, one or many, to the other side.
  void moveSelection(int from) {
    commit();
    if (state.hasSelection) _moveRows(state.selection.$1, state.selection.$2, from);
  }

  /// Moves a whole difference.
  void moveHunk(int hunk, int from) {
    commit();
    final rows = state.comparison.rows, first = rows.indexWhere((r) => r.hunk == hunk);
    if (first >= 0) _moveRows(first, rows.lastIndexWhere((r) => r.hunk == hunk), from);
  }

  void _moveRows(int first, int last, int from) {
    if (!state.comparison.differsIn(first, last)) return;
    final move = state.comparison.transfer(first, last, from);
    _replace(1 - from, move.start, move.end, move.added);
    state = state.copyWith(anchor: state.selected);
  }

  /// The selected lines of one side, or null when it has none there.
  String? selectedText(int side) {
    final lines = state.selectedLines(side);
    return lines.isEmpty ? null : [for (final i in lines) state.files[side].lines[i]].join();
  }

  /// Puts [text] in place of the selected lines of one file. Where that side has no line
  /// in the selection, the text is inserted.
  void paste(int side, String text) {
    commit();
    if (!state.hasSelection || text.isEmpty) return;
    final file = state.files[side];
    final start = state.comparison.position(state.selection.$1, side);
    final end = start + state.selectedLines(side).length;
    final added = text.replaceAll('\r\n', '\n').split('\n');
    if (added.last.isEmpty) added.removeLast();
    // A last line that had no line break stays without one.
    final open = end == file.lines.length && end > 0 && TextFile.terminator(file.lines[end - 1]).isEmpty;
    _replace(side, start, end, [
      for (var i = 0; i < added.length; i++) i == added.length - 1 && open ? added[i] : added[i] + file.newline
    ]);
    state = state.copyWith(anchor: state.selected);
  }

  // --- Text boxes for pasted text ---

  void begin() => state = state.copyWith(begun: true);

  /// Whether a side can be compared as it is: plain text, or a file that is not there.
  bool isText(String path) =>
      const {null, FileKind.text, FileKind.table}.contains(isNoFile(path) ? null : _disk.kindOf(path));

  /// Leaves the text boxes and compares what they hold. False while a file is still missing.
  bool compareTyped(List<String> boxes) {
    if (state.paths.any((p) => p != null && !isText(p))) return false;
    final files = [
      for (final i in [0, 1])
        if (!state.typing[i]) state.files[i] else () {
          var text = boxes[i];
          // Text pasted without its last line break should not differ for that alone.
          final closed = state.paths[i] == null || state.saved[i].text.endsWith('\n');
          if (text.isNotEmpty && !text.endsWith('\n') && closed) text += '\n';
          final file = state.files[i];
          return text == file.text ? file : TextFile(text, encoding: file.encoding, hasBom: file.hasBom);
        }()
    ];
    final changed = [0, 1].any((i) => !identical(files[i], state.files[i]));
    state = _compared(state.copyWith(
        typing: const [false, false], history: changed ? [...state.history, _lines] : null, files: files));
    return true;
  }

  // --- Files ---

  /// Whether closing now would lose something, typing that has not left its line included.
  bool get dirty {
    if (state.error != null) return false;
    final edit = state.editing;
    return state.unsaved(0) ||
        state.unsaved(1) ||
        (edit != null && state.paths[edit.$2] != null && draft != state.comparison.textAt(edit.$1, edit.$2));
  }

  Stamp? _stamp(String? path) => path == null ? null : _disk.stamp(path);

  /// Compares again when another program has saved one of the files.
  void _lookOutside() {
    if (!ref.mounted || state.stale) return;
    final changed = [
      for (final i in [0, 1])
        // A file missing for a moment is being replaced; one that stays away is left as it was.
        if (_stamp(state.paths[i]) case final now? when now != _stamps[i]) i
    ];
    if (changed.isEmpty) return;
    if (dirty || state.editing != null) {
      state = state.copyWith(stale: true);
    } else {
      reload(changed);
    }
  }

  /// Goes on with the text as it is here, whatever others have saved.
  void keepMine() {
    _stamps.setAll(0, [for (final p in state.paths) _stamp(p)]);
    state = state.copyWith(stale: false);
  }

  /// Reads files again. With [forget], Undo starts afresh as well.
  void reload(List<int> sides, {bool forget = false}) {
    try {
      final now = {for (final i in sides) i: _stamp(state.paths[i])};
      final loaded = {for (final i in sides) i: _disk.read(state.paths[i]!)};
      _stamps.setAll(0, [for (final i in [0, 1]) now[i] ?? _stamps[i]]);
      if (!forget && loaded.entries.every((e) => e.value.text == state.files[e.key].text)) {
        // Touched, or saved with the same text.
        state = state.copyWith(saved: [for (final i in [0, 1]) loaded.containsKey(i) ? state.files[i] : state.saved[i]]);
        return;
      }
      state = _compared(state.copyWith(
        files: [for (final i in [0, 1]) loaded[i] ?? state.files[i]],
        saved: [for (final i in [0, 1]) loaded[i] ?? state.saved[i]],
        // Undo still works for the other side, without bringing back old text here.
        history: forget
            ? const []
            : [for (final step in state.history) [for (final i in [0, 1]) loaded[i]?.lines ?? step[i]]],
        stale: false,
      ));
    } catch (e) {
      // Said once, not at every look.
      for (final i in sides) {
        _stamps[i] = _stamp(state.paths[i]);
      }
      state = state.copyWith(problem: 'Could not reload: $e');
    }
  }

  void problemTold() => state = state.copyWith(problem: null);

  /// Puts a file on one side. Throws [FileProblem].
  void load(int side, String path) {
    commit();
    // A picture or document waits for the other one before anything can be shown.
    final file = isText(path) ? _disk.read(path) : TextFile('');
    _stamps[side] = _stamp(path);
    List<T> set<T>(List<T> both, T value) => [for (final i in [0, 1]) i == side ? value : both[i]];
    state = _compared(state.copyWith(
      paths: set(state.paths, path),
      files: set(state.files, file),
      saved: set(state.saved, file),
      typing: set(state.typing, false),
      stale: false,
      history: const [],
      openFolds: const {},
    ));
    if (state.paths case [final left?, final right?]) ref.read(recentProvider.notifier).add(left, right);
  }

  /// Saves what has changed. Throws [FileProblem].
  void save() {
    commit();
    if (state.paths.every((p) => p == null)) {
      throw const FileProblem('Pasted text has no file to save to. Select it and copy it instead.');
    }
    for (final i in [0, 1]) {
      if (!state.unsaved(i)) continue;
      _disk.write(state.paths[i]!, state.files[i]);
      _stamps[i] = _stamp(state.paths[i]);
      state = state.copyWith(saved: [for (final n in [0, 1]) n == i ? state.files[n] : state.saved[n]]);
      ref.read(savesProvider.notifier).saved();
    }
    state = state.copyWith(stale: false);
  }

  /// Returns where the report was saved. Throws [FileProblem].
  String exportReport() {
    commit();
    final [left, right] = [
      for (final (i, p) in state.paths.indexed) p == null ? (i == 0 ? 'Left' : 'Right') : baseName(p)
    ];
    final now = DateTime.now(), stamp = '$now'.substring(0, 19).replaceAll(RegExp(r'[-: ]'), '');
    return _disk.saveReport('$right-diff-$stamp.html',
        htmlReport(left, right, state.files[0].lines, state.files[1].lines, state.comparison.rows, now));
  }
}

/// The procedures, classes or keys of one file, read again only when that file changes.
final _symbolsProvider = Provider.autoDispose.family<List<Symbol>, (CompareRequest, int)>((ref, of) {
  final (request, side) = of;
  final (lines, path) = ref.watch(compareProvider(request)
      .select((s) => (s.files[side].lines, s.paths[side] ?? s.paths[1 - side] ?? 'pasted.sql')));
  return outline(lines, path);
});

/// The list beside a comparison, with what happened to each entry.
final outlineProvider = Provider.autoDispose.family<List<OutlineEntry>, CompareRequest>((ref, request) {
  final comparison = ref.watch(compareProvider(request).select((s) => s.comparison));
  return outlineEntries(ref.watch(_symbolsProvider((request, 0))), ref.watch(_symbolsProvider((request, 1))),
      comparison.hunks, comparison.movedTo.keys.toSet());
});

/// Encoding and line endings of each side that holds a text file.
final factsProvider = Provider.autoDispose.family<List<String?>, CompareRequest>((ref, request) {
  String? of(int side) {
    final file = ref.watch(compareProvider(request).select((s) {
      final path = s.paths[side];
      return s.readOnly || path == null || isNoFile(path) || s.files[side].lines.isEmpty ? null : s.files[side];
    }));
    return file == null ? null : describe(file);
  }

  return [of(0), of(1)];
});
