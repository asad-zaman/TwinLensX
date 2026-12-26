import 'package:riverpod/riverpod.dart';

import '../domain/folder_diff.dart';
import '../domain/repositories.dart';
import 'services.dart';
import 'settings.dart';

/// One folder comparison on screen.
class FolderRequest {
  FolderRequest(this.left, this.right);

  /// One side may still be waiting for its folder; the other is listed meanwhile.
  final String? left, right;
}

const _same = Object();

class FolderState {
  const FolderState({
    required this.paths,
    required this.filter,
    this.found,
    this.nodes,
    this.expanded = const {},
    this.selected,
    this.onlyDifferences = false,
    this.fromGit = false,
    this.listChanges = false,
    this.names,
    this.shown,
    this.turn = 0,
    this.problem,
  });

  final List<String?> paths;

  /// Names to leave out, as typed.
  final String filter;

  /// Everything found, and what is left of it once the hidden names are taken out.
  /// Null while the folders are being read.
  final List<FolderNode>? found, nodes;
  final Set<String> expanded;
  final String? selected;
  final bool onlyDifferences;

  /// Git's folder diff holds only changed files, in temporary folders.
  final bool fromGit;

  /// All changed files in one list with the chosen one beside it, as in a pull request review.
  final bool listChanges;

  /// Branch names, since git's folders are called only "left" and "right".
  final (String, String)? names;

  /// The file beside the list, and how many have been there.
  final FolderNode? shown;
  final int turn;

  /// Something that went wrong and has not been told yet.
  final String? problem;

  FolderState copyWith({
    List<String?>? paths,
    String? filter,
    Object? found = _same,
    Object? nodes = _same,
    Set<String>? expanded,
    Object? selected = _same,
    bool? onlyDifferences,
    bool? listChanges,
    Object? shown = _same,
    int? turn,
    Object? problem = _same,
  }) =>
      FolderState(
          fromGit: fromGit,
          names: names,
          paths: paths ?? this.paths,
          filter: filter ?? this.filter,
          found: identical(found, _same) ? this.found : found as List<FolderNode>?,
          nodes: identical(nodes, _same) ? this.nodes : nodes as List<FolderNode>?,
          expanded: expanded ?? this.expanded,
          selected: identical(selected, _same) ? this.selected : selected as String?,
          onlyDifferences: onlyDifferences ?? this.onlyDifferences,
          listChanges: listChanges ?? this.listChanges,
          shown: identical(shown, _same) ? this.shown : shown as FolderNode?,
          turn: turn ?? this.turn,
          problem: identical(problem, _same) ? this.problem : problem as String?);

  bool get both => paths.every((p) => p != null);
  bool get reviewing => listChanges && both;
  String fullPath(int side, FolderNode node) => '${paths[side]}/${node.path}';

  /// The rows on screen, with how deep each lies.
  List<(FolderNode, int)> get visible {
    List<(FolderNode, int)> walk(List<FolderNode> list, int depth) => [
          for (final n in list)
            if (!onlyDifferences || !both || n.status != Status.same) ...[
              (n, depth),
              if (expanded.contains(n.path)) ...walk(n.children, depth + 1),
            ]
        ];
    return walk(nodes ?? const [], 0);
  }

  List<FolderNode> get changes => changedFiles(nodes ?? const []);
}

/// A copy worked out but not made yet. Where it replaces a file, that goes to [backup].
class CopyJob {
  const CopyJob(this.from, this.to, this.inside, this.backup);
  final String from, to, inside;
  final String? backup;
}

/// Making one folder like the other, worked out but not done yet.
class SyncJob {
  const SyncJob(this.plan, this.from, this.to, this.backup, {required this.toRight});
  final SyncPlan plan;
  final String from, to, backup;
  final bool toRight;
}

final folderProvider =
    NotifierProvider.autoDispose.family<FolderController, FolderState, FolderRequest>(FolderController.new);

class FolderController extends Notifier<FolderState> {
  FolderController(this.request);
  final FolderRequest request;

  FolderRepository get _disk => ref.read(folderRepositoryProvider);

  // A slower, older scan must not overwrite a newer one.
  var _scan = 0;

  @override
  FolderState build() {
    final paths = [request.left, request.right];
    final fromGit = paths.any((p) => p != null && p.contains('git-difftool.'));
    ref.listen(savesProvider, (_, _) => refresh());
    _read(paths);
    return FolderState(
        paths: paths,
        filter: ref.read(settingsRepositoryProvider).hiddenNames,
        fromGit: fromGit,
        listChanges: fromGit,
        names: fromGit ? ref.read(systemServicesProvider).gitSideNames() : null);
  }

  Future<void> refresh() {
    state = state.copyWith(found: null, nodes: null);
    return _read(state.paths);
  }

  Future<void> _read(List<String?> paths) async {
    final mine = ++_scan;
    try {
      final found = await _disk.compare(paths[0], paths[1]);
      if (!ref.mounted || mine != _scan) return;
      state = _withFirst(_shown(state.copyWith(found: found)));
    } catch (e) {
      if (!ref.mounted || mine != _scan) return;
      state = state.copyWith(found: const <FolderNode>[], nodes: const <FolderNode>[], problem: '$e');
    }
  }

  FolderState _shown(FolderState s) =>
      s.copyWith(nodes: s.found == null ? null : withoutHidden(s.found!, hiddenBy(s.filter)));

