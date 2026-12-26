import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// The strip of actions above a comparison. Each group sits in its own glass capsule.
class Toolbar extends StatelessWidget {
  const Toolbar({super.key, required this.groups, this.status, this.statusIcon, this.details});

  /// Before and after the status.
  final Widget? statusIcon, details;
  final List<List<Widget>> groups;
  final String? status;

  /// Every capsule in the strip, whatever it holds.
  static const height = 36.0;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        // The status stays level with the first row when the groups need two.
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              for (final group in groups)
                Glass(
                    radius: 20,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: SizedBox(height: height, child: Row(mainAxisSize: MainAxisSize.min, children: group))),
            ]),
          ),
          if (status != null)
            Glass(
                radius: 20,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: SizedBox(
                    height: height,
                    child: Center(
                        widthFactor: 1,
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          if (statusIcon != null) ...[statusIcon!, const SizedBox(width: 6)],
                          Text(status!, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                          if (details != null) ...[const SizedBox(width: 10), details!],
                        ])))),
        ]),
      );
}

/// [strong] fills the button, for the one action that is waiting to be done.
Widget iconTool(IconData icon, String tip, VoidCallback? onPressed, {bool strong = false}) =>
    (strong ? IconButton.filled : IconButton.new)(
        icon: Icon(icon, size: 19),
        tooltip: tip,
        onPressed: onPressed,
        padding: EdgeInsets.zero,
        style: IconButton.styleFrom(minimumSize: const Size(32, 32), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
        constraints: const BoxConstraints.tightFor(width: 34, height: 32));

Widget textTool(String text, VoidCallback onPressed, {IconData? icon, bool iconAfter = false, String tip = '', Color? color}) => Tooltip(
    message: tip,
    child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
            foregroundColor: color,
            shape: const StadiumBorder(), minimumSize: const Size(0, 30), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null && !iconAfter) ...[Icon(icon, size: 17), const SizedBox(width: 6)],
          Text(text),
          if (icon != null && iconAfter) ...[const SizedBox(width: 6), Icon(icon, size: 17)],
        ])));

/// Something that is on or off: filled while it is on.
Widget toggleTool(String text, IconData icon, bool on, VoidCallback onPressed) => Builder(builder: (context) {
      final colors = Theme.of(context).colorScheme;
      return Semantics(
          toggled: on,
          child: TextButton(
              onPressed: onPressed,
              style: TextButton.styleFrom(
                  backgroundColor: on ? colors.primary : null,
                  foregroundColor: on ? colors.onPrimary : colors.onSurface,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: const StadiumBorder(),
                  minimumSize: const Size(0, 30),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 17),
                const SizedBox(width: 6),
                Text(text),
              ])));
    });

/// A menu whose entries are switched on and off, or act at once when [on] is null.
/// An empty label draws a line. Without [text] the button is only its icon.
Widget menuTool(String text, IconData icon, String tip, List<(String label, bool? on, VoidCallback act)> items) =>
    PopupMenuButton<VoidCallback>(
      tooltip: tip,
      position: PopupMenuPosition.under,
      offset: const Offset(0, 8),
      onSelected: (act) => act(),
      itemBuilder: (_) => [
        for (final (label, on, act) in items)
          if (label.isEmpty) const PopupMenuDivider() else PopupMenuItem(
              value: act,
              height: 34,
              child: Row(children: [
                SizedBox(width: 26, child: on ?? false ? const Icon(Icons.check, size: 17) : null),
                Flexible(child: Text(label)),
              ])),
      ],
      child: text.isEmpty
          ? SizedBox(width: 34, height: 32, child: Icon(icon, size: 19))
          : Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 17),
          const SizedBox(width: 6),
          Text(text),
          const Icon(Icons.arrow_drop_down, size: 18),
        ]),
      ),
    );

/// The two paths above the panes: the file name, then as much of its folder as fits.
class PathBar extends StatelessWidget {
  const PathBar(this.paths,
      {super.key, this.gap = 8, this.trailing = 0, this.onRefresh, this.onPick, this.what = 'file', this.notes, this.facts, this.factsDiffer = false});

  /// Encoding and line endings, marked where the two sides differ.
  final List<String?>? facts;
  final bool factsDiffer;

  /// Replaces the folder after each file name.
  final List<String>? notes;

  /// What the buttons call a side: a file or a folder.
  final String what;

  /// Null for a side that holds no file.
  final List<String?> paths;

  /// Match the divider and overview strip below, so each path sits over its own pane.
  final double gap, trailing;

