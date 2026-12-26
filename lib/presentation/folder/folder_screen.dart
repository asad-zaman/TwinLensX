import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/documents.dart';
import '../../application/folder_controller.dart';
import '../../application/settings.dart';
import '../../application/workspace.dart';
import '../../domain/folder_diff.dart';
import '../../domain/paths.dart';
import '../../domain/repositories.dart';
import '../shared/dialogs.dart';
import '../shared/editors.dart';
import '../shared/picker.dart';
import '../shared/scaffold.dart';
import '../shared/theme.dart';
import '../shared/toolbar.dart';
import '../shell/comparison_view.dart';

/// Two folders side by side, or the list of their changed files with one beside it.
class FolderScreen extends ConsumerStatefulWidget {
  const FolderScreen(this.left, this.right, {super.key});

  /// One side may still be waiting for its folder; the other is listed meanwhile.
  final String? left, right;
  @override
  ConsumerState<FolderScreen> createState() => _FolderScreenState();
}

class _FolderScreenState extends ConsumerState<FolderScreen> {
  static const gutterWidth = 44.0, rowHeight = 28.0;

  late final provider = folderProvider(FolderRequest(widget.left, widget.right));
  late final filter = TextEditingController(text: ref.read(provider).filter);
  FolderController get controller => ref.read(provider.notifier);
  DateTime lastTap = DateTime(0);

  @override
  void dispose() {
    filter.dispose();
    super.dispose();
  }

  /// Folders dragged onto the window while this comparison is in front.
  Future<void> dropped(Drop drop) async {
    if (drop.paths.length < 2) return show(drop.side, drop.paths.first);
    final [left, right, ...] = drop.paths;
    if (ref.read(viewKindProvider)(left, right) == ViewKind.mixed) {
      return showMessage(context, 'Drop two files or two folders, not one of each.');
    }
    ref.read(recentProvider.notifier).add(left, right);
    ref.read(workspaceProvider.notifier).open(left, right);
  }

  /// Puts another folder on one side.
  Future<void> pick(int side) async {
    final paths = ref.read(provider).paths;
    final path = await pickPath(context, ref, paths[side] ?? paths[1 - side]);
    if (path != null && mounted) await show(side, path);
  }

  Future<void> show(int side, String path) async {
    if (ref.read(viewKindProvider)(path, null) != ViewKind.folder) {
      return showMessage(context, 'Choose a folder here. To compare files, open a new tab.');
    }
    if (await mayLeave()) await controller.show(side, path);
  }

  /// False when the file beside the list has edits the user wants to stay with.
  Future<bool> mayLeave() async => await ref.read(editorsProvider).mayLeave(context) && mounted;

  bool tappedAgain(bool same) {
    final again = same && DateTime.now().difference(lastTap).inMilliseconds < 400;
    lastTap = DateTime.now();
    return again;
  }

  /// [present] is false for a click on the blank half of a row, which only selects it.
  void tap(FolderNode node, {required bool present}) {
    final again = tappedAgain(ref.read(provider).selected == node.path);
    controller.select(node);
    if (node.isDirectory && present) controller.toggleExpanded(node);
    if (!node.isDirectory && again) openFile(node);
  }

  void openFile(FolderNode node) {
    final s = ref.read(provider);
    String? at(int side) => s.paths[side] == null ? null : s.fullPath(side, node);
    ref.read(workspaceProvider.notifier).open(at(0), at(1));
  }

  Future<void> choose(FolderNode node) async {
    final same = ref.read(provider).shown?.path == node.path;
    if (tappedAgain(same)) return openFile(node);
    if (!same && await mayLeave()) controller.choose(node);
  }

  Future<void> toggleList() async {
    if (!ref.read(provider).listChanges || await mayLeave()) controller.toggleList();
  }

  Future<void> copy(bool toRight) async {
    try {
      final job = controller.planCopy(toRight: toRight);
      if (job == null) return;
      // The replaced file is kept, so a wrong click can be taken back.
      if (job.backup != null &&
          !await confirm(context, 'Replace ${job.to}?\n\nThe old file is kept in ${job.backup}', 'Replace')) {
        return;
      }
      if (mounted) controller.copy(job);
    } on FileProblem catch (e) {
      if (mounted) await showMessage(context, '$e');
    }
  }

  Future<void> delete(FolderNode node, int side) async {
    final path = ref.read(provider).fullPath(side, node), backup = controller.newBackup();
    final what = node.isDirectory ? 'the folder $path and everything in it' : path;
    if (!await confirm(context, 'Remove $what?\n\nIt is moved to $backup', 'Remove') || !mounted) return;
    controller.remove(node, side, backup);
  }

