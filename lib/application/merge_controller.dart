import 'dart:math';

import 'package:riverpod/riverpod.dart';

import '../domain/merge.dart';
import '../domain/paths.dart';
import '../domain/syntax.dart';
import '../domain/text_file.dart';
import 'services.dart';

class MergeRequest {
  MergeRequest(this.local, this.remote, this.base, this.output);
  final String local, remote, base, output;
}

typedef MergeStep = ({List<String> lines, List<Origin> origins});

class MergeState {
  MergeState({
    required this.name,
    this.sources = const [],
    this.sourceColors = const [],
    this.lines = const [],
    this.colors = const [],
    this.origins = const [],
    this.history = const [],
    this.current = 0,
    this.selected = -1,
    this.unsaved = true,
    this.error,
  });
  final String name;

  /// Local, base and remote.
  final List<TextFile> sources;
  final List<List<List<Token>>> sourceColors;

  /// The result, with a block of markers for every conflict still open.
  final List<String> lines;
  final List<List<Token>> colors;

  /// Where each conflict still open came from. Empty once editing by hand has made that unclear.
  final List<Origin> origins;
  final List<MergeStep> history;
  final int current, selected;
  final bool unsaved;
  final String? error;

  late final List<Conflict> conflicts = findConflicts(lines);
  bool get dirty => error == null && unsaved;

  MergeState copyWith({
    List<String>? lines,
    List<List<Token>>? colors,
    List<Origin>? origins,
    List<MergeStep>? history,
    int? current,
    int? selected,
    bool? unsaved,
  }) =>
      MergeState(
          name: name,
          sources: sources,
          sourceColors: sourceColors,
          error: error,
          lines: lines ?? this.lines,
          colors: colors ?? this.colors,
          origins: origins ?? this.origins,
          history: history ?? this.history,
          current: current ?? this.current,
          selected: selected ?? this.selected,
          unsaved: unsaved ?? this.unsaved);
}

/// True once a fully resolved result has been written; decides the exit code.
final mergeSucceededProvider = NotifierProvider<MergeOutcome, bool>(MergeOutcome.new);

class MergeOutcome extends Notifier<bool> {
  @override
  bool build() => false;
  void set(bool succeeded) => state = succeeded;
}

final mergeProvider =
    NotifierProvider.autoDispose.family<MergeController, MergeState, MergeRequest>(MergeController.new);

class MergeController extends Notifier<MergeState> {
  MergeController(this.request);
  final MergeRequest request;
  late final _language = languageFor(request.output);

  List<List<Token>> _colorsOf(List<String> lines) => highlight([for (final l in lines) TextFile.content(l)], _language);

  @override
  MergeState build() {
    final name = baseName(request.output);
    try {
      final files = ref.read(fileRepositoryProvider);
      final sources = [request.local, request.base, request.remote].map(files.read).toList();
      final origins = <Origin>[];
      final (lines, _) = merge3(sources[1].lines, sources[0].lines, sources[2].lines, origins);
      return MergeState(
          name: name,
          sources: sources,
          sourceColors: [for (final f in sources) _colorsOf(f.lines)],
          lines: lines,
          colors: _colorsOf(lines),
          origins: origins);
    } catch (e) {
      return MergeState(name: name, error: '$e');
    }
  }

  void _change(List<String> lines, [List<Origin>? origins]) {
    final kept = findConflicts(lines).length == state.origins.length ? state.origins : const <Origin>[];
    state = state.copyWith(
        history: [...state.history, (lines: state.lines, origins: state.origins)],
        lines: lines,
        colors: _colorsOf(lines),
        origins: origins ?? kept,
        unsaved: true);
  }

  void undo() {
    if (state.history.isEmpty) return;
    final step = state.history.last;
    state = state.copyWith(
        history: state.history.sublist(0, state.history.length - 1),
        lines: step.lines,
        colors: _colorsOf(step.lines),
        origins: step.origins,
        unsaved: true);
  }

  /// Goes to another conflict; 0 stays at this one. Null when none is left.
  Conflict? jump(int direction) {
    final all = state.conflicts;
    if (all.isEmpty) return null;
    state = state.copyWith(current: (state.current + direction) % all.length);
    return all[state.current];
  }

  /// Selects a line. True when it lies in a conflict, which is then the current one.
  bool select(int line) {
    final n = state.conflicts.indexWhere((c) => line >= c.start && line <= c.end);
    state = state.copyWith(selected: line, current: n < 0 ? null : n);
    return n >= 0;
  }

  void resolve(int conflict, Choice choice) {
    if (conflict >= state.conflicts.length) return;
    _change(resolveConflict(state.lines, conflict, choice), [
      for (final (i, o) in state.origins.indexed)
        if (i != conflict) o
    ]);
    state = state.copyWith(current: min(conflict, max(0, state.conflicts.length - 1)));
  }

  /// Puts [text] in place of a line, or takes the line out when it is null.
  void editLine(int index, String? text) {
    final end = TextFile.terminator(state.lines[index]);
    final added = text == null
        ? const <String>[]
        : TextFile.split(text.replaceAll('\n', end.isEmpty ? state.sources[0].newline : end) + end);
    _change([...state.lines.take(index), ...added, ...state.lines.skip(index + 1)]);
  }

  /// Throws [FileProblem].
  void save() {
    ref.read(fileRepositoryProvider).write(request.output, state.sources[0].withLines(state.lines));
    ref.read(mergeSucceededProvider.notifier).set(state.conflicts.isEmpty);
    ref.read(savesProvider.notifier).saved();
    state = state.copyWith(unsaved: false);
  }
}
