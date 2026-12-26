import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/merge_controller.dart';
import '../../application/settings.dart';
import '../../domain/merge.dart';
import '../../domain/repositories.dart';
import '../../domain/settings.dart';
import '../../domain/text_file.dart';
import '../shared/code_line.dart';
import '../shared/dialogs.dart';
import '../shared/editors.dart';
import '../shared/platform.dart';
import '../shared/scaffold.dart';
import '../shared/theme.dart';
import '../shared/toolbar.dart';

/// The three versions above, the result below.
class MergeScreen extends ConsumerStatefulWidget {
  const MergeScreen(this.request, {super.key});
  final MergeRequest request;

  @override
  ConsumerState<MergeScreen> createState() => _MergeState();
}

class _MergeState extends ConsumerState<MergeScreen> implements Editor {
  late final provider = mergeProvider(widget.request);
  late final editors = ref.read(editorsProvider);
  MergeController get controller => ref.read(provider.notifier);

  DateTime lastTap = DateTime(0);
  final views = [ScrollController(), ScrollController(), ScrollController()];
  final output = ScrollController();
  final focus = FocusNode();

  @override
  String get name => ref.read(provider).name;
  @override
  bool get dirty => ref.read(provider).dirty;

  @override
  void initState() {
    super.initState();
    editors.add(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) jump(0);
    });
  }

  @override
  void dispose() {
    editors.remove(this);
    output.dispose();
    for (final v in views) {
      v.dispose();
    }
    focus.dispose();
    super.dispose();
  }

  static const barHeight = 40.0, labelHeight = 24.0, endHeight = 6.0;

  /// Marker lines are shown as bars, so rows differ in height: where each starts.
  static List<double> measure(MergeState s, CodeView code) {
    final special = {
      for (final c in s.conflicts) ...{c.start: barHeight + labelHeight, c.mid: labelHeight, c.end: endHeight}
    };
    final tops = <double>[0];
    for (var i = 0; i < s.lines.length; i++) {
      tops.add(tops.last + (special[i] ?? code.rowHeight));
    }
    return tops;
  }

  void jump(int direction) {
    if (!output.hasClients) return;
    final to = controller.jump(direction);
    if (to == null) return;
    final code = ref.read(codeViewProvider), top = measure(ref.read(provider), code)[to.start];
    output.jumpTo((top - 3 * code.rowHeight).clamp(0, output.position.maxScrollExtent));
    showOrigin();
  }

  /// Brings the current conflict into view in the three files above.
  void showOrigin() {
    final s = ref.read(provider), rowHeight = ref.read(codeViewProvider).rowHeight;
    if (s.current >= s.origins.length) return;
    final from = s.origins[s.current];
    for (final (i, range) in [from.local, from.base, from.remote].indexed) {
      final view = views[i];
      if (view.hasClients) view.jumpTo(((range.$1 - 3) * rowHeight).clamp(0, view.position.maxScrollExtent));
    }
  }

  void resolve(int conflict, Choice choice) {
    controller.resolve(conflict, choice);
    // The list has its new length only after it is drawn.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) jump(0);
    });
  }

  Future<void> editLine(int index) async {
    final field = TextEditingController(text: TextFile.content(ref.read(provider).lines[index]));
    final style = ref.read(codeViewProvider).style;
    final answer = await showDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
              title: const Text('Edit line'),
              content: SizedBox(
                  width: 800,
                  child: TextField(controller: field, autofocus: true, minLines: 3, maxLines: 16, style: style)),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c, 'delete'), child: const Text('Delete line')),
                TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
                FilledButton(onPressed: () => Navigator.pop(c, 'apply'), child: const Text('Apply')),
              ],
            ));
    if (answer != null && mounted) controller.editLine(index, answer == 'delete' ? null : field.text);
  }

  @override
  Future<bool> save() async {
    final s = ref.read(provider);
    if (s.error != null) return false;
    if (s.conflicts.isNotEmpty &&
        !await confirm(context, 'Conflicts are still unresolved. Saving keeps the markers, and the merge is reported as not finished.', 'Save Anyway')) {
      return false;
    }
    if (!mounted) return false;
    try {
      controller.save();
      return true;
    } on FileProblem catch (e) {
      await showMessage(context, '$e');
      return false;
    }
  }

  static const colors = [brandBlue, Colors.blueGrey, brandViolet];
  double get strength => Theme.of(context).brightness == Brightness.dark ? 1.5 : 1;

  Widget source(MergeState s, CodeView code, int which, String title) {
    final file = s.sources[which];
    final ranges = [
      for (final o in s.origins) [o.local, o.base, o.remote][which]
    ];
    Color? tint(int i) {
      final n = ranges.indexWhere((r) => i >= r.$1 && i < r.$2);
      return n < 0 ? null : colors[which].withValues(alpha: (n == s.current ? 0.24 : 0.1) * strength);
    }

    return Expanded(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 12, 6),
            child: Row(children: [
              Container(width: 8, height: 8, decoration: BoxDecoration(color: colors[which], shape: BoxShape.circle)),
              const SizedBox(width: 8),
              Flexible(
                  child: Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
            ])),
        Expanded(
            child: ListView.builder(
          controller: views[which],
          itemExtent: code.rowHeight,
          itemCount: file.lines.length,
          itemBuilder: (context, i) => CodeLine(
              code: code,
              number: i + 1,
              color: tint(i),
              start: code.numberWidth(file.lines.length),
              spans: codeSpans(context, TextFile.content(file.lines[i]), s.sourceColors[which][i], marks: code.spaces)),
        )),
      ]),
    );
  }

  /// Stands where a conflict starts, with the ways to settle it.
  Widget head(int n, int count, {required bool current}) {
    Widget use(String label, Choice choice, Color color) => Padding(
          padding: const EdgeInsets.only(left: 8),
          child: FilledButton(
              onPressed: () => resolve(n, choice),
              style: FilledButton.styleFrom(
                  backgroundColor: color,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 28),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  visualDensity: VisualDensity.standard,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap),
              child: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
        );
    return Container(
      color: Colors.orange.withValues(alpha: current ? 0.24 : 0.12),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          const Icon(Icons.warning_amber_rounded, size: 18, color: Colors.orange),
          const SizedBox(width: 8),
          Text('Conflict ${n + 1} of $count', style: const TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w600, fontFeatures: [FontFeature.tabularFigures()])),
          const SizedBox(width: 12),
          use('Use Local', Choice.local, const Color(0xFF0B57E0)),
          use('Use Remote', Choice.remote, const Color(0xFF8416D6)),
          use('Use Both', Choice.both, const Color(0xFF4A4F78)),
        ]),
      ),
    );
  }

  /// Names the version whose lines follow, in its colour; says so where it has none.
  Widget label(String title, int which, {required bool current, required bool empty}) => Container(
        height: labelHeight,
        color: colors[which].withValues(alpha: (current ? 0.24 : 0.1) * strength),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: colors[which], shape: BoxShape.circle)),
          const SizedBox(width: 8),
          Expanded(
              child: Text(empty ? '$title removed these lines' : title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(provider), code = ref.watch(codeViewProvider);
    if (s.error != null) return GlassScaffold(title: s.name, body: Center(child: Text(s.error!)));
    final conflicts = s.conflicts, lines = s.lines;
    final left = conflicts.length;
    final tops = measure(s, code);
    // What each row is: a bar, or a line with its number in the finished file.
    final bars = <int, Widget>{
      for (final (n, c) in conflicts.indexed) ...{
        c.start: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: head(n, left, current: n == s.current)),
          label('LOCAL (yours)', 0, current: n == s.current, empty: c.mid == c.start + 1),
        ]),
        c.mid: label('REMOTE (theirs)', 2, current: n == s.current, empty: c.end == c.mid + 1),
        c.end: ColoredBox(color: Colors.orange.withValues(alpha: n == s.current ? 0.24 : 0.12)),
      }
    };
    final numbers = <int>[];
    var number = 0;
    for (var i = 0; i < lines.length; i++) {
      numbers.add(bars.containsKey(i) ? 0 : ++number);
    }
    Color? tint(int i) {
      for (final (n, c) in conflicts.indexed) {
        if (i < c.start || i > c.end) continue;
        return (i < c.mid ? brandBlue : brandViolet).withValues(alpha: (n == s.current ? 0.24 : 0.1) * strength);
      }
      return i == s.selected ? brandBlue.withValues(alpha: 0.12) : null;
    }

    return CallbackShortcuts(
      bindings: {
        command(LogicalKeyboardKey.keyS): save,
        command(LogicalKeyboardKey.keyZ): controller.undo,
        command(LogicalKeyboardKey.arrowDown, alt: true): () => jump(1),
        command(LogicalKeyboardKey.arrowUp, alt: true): () => jump(-1),
      },
      child: Focus(
        focusNode: focus,
        autofocus: true,
        child: GlassScaffold(
          title: 'Merge ${s.name}',
          body: Column(children: [
            Toolbar(
              status: left == 0 ? 'No conflicts left' : '$left conflict${left == 1 ? '' : 's'} left',
              statusIcon: left == 0
                  ? const Icon(Icons.check_circle, size: 15, color: Colors.green)
                  : const Icon(Icons.warning_amber_rounded, size: 15, color: Colors.orange),
              groups: [
                [
                  iconTool(Icons.keyboard_arrow_up, 'Previous conflict', () => jump(-1)),
                  iconTool(Icons.keyboard_arrow_down, 'Next conflict', () => jump(1)),
                ],
                [iconTool(Icons.undo, 'Undo', s.history.isEmpty ? null : controller.undo)],
                // Filled once there is nothing left to decide.
                [
                  if (left > 0 || !s.unsaved)
                    textTool('Save Merge', save, icon: Icons.save_outlined)
                  else
                    FilledButton.icon(
                        onPressed: save,
                        style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 30), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                        icon: const Icon(Icons.save_outlined, size: 17),
                        label: const Text('Save Merge')),
                ],
              ],
            ),
            Expanded(
              flex: 2,
              child: Glass(solid: true, child: Row(children: [
                source(s, code, 0, 'LOCAL (yours)'),
                const VerticalDivider(width: 6),
                source(s, code, 1, 'BASE (before both)'),
                const VerticalDivider(width: 6),
                source(s, code, 2, 'REMOTE (theirs)'),
              ])),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
              child: Row(children: [
                const Text('Result', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                const SizedBox(width: 10),
                Text('Double-click a line to edit it',
                    style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6))),
              ]),
            ),
            Expanded(
              flex: 3,
              // Keeps the first line clear of the rounded corners.
              child: Glass(solid: true, padding: const EdgeInsets.only(top: 6), child: ListView.builder(
                controller: output,
                itemExtentBuilder: (i, _) => i < lines.length ? tops[i + 1] - tops[i] : null,
                itemCount: lines.length,
                itemBuilder: (context, i) => bars[i] ?? GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (_) {
                    final again = s.selected == i && DateTime.now().difference(lastTap).inMilliseconds < 400;
                    lastTap = DateTime.now();
                    if (controller.select(i)) showOrigin();
                    if (again) editLine(i);
                  },
                  child: CodeLine(
                      code: code,
                      number: numbers[i],
                      start: code.numberWidth(lines.length),
                      color: tint(i),
                      spans: codeSpans(context, TextFile.content(lines[i]), s.colors[i], marks: code.spaces)),
                ),
              )),
            ),
          ]),
        ),
      ),
    );
  }
}
