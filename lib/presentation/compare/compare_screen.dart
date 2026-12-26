import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/compare_controller.dart';
import '../../application/compare_state.dart';
import '../../application/documents.dart';
import '../../application/services.dart';
import '../../application/settings.dart';
import '../../application/workspace.dart';
import '../../domain/documents.dart';
import '../../domain/insight.dart';
import '../../domain/outline_entries.dart';
import '../../domain/paths.dart';
import '../../domain/repositories.dart';
import '../../domain/settings.dart';
import '../folder/folder_screen.dart';
import '../shared/dialogs.dart';
import '../shared/editors.dart';
import '../shared/picker.dart';
import '../shared/platform.dart';
import '../shared/scaffold.dart';
import '../shared/theme.dart';
import '../shared/toolbar.dart';
import '../shell/comparison_view.dart';
import 'compare_interaction.dart';
import 'compare_rows.dart';
import 'compare_toolbar.dart';
import 'panels.dart';
import 'start.dart';
import 'typing_pane.dart';

/// Two files side by side, or the page where they are chosen. It arranges the parts and
/// asks the user; comparing and editing happen in [CompareController].
class FileDiffScreen extends ConsumerStatefulWidget {
  const FileDiffScreen(this.left, this.right, {super.key, this.embedded = false, this.sides, this.converted, this.reread, this.switchView});

  /// Reads files that were converted again.
  final VoidCallback? reread;

  /// Text made from files that are not text. It can be read and compared, not edited.
  final Converted? converted;

  /// A button for the other way to look at these files.
  final (String, VoidCallback)? switchView;

  /// Shown inside another screen, which does the picking and takes the dropped files.
  final bool embedded;

  /// Shown above the panes instead of the folders, such as branch names.
  final (String, String)? sides;

  /// A side without a path starts blank, for picking a file or pasting text.
  final String? left, right;
  @override
  ConsumerState<FileDiffScreen> createState() => _FileDiffState();
}

class _FileDiffState extends ConsumerState<FileDiffScreen> implements Editor {
  late final request =
      CompareRequest(widget.left, widget.right, converted: widget.converted, sides: widget.sides);
  late final provider = compareProvider(request);
  late final hands = CompareInteraction(ref, context, request);
  late final editors = ref.read(editorsProvider);
  CompareState get now => ref.read(provider);
  CompareController get controller => ref.read(provider.notifier);

  // The text boxes of the sides that have no file.
  final boxes = [TextEditingController(), TextEditingController()];
  final boxScrolls = [ScrollController(), ScrollController()];
  final boxKeys = [GlobalKey(), GlobalKey()];
  // Compares typed text once both panes have some and the typing stops.
  Timer? comparePause;

  @override
  String get name => now.name;
  @override
  bool get dirty => controller.dirty;

