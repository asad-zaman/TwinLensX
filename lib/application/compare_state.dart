import '../domain/comparison.dart';
import '../domain/documents.dart';
import '../domain/insight.dart';
import '../domain/paths.dart';
import '../domain/text_file.dart';

/// One comparison on screen. Every screen makes its own, even for the same two files.
class CompareRequest {
  CompareRequest(this.left, this.right, {this.converted, this.sides});

  /// A side without a path starts blank, for picking a file or pasting text.
  final String? left, right;

  /// Text made from files that are not text. It can be read and compared, not edited.
  final Converted? converted;

  /// Shown above the panes instead of the folders, such as branch names.
  final (String, String)? sides;
}

/// Tells "leave it as it is" from "set it to null".
const _same = Object();

/// Everything a comparison knows, apart from how it is laid out. It never changes; the
/// controller puts a new one in its place.
class CompareState {
  const CompareState({
    required this.paths,
    required this.typing,
    required this.files,
    required this.saved,
    required this.comparison,
    this.readOnly = false,
    this.sides,
    this.error,
    this.problem,
    this.begun = false,
    this.stale = false,
    this.history = const [],
    this.hideSame = false,
    this.openFolds = const {},
    this.view = const [],
    this.viewOf = const [],
    this.selected = -1,
    this.anchor = -1,
    this.picked = false,
    this.activeSide = 0,
    this.editing,
    this.finding = false,
    this.query = '',
    this.hits = const [],
    this.hit = -1,
    this.outlineWanted = true,
    this.outlineChangedOnly = false,
  });

  final List<String?> paths;

  /// Sides now showing a text box instead of the comparison.
  final List<bool> typing;

  /// The two files as they are here, and as they are on disk.
  final List<TextFile> files, saved;
  final Comparison comparison;
  final bool readOnly;
  final (String, String)? sides;

  /// Why there is nothing to compare.
  final String? error;

  /// Something that went wrong in the background and has not been told yet.
  final String? problem;

  /// Set by the first character typed, so that clearing a box does not bring the start page back.
  final bool begun;

  /// Changed outside while there are edits here; the user decides which to keep.
  final bool stale;

  /// The lines of both files before each edit.
  final List<List<List<String>>> history;

  final bool hideSame;
  final Set<int> openFolds;

  /// What is on screen once unchanged code is folded, and where in it each row is.
  final List<Shown> view;
  final List<int> viewOf;

  /// The selection runs from the row first clicked (anchor) to the last one (selected).
  final int selected, anchor;

  /// True for a selection the user made, not one left by jumping between differences.
  final bool picked;
  final int activeSide;

  /// The line being typed in.
  final Place? editing;

  final bool finding;
  final String query;
  final List<Place> hits;
  final int hit;
  final bool outlineWanted, outlineChangedOnly;

  CompareState copyWith({
    List<String?>? paths,
    List<bool>? typing,
    List<TextFile>? files,
    List<TextFile>? saved,
    Comparison? comparison,
    Object? sides = _same,
    Object? error = _same,
    Object? problem = _same,
    bool? begun,
    bool? stale,
    List<List<List<String>>>? history,
    bool? hideSame,
    Set<int>? openFolds,
    List<Shown>? view,
    List<int>? viewOf,
    int? selected,
    int? anchor,
    bool? picked,
    int? activeSide,
    Object? editing = _same,
    bool? finding,
    String? query,
    List<Place>? hits,
    int? hit,
    bool? outlineWanted,
    bool? outlineChangedOnly,
  }) =>
      CompareState(
        readOnly: readOnly,
        paths: paths ?? this.paths,
        typing: typing ?? this.typing,
        files: files ?? this.files,
        saved: saved ?? this.saved,
        comparison: comparison ?? this.comparison,
        sides: identical(sides, _same) ? this.sides : sides as (String, String)?,
        error: identical(error, _same) ? this.error : error as String?,
        problem: identical(problem, _same) ? this.problem : problem as String?,
        begun: begun ?? this.begun,
        stale: stale ?? this.stale,
        history: history ?? this.history,
        hideSame: hideSame ?? this.hideSame,
        openFolds: openFolds ?? this.openFolds,
        view: view ?? this.view,
        viewOf: viewOf ?? this.viewOf,
        selected: selected ?? this.selected,
        anchor: anchor ?? this.anchor,
        picked: picked ?? this.picked,
        activeSide: activeSide ?? this.activeSide,
        editing: identical(editing, _same) ? this.editing : editing as Place?,
        finding: finding ?? this.finding,
        query: query ?? this.query,
        hits: hits ?? this.hits,
        hit: hit ?? this.hit,
        outlineWanted: outlineWanted ?? this.outlineWanted,
        outlineChangedOnly: outlineChangedOnly ?? this.outlineChangedOnly,
      );

  bool get editingText => typing[0] || typing[1];
  bool get starting => editingText && !begun && paths.every((p) => p == null);

  String get name {
    final [left, right] = paths;
    final path = right != null && !isNoFile(right) ? right : left ?? right;
    return path != null ? baseName(path) : editingText ? 'New' : 'Pasted text';
  }

  /// Whether a side holds edits its file does not. Pasted text has no file to go to, so
  /// it never counts.
  bool unsaved(int side) =>
      paths[side] != null && !identical(files[side], saved[side]) && files[side].text != saved[side].text;

  bool get hasSelection => selected >= 0;

  /// The first and last selected row.
  (int, int) get selection => anchor < selected ? (anchor, selected) : (selected, anchor);

  bool isSelected(int row) => hasSelection && row >= selection.$1 && row <= selection.$2;

  bool get canMove => !readOnly && hasSelection && comparison.differsIn(selection.$1, selection.$2);

  /// Line numbers, in one file, of the selected rows.
  List<int> selectedLines(int side) =>
      hasSelection ? comparison.linesIn(selection.$1, selection.$2, side) : const [];
}
