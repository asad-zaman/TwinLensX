import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/compare_controller.dart';
import '../../application/settings.dart';
import '../../domain/comparison.dart';
import '../shared/theme.dart';
import '../shared/toolbar.dart';
import 'compare_interaction.dart';

/// The strip of actions above two files, with how many differences there are.
class CompareToolbar extends ConsumerWidget {
  const CompareToolbar(this.hands,
      {super.key,
      required this.dirty,
      required this.onSave,
      required this.onRefresh,
      required this.onOutline,
      required this.onExport,
      this.switchView});
  final CompareInteraction hands;
  final bool dirty;
  final VoidCallback onSave, onRefresh, onOutline, onExport;

  /// A button for the other way to look at these files.
  final (String, VoidCallback)? switchView;

  /// What is not needed on every comparison.
  Widget moreMenu(WidgetRef ref) {
    final code = ref.watch(codeViewProvider), change = ref.read(codeViewProvider.notifier);
    return menuTool('', Icons.more_horiz, 'More', [
      ('Wrap long lines', code.wrap, () => change.change(wrap: !code.wrap)),
      ('Show spaces and tabs', code.spaces, () => change.change(spaces: !code.spaces)),
      ('', null, () {}),
      ('Larger text', null, change.larger),
      ('Smaller text', null, change.smaller),
      ('Usual text size', null, change.usual),
      ('', null, () {}),
      ('Export report', null, onExport),
    ]);
  }

  /// How many differences add, change or remove lines.
  Widget tallies(Comparison comparison) {
    final (:changed, :added, :removed) = comparison.tally;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (changed > 0) tally(Colors.orange, changed, 'changed'),
      if (added > 0) tally(Colors.green, added, 'only on the right'),
      if (removed > 0) tally(Colors.red, removed, 'only on the left'),
    ]);
  }

  Widget ignoreMenu(Comparison comparison) {
    final now = comparison.ignore, active = now.active;
    return menuTool(active == 0 ? 'Ignore' : 'Ignore ($active)', Icons.filter_alt_outlined, 'What does not count as a difference', [
      ('Ignore whitespace', now.whitespace, () => hands.ignore(now.change(whitespace: !now.whitespace))),
      ('Ignore blank lines', now.blankLines, () => hands.ignore(now.change(blankLines: !now.blankLines))),
      ('Ignore case, except in quotes', now.letterCase, () => hands.ignore(now.change(letterCase: !now.letterCase))),
      // Without a known language there is no telling what a comment is.
      if (comparison.language != null)
        ('Ignore comments', now.comments, () => hands.ignore(now.change(comments: !now.comments))),
    ]);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(compareProvider(hands.request)), comparison = s.comparison;
    final hunks = comparison.hunks;
    final (first, last) = s.selection;
    final at = s.hasSelection ? comparison.rows[s.selected].hunk : null;
    final count = hunks.isEmpty
        ? (s.files[0].text == s.files[1].text ? 'No differences' : 'Only ignored differences')
        : '${at == null ? '' : '${at + 1} of '}${hunks.length} difference${hunks.length == 1 ? '' : 's'}';
    return Toolbar(
      status: [
        count,
        if (last > first) '${last - first + 1} lines selected',
        ?hands.request.converted?.note,
      ].join('  ·  '),
      statusIcon: hunks.isEmpty ? const Icon(Icons.check_circle, size: 15, color: Colors.green) : null,
      details: hunks.isEmpty ? null : tallies(comparison),
      groups: [
        [
          iconTool(Icons.keyboard_arrow_up, 'Previous difference', () => hands.jump(-1)),
          iconTool(Icons.keyboard_arrow_down, 'Next difference', () => hands.jump(1)),
        ],
        if (!s.readOnly) [
          textTool('Move Left', () => hands.moveSelection(1),
              icon: Icons.west, color: sideColor(context, 1), tip: 'Drag or Shift-click to select several lines'),
          textTool('Move Right', () => hands.moveSelection(0),
              icon: Icons.east, color: sideColor(context, 0), iconAfter: true, tip: 'Drag or Shift-click to select several lines'),
        ],
        if (!s.readOnly) [
          iconTool(Icons.undo, 'Undo', s.history.isEmpty && s.editing == null ? null : hands.undo),
          iconTool(Icons.save_outlined, 'Save', onSave, strong: dirty),
        ],
        [
          iconTool(Icons.refresh, 'Refresh', onRefresh),
          iconTool(Icons.swap_horiz, 'Swap sides', hands.swap),
        ],
        [
          iconTool(Icons.search, 'Find', hands.openFind),
          if (!s.readOnly) iconTool(Icons.account_tree_outlined, 'Outline', onOutline),
          iconTool(s.hideSame ? Icons.unfold_more : Icons.unfold_less,
              s.hideSame ? 'Show all lines' : 'Hide unchanged lines', hands.toggleFolding),
          ignoreMenu(comparison),
          moreMenu(ref),
        ],
        if (switchView case (final label, final act)?) [textTool(label, act, icon: Icons.table_chart_outlined)],
      ],
    );
  }
}