  /// Makes one side like the other, after showing what that takes.
  Future<void> sync(bool toRight) async {
    final job = controller.planSync(toRight: toRight);
    if (job == null) return;
    final plan = job.plan, side = toRight ? 'right' : 'left';
    if (plan.isEmpty) return showMessage(context, 'There is nothing to copy.');
    final answer = await showDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
              title: Text('Make the $side folder like the other?'),
              content: Text([
                'Changes ${job.to}',
                '',
                '${plan.added.length} new files are copied',
                '${plan.changed.length} files are replaced',
                '${plan.extras.length} files exist only on the $side',
                if (plan.clashes.isNotEmpty) '${plan.clashes.length} skipped: a folder on one side, a file on the other',
                if (ref.read(provider).filter.trim().isNotEmpty) 'Hidden names are left alone',
                '',
                'Replaced and removed files are kept in ${job.backup}',
              ].join('\n')),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
                if (plan.extras.isNotEmpty || plan.extraFolders.isNotEmpty)
                  TextButton(onPressed: () => Navigator.pop(c, 'all'), child: const Text('Copy and Remove Extra')),
                FilledButton(onPressed: () => Navigator.pop(c, 'copy'), child: const Text('Copy Only')),
              ],
            ));
    if (answer != null && mounted) controller.sync(job, removeExtra: answer == 'all');
  }

  Widget changedFiles(FolderState s) {
    final FolderState(:nodes, :names, changes: files) = s;
    const marks = {
      Status.different: ('changed', 'Modified'),
      Status.leftOnly: ('removed', 'Deleted'),
      Status.rightOnly: ('added', 'Added'),
    };
    final file = s.shown;
    String at(int side, bool present) => present ? s.fullPath(side, file!) : '/dev/null';
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
        width: 260,
        child: Glass(
          solid: true,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 10, 8),
              child: Text(nodes == null ? 'Reading…' : '${files.length} changed file${files.length == 1 ? '' : 's'}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            ),
            if (names != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 10, 8),
                // Each on its own line, and whole on hover: branch names run long.
                child: Tooltip(
                  message: '${names.$1}\n→ ${names.$2}',
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    for (final name in [names.$1, '→ ${names.$2}'])
                      Text(name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: faintInk(context))),
                  ]),
                ),
              ),
            const Divider(height: 1),
            Expanded(
              child: ListView.builder(
                primary: false,
                itemExtent: 40,
                itemCount: files.length,
                itemBuilder: (_, i) {
                  final n = files[i];
                  final (change, word) = marks[n.status]!;
                  final folder = n.path.length > n.name.length ? n.path.substring(0, n.path.length - n.name.length - 1) : '';
                  return Material(
                    color: file?.path == n.path ? brandBlue.withValues(alpha: 0.22) : Colors.transparent,
                    child: InkWell(
                      onTap: () => choose(n),
                      child: Tooltip(
                        message: '$word: ${n.path}',
                        waitDuration: const Duration(milliseconds: 600),
                        child: Padding(
                          padding: const EdgeInsets.only(left: 14, right: 10),
                          child: Row(children: [
                            changeMark(context, change),
                            Expanded(
                              child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(n.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                                    if (folder.isNotEmpty)
                                      Text(folder,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(fontSize: 11, color: faintInk(context))),
                                  ]),
                            ),
                          ]),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ]),
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: file == null
            ? Center(child: Text(nodes == null ? 'Reading…' : 'No changed files'))
            : ComparisonView(at(0, file.status != Status.rightOnly), at(1, file.status != Status.leftOnly),
                key: ValueKey((s.turn, s.paths[0], s.paths[1], file.path)), embedded: true, sides: names),
      ),
    ]);
  }

  Future<void> contextMenu(FolderNode node, int side, bool present, Offset at) async {
    controller.select(node);
    final s = ref.read(provider), both = s.both;
    PopupMenuItem<VoidCallback> item(String label, IconData icon, bool enabled, VoidCallback action) => PopupMenuItem(
        value: action,
        enabled: enabled,
        height: 32,
        child: Row(children: [Icon(icon, size: 17), const SizedBox(width: 10), Text(label)]));
    final screen = Overlay.of(context).context.findRenderObject() as RenderBox;
    final action = await showMenu<VoidCallback>(
      context: context,
      position: RelativeRect.fromRect(screen.globalToLocal(at) & Size.zero, Offset.zero & screen.size),
      constraints: const BoxConstraints(minWidth: 220),
      items: [
        if (!node.isDirectory) item('Open in New Tab', Icons.open_in_new, true, () => openFile(node)),
        // As in a file comparison, only away from the side that was clicked.
        side == 0
            ? item('Copy Right', Icons.east, both && present, () => copy(true))
            : item('Copy Left', Icons.west, both && present, () => copy(false)),
        item('Remove…', Icons.delete_outline, present && !s.fromGit, () => delete(node, side)),
        item('Copy Path', Icons.content_copy, present,
            () => Clipboard.setData(ClipboardData(text: s.fullPath(side, node)))),
        const PopupMenuDivider(),
        item('Refresh', Icons.refresh, true, controller.refresh),
      ],
    );
    if (mounted) action?.call();
  }

  static String sizeText(int bytes) => bytes < 1024
      ? '$bytes B'
      : bytes < 1024 * 1024 ? '${(bytes / 1024).toStringAsFixed(1)} KB' : '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';

  static String timeText(DateTime t) {
    String two(int n) => '$n'.padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
  }

  /// Size and date of a file, or how many files differ inside a folder.
  List<Widget> details(FolderState s, FolderNode n, int side) {
    final faint = TextStyle(fontSize: 11, color: faintInk(context));
    if (n.isDirectory) {
      if (!s.both || n.status != Status.different || n.differing == 0) return const [];
      return [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
          decoration: BoxDecoration(color: Colors.orange.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(9)),
          child: Text(n.differing == 1 ? '1 file differs' : '${n.differing} files differ', style: const TextStyle(fontSize: 11)),
        ),
      ];
    }
    final facts = side == 0 ? n.left : n.right;
    if (facts == null) return const [];
    // Of two versions the later one stands out, where the shown times tell them apart.
    final other = side == 0 ? n.right : n.left;
    final newer = other != null && facts.$2.isAfter(other.$2) && timeText(facts.$2) != timeText(other.$2);
    return columns(
        Text(sizeText(facts.$1), textAlign: TextAlign.right, style: faint),
        Text(timeText(facts.$2),
            textAlign: TextAlign.right,
            maxLines: 1,
            style: newer && n.status == Status.different
                ? faint.copyWith(fontWeight: FontWeight.w700, color: Theme.of(context).colorScheme.onSurface)
                : faint));
  }

  /// The places of size and date, in the headings and in every row.
  static List<Widget> columns(Widget size, Widget date) =>
      [SizedBox(width: 70, child: size), SizedBox(width: 124, child: date)];

  /// The names above the columns of one pane.
  Widget headings(FolderState s, int side) {
    final style = TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: faintInk(context));
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: s.paths[side] == null
            ? null
            : LayoutBuilder(
                builder: (_, box) => Row(children: [
                      Expanded(child: Text('Name', style: style)),
                      if (box.maxWidth > 360)
                        ...columns(Text('Size', textAlign: TextAlign.right, style: style),
                            Text('Modified', textAlign: TextAlign.right, style: style)),
                    ])),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(provider.select((s) => s.problem), (_, problem) {
      if (problem == null) return;
      controller.problemTold();
      showMessage(context, problem);
    });
    ref.listen(dropProvider, (_, drop) {
      if (drop != null && TabScope.takes(context, drop)) dropped(drop);
    });
    final s = ref.watch(provider), list = s.visible;
    final FolderState(:nodes, :paths, :both, :names, :listChanges) = s;
    final differing = nodes?.where((n) => n.status != Status.same).length;
    final files = nodes?.fold(0, (sum, n) => sum + n.differing) ?? 0;
    final ink = Theme.of(context).colorScheme.onSurface;
    final colors = {
      Status.same: ink.withValues(alpha: 0.45),
      Status.different: Colors.orange,
      Status.leftOnly: Colors.red,
      Status.rightOnly: Colors.green,
    };
    // The mark between the panes says how the two sides of a row relate.
    const marks = {
      Status.same: (Icons.drag_handle, 'Same'),
      Status.different: (Icons.compare_arrows, 'Different'),
      Status.leftOnly: (Icons.chevron_left, 'Left only'),
      Status.rightOnly: (Icons.chevron_right, 'Right only'),
    };

    /// One pane's half of a row; blank where that side does not have the item.
    Widget cell(FolderNode n, int depth, int side, bool present) => Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => tap(n, present: present),
            onSecondaryTapDown: (d) => contextMenu(n, side, present, d.globalPosition),
            child: Container(
              height: rowHeight,
              color: paths[side] == null
                  ? null
                  : !present
                      ? Colors.grey.withValues(alpha: 0.1)
                      : !both || n.status == Status.same ? null : colors[n.status]!.withValues(alpha: Theme.of(context).brightness == Brightness.dark ? 0.2 : 0.12),
              padding: EdgeInsets.only(left: 12 + depth * 18, right: 12),
              child: !present
                  ? null
                  : LayoutBuilder(
                      builder: (_, box) => Row(children: [
                        Icon(
                            n.isDirectory
                                ? (s.expanded.contains(n.path) ? Icons.folder_open : Icons.folder)
                                : Icons.description_outlined,
                            size: 17,
                            color: n.isDirectory ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.75) : ink.withValues(alpha: 0.5)),
                        const SizedBox(width: 8),
                        Expanded(
                            child: Text(n.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 13,
                                    // What is the same steps back.
                                    color: both && n.status == Status.same ? ink.withValues(alpha: 0.6) : ink))),
                        // The name goes first when there is little room.
                        if (box.maxWidth > 360) ...details(s, n, side),
                      ]),
                    ),
            ),
          ),
        );

    /// The mark between the panes: what became of this row.
    Widget badge(Status status) {
      final (icon, tip) = marks[status]!;
      final color = colors[status]!;
      return Tooltip(
        message: tip,
        child: Center(
          child: Container(
            width: 26,
            height: 18,
            decoration: BoxDecoration(
                color: status == Status.same ? null : color.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(9)),
            child: Icon(icon, size: 15, color: color),
          ),
        ),
      );
    }

    return GlassScaffold(
      title: names == null ? [for (final p in paths) if (p != null) baseName(p)].join(' ↔ ') : '${names.$1} ↔ ${names.$2}',
      body: Column(children: [
        Toolbar(
          status: listChanges && both
              ? null
              : differing == null
              ? 'Reading…'
              : !both
                  ? 'Choose a folder on the other side to compare'
                  : differing == 0
                      ? 'Folders match'
                      // Empty folders and links can differ without any file doing so.
                      : files == 0 ? '$differing items differ' : files == 1 ? '1 file differs' : '$files files differ',
          statusIcon: both && !listChanges && differing == 0 ? const Icon(Icons.check_circle, size: 15, color: Colors.green) : null,
          groups: [
            if (both)
              [
                toggleTool('Changed files', Icons.difference_outlined, listChanges, toggleList),
                if (!listChanges)
                  toggleTool('Only differences', Icons.filter_list, s.onlyDifferences,
                      controller.toggleOnlyDifferences),
              ],
            if (both && !listChanges) [
              textTool('Copy Left', () => copy(false), icon: Icons.west, color: sideColor(context, 1)),
              textTool('Copy Right', () => copy(true), icon: Icons.east, iconAfter: true, color: sideColor(context, 0)),
            ],
            [
              iconTool(Icons.refresh, 'Refresh', controller.refresh),
              if (both && !s.fromGit) ...[
                iconTool(Icons.swap_horiz, 'Swap sides', () async {
                  if (await mayLeave()) await controller.swap();
                }),
                menuTool('Sync', Icons.sync, 'Make one folder like the other', [
                  ('Make right like left…', null, () => sync(true)),
                  ('Make left like right…', null, () => sync(false)),
                ]),
              ],
            ],
            [
              const SizedBox(width: 8),
              const Icon(Icons.visibility_off_outlined, size: 16),
              const SizedBox(width: 6),
              Tooltip(
                message: 'Names to leave out, such as *.log, build/',
                child: SizedBox(
                  width: 190,
                  child: TextField(
                    controller: filter,
                    style: const TextStyle(fontSize: 13),
                    decoration: const InputDecoration(hintText: 'Hide *.log, build/', border: InputBorder.none, isDense: true),
                    onChanged: controller.hide,
                  ),
                ),
              ),
            ],
          ],
        ),
        if (listChanges && both) Expanded(child: changedFiles(s)) else ...[
        PathBar(paths, what: 'folder', gap: gutterWidth, onPick: pick, onRefresh: (_) => controller.refresh()),
        Expanded(
          child: Glass(
            solid: true,
            child: Stack(children: [
              Positioned.fill(
                child: Center(
                    child: Container(
                        width: gutterWidth, decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                      colors: [brandBlue.withValues(alpha: 0.16), brandViolet.withValues(alpha: 0.16)])))),
              ),
              Column(children: [
              SizedBox(height: 28, child: Row(children: [headings(s, 0), const SizedBox(width: gutterWidth), headings(s, 1)])),
              const Divider(height: 1),
              Expanded(child: ListView.builder(
                itemExtent: rowHeight,
                itemCount: list.length,
                itemBuilder: (context, i) {
                  final (n, depth) = list[i];
                  final left = n.status != Status.rightOnly, right = n.status != Status.leftOnly;
                  // A folder listed on its own has nothing to differ from.
                  return Container(
                      foregroundDecoration: s.selected == n.path
                          ? BoxDecoration(
                              color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.08),
                              border: Border.symmetric(
                                  horizontal: BorderSide(color: Theme.of(context).colorScheme.primary, width: 1.5)))
                          : null,
                      child: Row(children: [
                        cell(n, depth, 0, left),
                        SizedBox(
                            width: gutterWidth,
                            child: both ? badge(n.status) : null),
                        cell(n, depth, 1, right),
                      ]),
                  );
                },
              )),
              ]),
            ]),
          ),
        ),
        ],
      ]),
    );
  }
}
