import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../domain/paths.dart';
import '../../domain/settings.dart';
import '../shared/theme.dart';
import '../shell/logo.dart';

/// What a new tab shows: a card for each side, and the latest comparisons below.
class StartView extends StatelessWidget {
  const StartView({super.key, required this.cards, required this.recent, required this.onOpen});
  final List<Widget> cards;
  final List<RecentPair> recent;
  final ValueChanged<RecentPair> onOpen;

  @override
  Widget build(BuildContext context) {
    final faint = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6);
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        primary: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: Center(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 880),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Center(child: Logo()),
                const SizedBox(height: 26),
                const Text('What do you want to compare?',
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Text('Two files, two folders, or two pieces of text',
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: faint)),
                const SizedBox(height: 24),
                SizedBox(
                  height: 230,
                  child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Expanded(child: cards[0]),
                    const SizedBox(width: 16),
                    Expanded(child: cards[1]),
                  ]),
                ),
                if (recent.isNotEmpty) ...[
                  const SizedBox(height: 28),
                  Padding(
                    padding: const EdgeInsets.only(left: 14, bottom: 8),
                    child: Text('Recent', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: faint)),
                  ),
                  Glass(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(children: [for (final pair in recent.take(6)) _row(pair, faint)]),
                  ),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(RecentPair pair, Color faint) {
    final (:left, :right, :folders) = pair;
    final (a, b) = (baseName(left), baseName(right));
    final (from, to) = (_near(left), _near(right));
    return Tooltip(
      message: '$left\n$right',
      waitDuration: const Duration(milliseconds: 500),
      child: InkWell(
        onTap: () => onOpen(pair),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          child: Row(children: [
            Icon(folders ? Icons.folder_outlined : Icons.description_outlined,
                size: 17, color: faint),
            const SizedBox(width: 10),
            Expanded(
                child: Text(a == b ? a : '$a  ↔  $b',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500))),
            const SizedBox(width: 16),
            Expanded(
                child: Text(from == to ? from : '$from  ↔  $to',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 12, color: faint))),
          ]),
        ),
      ),
    );
  }

  /// The two nearest folders: they tell two copies of a file apart.
  static String _near(String path) {
    final parts = path.split(RegExp(r'[/\\]')).where((p) => p.isNotEmpty).toList()..removeLast();
    return parts.sublist(max(0, parts.length - 2)).join('/');
  }
}

/// Lies over an empty text box. Only the button takes clicks; the rest reach the box,
/// so text can be pasted anywhere on it.
class EmptySide extends StatelessWidget {
  const EmptySide(this.side, {super.key, required this.onPick, this.tooltip});
  final int side;
  final VoidCallback onPick;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tone = sideColor(context, side), dark = Theme.of(context).brightness == Brightness.dark;
    final button = FilledButton.icon(
        style: FilledButton.styleFrom(
            backgroundColor: side == 0 ? const Color(0xFF0B57E0) : const Color(0xFF8416D6), foregroundColor: Colors.white),
        onPressed: onPick, icon: const Icon(Icons.folder_open, size: 17), label: const Text('Choose…'));
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        IgnorePointer(
          child: Column(children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(shape: BoxShape.circle, color: tone.withValues(alpha: dark ? 0.18 : 0.12)),
              child: Icon(Icons.note_add_outlined, size: 25, color: tone),
            ),
            const SizedBox(height: 12),
            Text(side == 0 ? 'Left side' : 'Right side',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text('Drop a file or folder, or click and paste text',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: colors.onSurface.withValues(alpha: 0.6))),
            const SizedBox(height: 14),
          ]),
        ),
        tooltip == null ? button : Tooltip(message: tooltip!, child: button),
      ]),
    );
  }
}