  /// When given, each path gets buttons that act on its own side.
  final ValueChanged<int>? onRefresh, onPick;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: 8, right: trailing),
        child: Row(children: [
          for (final (i, path) in paths.indexed) ...[
            if (i > 0) SizedBox(width: gap),
            Expanded(
                child: _PathLabel(path, note: notes?[i], fact: facts?[i], factDiffers: factsDiffer, actions: [
              if (onPick != null)
                (Icons.folder_open, 'Choose ${_side(i)} file or folder', () => onPick!(i)),
              if (onRefresh != null && path != null)
                (Icons.refresh, 'Refresh ${_side(i)} $what', () => onRefresh!(i)),
            ])),
          ]
        ]),
      );

  static String _side(int i) => i == 0 ? 'left' : 'right';
}

class _PathLabel extends StatelessWidget {
  const _PathLabel(this.path, {this.actions = const [], this.note, this.fact, this.factDiffers = false});
  final String? fact;
  final bool factDiffers;
  final String? note;
  final String? path;
  final List<(IconData, String, VoidCallback)> actions;

  @override
  Widget build(BuildContext context) {
    final path = this.path ?? '';
    final cut = path.lastIndexOf(RegExp(r'[/\\]'));
    final name = this.path == null ? 'No file' : path.substring(cut + 1),
        folder = note ?? (cut > 0 ? path.substring(0, cut) : '');
    final style = DefaultTextStyle.of(context).style.copyWith(fontSize: 12);
    return Glass(
      radius: 12,
      padding: EdgeInsets.fromLTRB(12, 2, actions.isEmpty ? 12 : 2, 2),
      child: SizedBox(height: 26, child: Row(children: [
        Expanded(child: LayoutBuilder(builder: (context, box) {
          // The name is what tells files apart, so the rest gives way to it.
          final named = style.copyWith(fontWeight: FontWeight.w700), noted = style.copyWith(fontSize: 11);
          final nameWidth = _width(context, name, named), factWidth = fact == null ? 0.0 : _width(context, fact!, noted) + 12;
          final withFact = fact != null && nameWidth + factWidth <= box.maxWidth;
          final room = box.maxWidth - nameWidth - 10 - (withFact ? factWidth : 0);
          return Row(children: [
            Expanded(child: Tooltip(
              // The branch comes first: it is what gets cut off.
              message: [
                ?note,
                this.path ?? (actions.isEmpty ? 'This side does not have the file' : 'Pick a file or folder, or paste text below'),
              ].join('\n'),
              child: Row(children: [
                Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: named)),
                if (room > 40) ...[
                  const SizedBox(width: 10),
                  Text(_tail(context, folder, style, room - 1),
                      maxLines: 1, softWrap: false, style: style.copyWith(color: faintInk(context))),
                ],
              ]),
            )),
            if (withFact)
              Tooltip(
                message: factDiffers
                    ? 'The two files differ in encoding or line endings.\nIgnore whitespace compares them without their line endings.'
                    : 'Encoding and line endings',
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(fact!,
                      maxLines: 1,
                      softWrap: false,
                      style: noted.copyWith(color: factDiffers ? Colors.orange.shade800 : faintInk(context))),
                ),
              ),
          ]);
        })),
        for (final (icon, tip, action) in actions)
          IconButton(
              tooltip: tip,
              icon: Icon(icon, size: 16),
              onPressed: action,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 26, height: 26),
              style: IconButton.styleFrom(minimumSize: const Size(26, 26), tapTargetSize: MaterialTapTargetSize.shrinkWrap)),
      ])),
    );
  }

  double _width(BuildContext context, String text, TextStyle style) {
    final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context))
      ..layout();
    final width = painter.width.ceilToDouble();
    painter.dispose();
    return width;
  }

  /// Drops the start of [text], not the end: the nearest folders say the most.
  String _tail(BuildContext context, String text, TextStyle style, double width) {
    final painter = TextPainter(textDirection: TextDirection.ltr, textScaler: MediaQuery.textScalerOf(context));
    bool fits(String candidate) {
      painter
        ..text = TextSpan(text: candidate, style: style)
        ..layout();
      return painter.width <= width;
    }

    var result = text;
    if (!fits(text)) {
      var low = 0, high = text.length;
      while (low < high) {
        final mid = (low + high) ~/ 2;
        fits('…${text.substring(mid)}') ? high = mid : low = mid + 1;
      }
      result = '…${text.substring(low)}';
    }
    painter.dispose();
    return result;
  }
}

/// A coloured dot and a number, such as how many lines were added.
Widget tally(Color color, int count, String what) => Tooltip(
      message: '$count $what',
      child: Padding(
        padding: const EdgeInsets.only(left: 8),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 4),
          Text('$count', style: const TextStyle(fontSize: 12)),
        ]),
      ),
    );