  /// In the list of changes, starts with the first file unless one is already shown.
  FolderState _withFirst(FolderState s) =>
      s.reviewing && s.shown == null ? s.copyWith(shown: s.changes.firstOrNull) : s;

  void problemTold() => state = state.copyWith(problem: null);

  void hide(String names) {
    ref.read(settingsRepositoryProvider).hiddenNames = names;
    state = _shown(state.copyWith(filter: names));
  }

  /// Puts another folder on one side.
  Future<void> show(int side, String path) {
    state = state.copyWith(
        paths: [for (final i in [0, 1]) i == side ? path : state.paths[i]],
        shown: null,
        expanded: const {},
        selected: null);
    if (state.paths case [final left?, final right?]) ref.read(recentProvider.notifier).add(left, right);
    return refresh();
  }

  Future<void> swap() {
    state = state.copyWith(paths: [state.paths[1], state.paths[0]], shown: null);
    return refresh();
  }

  void select(FolderNode node) => state = state.copyWith(selected: node.path);

  void toggleExpanded(FolderNode node) {
    final open = {...state.expanded};
    if (!open.remove(node.path)) open.add(node.path);
    state = state.copyWith(expanded: open);
  }

  void toggleOnlyDifferences() => state = state.copyWith(onlyDifferences: !state.onlyDifferences);
  void toggleList() => state = _withFirst(state.copyWith(listChanges: !state.listChanges));
  void choose(FolderNode node) => state = state.copyWith(shown: node, turn: state.turn + 1);

  // --- Changing the folders. Everything replaced or removed is kept in a backup. ---

  /// Works out copying the selected file, or a whole missing folder. Differing folders are
  /// refused, so nothing is removed by surprise. Throws [FileProblem].
  CopyJob? planCopy({required bool toRight}) {
    final node = [for (final (n, _) in state.visible) if (n.path == state.selected) n].lastOrNull;
    if (node == null) return null;
    if (!state.both) throw const FileProblem('Choose a folder on the other side first.');
    final from = state.fullPath(toRight ? 0 : 1, node), to = state.fullPath(toRight ? 1 : 0, node);
    final target = _disk.kindAt(to);
    if (_disk.kindAt(from) == EntryKind.none) throw const FileProblem('There is nothing to copy from that side.');
    if (target != EntryKind.none && (node.isDirectory || target != EntryKind.file)) {
      throw const FileProblem('Both sides have this item. Copy the files inside it one by one.');
    }
    return CopyJob(from, to, node.path, target == EntryKind.none ? null : _disk.newBackup());
  }

  void copy(CopyJob job) => _changing(() {
        if (job.backup != null) _disk.copy(job.to, '${job.backup}/${job.inside}');
        // Names left out of the comparison are left out here too.
        final hidden = hiddenBy(state.filter);
        _disk.copy(job.from, job.to, leaveOut: (inside, isFolder) => hidden('${job.inside}/$inside', isFolder));
      });

  String newBackup() => _disk.newBackup();

  void remove(FolderNode node, int side, String backup) =>
      _changing(() => _disk.moveAway(state.fullPath(side, node), '$backup/${node.path}'));

  void _changing(void Function() act) {
    try {
      act();
    } on FileProblem catch (e) {
      state = state.copyWith(problem: '$e');
    }
    refresh();
  }

  /// Null while the folders are still being read.
  SyncJob? planSync({required bool toRight}) {
    final nodes = state.nodes;
    if (nodes == null) return null;
    return SyncJob(SyncPlan(nodes, toRight: toRight), state.paths[toRight ? 0 : 1]!, state.paths[toRight ? 1 : 0]!,
        _disk.newBackup(),
        toRight: toRight);
  }

  void sync(SyncJob job, {required bool removeExtra}) {
    final SyncJob(:plan, :from, :to, :backup) = job;
    final problems = <String>[];
    void attempt(String rel, void Function() act) {
      try {
        act();
      } on FileProblem catch (e) {
        problems.add('$rel: ${e.message}');
      }
    }

    for (final rel in plan.newFolders) {
      attempt(rel, () => _disk.createFolder('$to/$rel'));
    }
    // Looked at again here: the folders may have changed since they were compared.
    for (final rel in [...plan.added, ...plan.changed]) {
      attempt(rel, () {
        final source = _disk.kindAt('$from/$rel'), target = _disk.kindAt('$to/$rel');
        if (source == EntryKind.none || source == EntryKind.folder || target == EntryKind.folder) {
          throw const FileProblem('skipped, it is not a file on both sides');
        }
        if (target != EntryKind.none) _disk.moveAway('$to/$rel', '$backup/$rel');
        _disk.copy('$from/$rel', '$to/$rel');
      });
    }
    if (removeExtra) {
      for (final rel in plan.extras) {
        attempt(rel, () => _disk.moveAway('$to/$rel', '$backup/$rel'));
      }
      for (final rel in plan.extraFolders.reversed) {
        // Stays if something the comparison leaves out is still inside.
        attempt(rel, () => _disk.removeIfEmpty('$to/$rel'));
      }
    }
    if (problems.isNotEmpty) {
      state = state.copyWith(problem: 'Not everything was copied:\n${problems.take(12).join('\n')}');
    }
    refresh();
  }
}