  @override
  void initState() {
    super.initState();
    editors.add(this);
    // Shortcuts that would take keys away from the search boxes depend on this.
    hands.queryFocus.addListener(() => setState(() {}));
    hands.lineFocus.addListener(() => setState(() {}));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) hands.jumpToFirst();
    });
  }

  @override
  void dispose() {
    editors.remove(this);
    comparePause?.cancel();
    hands.dispose();
    for (final part in [...boxes, ...boxScrolls]) {
      part.dispose();
    }
    super.dispose();
  }

  // --- Files ---

  /// Files dragged onto the window while this comparison is in front.
  Future<void> dropped(Drop drop) async {
    if (drop.paths.length < 2) return load(drop.side, drop.paths.first);
    final [left, right, ...] = drop.paths;
    final kind = ref.read(viewKindProvider)(left, right);
    if (kind == ViewKind.mixed) return showMessage(context, 'Drop two files or two folders, not one of each.');
    if (kind != ViewKind.folder && now.paths.every((p) => p == null) && boxes.every((b) => b.text.isEmpty)) {
      await load(0, left);
      if (mounted) await load(1, right);
      return;
    }
    ref.read(recentProvider.notifier).add(left, right);
    ref.read(workspaceProvider.notifier).open(left, right);
  }

  void openRecent(RecentPair pair) {
    if (ref.read(viewKindProvider)(pair.left, pair.right) == ViewKind.mixed) return;
    ref.read(recentProvider.notifier).add(pair.left, pair.right);
    replaceScreen(context, ComparisonView(pair.left, pair.right));
  }

  Future<void> pick(int side) async {
    hands.commit();
    final paths = now.paths;
    final path = await pickPath(context, ref, [paths[side], ...paths].whereType<String>().firstOrNull);
    if (path != null && mounted) await load(side, path);
  }

  /// Puts a file, or a folder, on one side.
  Future<void> load(int side, String path) async {
    hands.commit();
    if (now.unsaved(side) &&
        !await confirm(context, 'Your unsaved changes to ${baseName(now.paths[side]!)} will be lost.', 'Open Another')) {
      return;
    }
    if (!mounted) return;
    final kindOf = ref.read(viewKindProvider);
    if (kindOf(path, null) == ViewKind.folder) return pickFolder(side, path);
    final other = now.paths[1 - side];
    final (left, right) = side == 0 ? (path, other) : (other, path);
    if (other != null && (now.readOnly || kindOf(left, right) != ViewKind.text)) {
      ref.read(recentProvider.notifier).add(left!, right!);
      return replaceScreen(context, ComparisonView(left, right));
    }
    try {
      controller.load(side, path);
    } catch (e) {
      return showMessage(context, '$e');
    }
    boxes[side].clear();
    if (!now.editingText) showComparison();
  }

  /// Lists the folder at once; the other side can be chosen there.
  Future<void> pickFolder(int side, String path) async {
    final other = 1 - side;
    if (now.paths[other] != null) return showMessage(context, notBoth);
    if (boxes[other].text.isNotEmpty &&
        !await confirm(context, 'The text in the other pane will be dropped.', 'Open Folder')) {
      return;
    }
    if (mounted) await replaceScreen(context, FolderScreen(side == 0 ? path : null, side == 1 ? path : null));
  }

  /// Reads the files again, for changes made outside this window: both, or only [side].
  Future<void> refresh([int? side]) async {
    if (now.readOnly) return widget.reread?.call();
    hands.commit();
    final sides = [for (final i in side == null ? [0, 1] : [side]) if (now.paths[i] != null) i];
    if (sides.isEmpty) return;
    if (sides.any(now.unsaved) &&
        !await confirm(context, 'Reload from disk? Your unsaved changes will be lost.', 'Reload')) {
      return;
    }
    if (mounted) controller.reload(sides, forget: side == null);
  }

  @override
  Future<bool> save() async {
    if (now.editingText) compareTyped();
    hands.commit();
    try {
      controller.save();
      return true;
    } on FileProblem catch (e) {
      await showMessage(context, '$e');
      return false;
    }
  }

  Future<void> exportReport() async {
    hands.commit();
    final String path;
    try {
      path = controller.exportReport();
    } on FileProblem catch (e) {
      return showMessage(context, '$e');
    }
    if (await confirm(context, 'Report saved to\n$path', 'Open') && mounted) {
      await ref.read(systemServicesProvider).openFile(path);
    }
  }

  void toggleOutline() {
    final empty = ref.read(outlineProvider(request)).isEmpty;
    if (!now.outlineWanted || !empty) controller.toggleOutline();
    if (now.outlineWanted && empty) showMessage(context, 'There is nothing to list in this file.');
  }

  // --- Typed and pasted text ---

  /// Leaves the text boxes and compares what they hold.
  void compareTyped() {
    comparePause?.cancel();
    if (controller.compareTyped([for (final b in boxes) b.text])) showComparison();
  }

  void showComparison() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        hands.focus.requestFocus();
        controller.deselect();
        hands.jumpToFirst();
      });

  /// A paste adds many characters at once; with both sides filled it compares straight away.
  void typed(int side, String before, String text) {
    // What was inserted, even where it replaced a longer selection.
    var start = 0, end = 0;
    while (start < before.length && start < text.length && before[start] == text[start]) {
      start++;
    }
    while (end < before.length - start && end < text.length - start && before[before.length - 1 - end] == text[text.length - 1 - end]) {
      end++;
    }
    final pasted = text.length - start - end > 1;
    final other = 1 - side;
    final ready = text.isNotEmpty && (!now.typing[other] || boxes[other].text.isNotEmpty);
    comparePause?.cancel();
    if (text.isNotEmpty) controller.begin();
    if (pasted && ready) return compareTyped();
    setState(() {});
    if (ready) {
      comparePause = Timer(const Duration(milliseconds: 1500), () {
        if (mounted) compareAndKeepTyping(side);
      });
    }
  }

  /// Shows the comparison with the cursor where it was, so typing can go on.
  void compareAndKeepTyping(int side) {
    final box = boxes[side];
    final at = box.selection.isValid ? box.selection.extentOffset : box.text.length;
    // A line just started has nowhere to go yet; wait for its first character.
    if (at == box.text.length && box.text.endsWith('\n')) return;
    final before = box.text.substring(0, at).split('\n');
    compareTyped();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Runs after the jump to the first difference, so the cursor wins.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) hands.startEdit(now.comparison.rowOf(side, before.length - 1), side, before.last.length);
      });
      WidgetsBinding.instance.scheduleFrame();
    });
  }

  // --- Drawing ---

  Widget framed(String title, Widget body) => widget.embedded ? body : GlassScaffold(title: title, body: body);

  Widget staleBar() => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Glass(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
          child: Row(children: [
            const Icon(Icons.sync_problem, size: 17, color: Colors.orange),
            const SizedBox(width: 8),
            const Expanded(child: Text('Another program changed a file you are editing here.', style: TextStyle(fontSize: 12))),
            textTool('Reload', refresh),
            textTool('Keep mine', controller.keepMine),
          ]),
        ),
      );

  Widget pathBar(CompareState s) {
    final facts = ref.watch(factsProvider(request)), sides = s.sides;
    return PathBar(
      // /dev/null stands for a file that one side does not have.
      [for (final p in s.paths) p != null && isNoFile(p) ? null : p],
      gap: CompareInteraction.gutterWidth,
      trailing: s.editingText ? 0 : 18,
      notes: sides == null ? null : [sides.$1, sides.$2],
      facts: facts,
      factsDiffer: facts[0] != null && facts[1] != null && facts[0] != facts[1],
      onPick: widget.embedded ? null : pick,
      onRefresh: s.editingText || s.readOnly ? null : refresh,
    );
  }

  /// One side while the comparison is not on screen: a text box, or the file already chosen.
  Widget pane(CompareState s, int side) {
    final code = ref.watch(codeViewProvider);
    return s.typing[side]
        ? TypingPane(side,
            box: boxes[side],
            boxKey: boxKeys[side],
            scroll: boxScrolls[side],
            code: code,
            starting: s.starting,
            onTyped: (before, text) => typed(side, before, text),
            onPick: () => pick(side))
        : WaitingPane(s.comparison, side,
            code: code, isText: controller.isText(s.paths[side] ?? ''), textStart: hands.textStart);
  }

  Widget findBar(CompareState s) => FindBar(
        query: hands.query,
        queryFocus: hands.queryFocus,
        line: hands.lineNumber,
        lineFocus: hands.lineFocus,
        count: s.hits.length,
        current: s.hit,
        onChanged: () => controller.search(hands.query.text),
        onStep: hands.step,
        onLine: hands.goToLine,
        onClose: hands.closeFind,
      );

  Widget outlinePanel(CompareState s, List<OutlineEntry> entries) => SizedBox(
        width: 220,
        child: OutlinePanel(
          title: outlineTitle(s.paths[1] ?? s.paths[0] ?? 'pasted.sql'),
          entries: entries,
          changedOnly: s.outlineChangedOnly,
          onToggle: controller.toggleOutlineChangedOnly,
          onPick: (e) => hands.showLine(e.side, e.symbol.line),
        ),
      );

  Map<ShortcutActivator, VoidCallback> shortcuts(CompareState s) {
    final comparing = !s.editingText;
    final free = comparing && !hands.queryFocus.hasFocus && !hands.lineFocus.hasFocus;
    return {
      command(LogicalKeyboardKey.keyS): save,
      if (comparing) ...{
        command(LogicalKeyboardKey.keyF): hands.openFind,
        command(LogicalKeyboardKey.keyL): () => hands.openFind(true),
        command(LogicalKeyboardKey.keyG): () => hands.step(1),
        command(LogicalKeyboardKey.keyR): refresh,
      },
      if (free) ...{
        command(LogicalKeyboardKey.keyZ): hands.undo,
        command(LogicalKeyboardKey.keyA): hands.selectAll,
      },
      // While a line is being edited, copy and paste belong to its text box.
      if (free && s.editing == null) ...{
        command(LogicalKeyboardKey.keyC): () => hands.copyText(now.activeSide),
        command(LogicalKeyboardKey.keyV): () => hands.paste(now.activeSide),
      },
      command(LogicalKeyboardKey.arrowDown, alt: true): () => hands.jump(1),
      command(LogicalKeyboardKey.arrowUp, alt: true): () => hands.jump(-1),
      command(LogicalKeyboardKey.arrowRight, alt: true): () => hands.moveSelection(0),
      command(LogicalKeyboardKey.arrowLeft, alt: true): () => hands.moveSelection(1),
    };
  }

  List<Widget> comparing(CompareState s, bool dirty) {
    // Hidden by itself where the file has nothing to list.
    final listed = s.outlineWanted && !s.readOnly ? ref.watch(outlineProvider(request)) : const <OutlineEntry>[];
    return [
      CompareToolbar(hands,
          dirty: dirty,
          onSave: save,
          onRefresh: refresh,
          onOutline: toggleOutline,
          onExport: exportReport,
          switchView: widget.switchView),
      if (s.stale) staleBar(),
      if (s.finding) findBar(s),
      Expanded(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (listed.isNotEmpty) ...[outlinePanel(s, listed), const SizedBox(width: 8)],
          Expanded(child: Column(children: [pathBar(s), Expanded(child: CompareRows(hands))])),
        ]),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(provider.select((s) => s.problem), (_, problem) {
      if (problem == null) return;
      controller.problemTold();
      showMessage(context, problem);
    });
    ref.listen(dropProvider, (_, drop) {
      if (drop != null && !widget.embedded && TabScope.takes(context, drop)) dropped(drop);
    });
    final s = ref.watch(provider), error = s.error;
    if (error != null) {
      final binary = error.endsWith('binary file');
      return framed(s.name, Center(child: Text(binary ? '$error. Binary files are not compared line by line.' : error)));
    }
    final dirty = this.dirty;
    return PopScope(
      canPop: !dirty,
      onPopInvokedWithResult: (popped, _) async {
        if (popped) return;
        final navigator = Navigator.of(context);
        if (await confirmDiscard(context, this)) navigator.pop();
      },
      child: CallbackShortcuts(
        bindings: shortcuts(s),
        child: Focus(
          focusNode: hands.focus,
          autofocus: true,
          child: framed(
            dirty ? '${s.name} • Unsaved' : s.name,
            Column(children: [
              if (s.starting)
                Expanded(
                    child: StartView(
                        cards: [pane(s, 0), pane(s, 1)], recent: ref.watch(recentProvider), onOpen: openRecent))
              else if (s.editingText) ...[
                pathBar(s),
                Expanded(
                  child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Expanded(child: pane(s, 0)),
                    const SizedBox(width: CompareInteraction.gutterWidth),
                    Expanded(child: pane(s, 1)),
                  ]),
                ),
              ] else
                ...comparing(s, dirty),
            ]),
          ),
        ),
      ),
    );
  }
}
