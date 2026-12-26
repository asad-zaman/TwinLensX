import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/services.dart';
import '../../application/workspace.dart';
import '../shared/editors.dart';
import '../shared/platform.dart';
import '../shared/scaffold.dart';
import '../shared/theme.dart';
import 'comparison_view.dart';
import 'logo.dart';

/// What belongs to one tab as long as it is open.
class _Page {
  final navigator = GlobalKey<NavigatorState>();
  final content = GlobalKey();
  final focus = FocusScopeNode();
}

/// The comparisons of one window. Each tab keeps its own screens and unsaved edits.
class Workspace extends ConsumerStatefulWidget {
  const Workspace({super.key});

  @override
  ConsumerState<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends ConsumerState<Workspace> {
  final pages = <int, _Page>{};
  late final system = ref.read(systemServicesProvider);
  WorkspaceController get controller => ref.read(workspaceProvider.notifier);

  @override
  void initState() {
    super.initState();
    // So that the shortcuts work before anything has been clicked.
    focusCurrent();
    system.listen(onDrop: ref.read(dropProvider.notifier).dropped, onFullScreen: controller.setFullScreen);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Ready before the first new tab, so the logo does not pop in after the rest of it.
    for (final picture in Logo.pictures) {
      precacheImage(AssetImage(picture), context);
    }
  }

  @override
  void dispose() {
    system.stopListening();
    for (final page in pages.values) {
      page.focus.dispose();
    }
    super.dispose();
  }

  void focusCurrent() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final now = ref.read(workspaceProvider);
        pages[now.tabs[now.current].id]?.focus.requestFocus();
      });

  void show(int index) {
    controller.show(index);
    focusCurrent();
  }

  /// Asks about unsaved edits first.
  Future<void> close(TabInfo tab) async {
    final inside = pages[tab.id]?.content.currentContext;
    if (inside == null) return;
    final editors = ref.read(editorsProvider);
    if (editors.anyDirty(inside)) show(ref.read(workspaceProvider).tabs.indexWhere((t) => t.id == tab.id));
    if (await editors.mayLeave(inside) && mounted) controller.close(tab.id);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(workspaceProvider.select((w) => w.tabs[w.current].id), (_, _) => focusCurrent());
    // Not the titles: those are the strip's business, and change while the screens are at work.
    ref.watch(workspaceProvider.select((w) => (w.current, w.tabs.map((t) => t.id).join(' '))));
    final now = ref.read(workspaceProvider);
    pages.removeWhere((id, page) {
      final closed = !now.tabs.any((t) => t.id == id);
      if (closed) WidgetsBinding.instance.addPostFrameCallback((_) => page.focus.dispose());
      return closed;
    });
    return CallbackShortcuts(
      bindings: {
        command(LogicalKeyboardKey.keyT): controller.add,
        command(LogicalKeyboardKey.keyW): () => close(now.tabs[now.current]),
      },
      child: GlassBackdrop(
        child: Material(
          type: MaterialType.transparency,
          // Clear of the bars that a phone or tablet draws over the app.
          child: SafeArea(
            child: Column(children: [
            TabStrip(onShow: show, onClose: close),
            Expanded(
              child: IndexedStack(index: now.current, children: [
                for (final (i, tab) in now.tabs.indexed) content(tab, pages.putIfAbsent(tab.id, _Page.new), i == now.current),
              ]),
            ),
          ]),
          ),
        ),
      ),
    );
  }

  Widget content(TabInfo tab, _Page page, bool current) => ExcludeFocus(
        key: ValueKey(tab.id),
        excluding: !current,
        child: FocusScope(
          node: page.focus,
          child: TabScope(
            key: page.content,
            id: tab.id,
            child: Navigator(
              key: page.navigator,
              onGenerateRoute: (_) =>
                  MaterialPageRoute(builder: (_) => ComparisonView(tab.target.left, tab.target.right)),
            ),
          ),
        ),
      );
}

/// The row of tabs, which on a Mac is the title bar as well.
class TabStrip extends ConsumerStatefulWidget {
  const TabStrip({super.key, required this.onShow, required this.onClose});
  final ValueChanged<int> onShow;
  final ValueChanged<TabInfo> onClose;

  @override
  ConsumerState<TabStrip> createState() => _TabStripState();
}

class _TabStripState extends ConsumerState<TabStrip> {
  final row = ScrollController();

  @override
  void dispose() {
    row.dispose();
    super.dispose();
  }

  Widget chip(WorkspaceState now, int i) {
    final chosen = i == now.current, tab = now.tabs[i];
    final ink = chosen ? Colors.white : Theme.of(context).colorScheme.onSurface;
    return TweenAnimationBuilder(
      key: ValueKey(tab.id),
      // A new tab grows into the row, pushing the button along instead of making it jump.
      tween: Tween(begin: tab.asked ? 0.0 : 1.0, end: 1.0),
      duration: _swift,
      curve: Curves.easeOutCubic,
      onEnd: () {
        if (row.hasClients && chosen && i == now.tabs.length - 1) {
          row.animateTo(row.position.maxScrollExtent, duration: _swift, curve: Curves.easeOut);
        }
      },
      builder: (_, shown, child) => ClipRect(
          clipBehavior: shown < 1 ? Clip.hardEdge : Clip.none,
          child: Align(alignment: Alignment.centerLeft, widthFactor: shown, child: child)),
      child: Padding(
        padding: const EdgeInsets.only(right: 6),
        child: AnimatedContainer(
            duration: _swift,
            height: 28,
            constraints: const BoxConstraints(maxWidth: 360),
            decoration: _pill(context, chosen),
            // Its own surface, so the highlight shows over the colour.
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => widget.onShow(i),
                child: Padding(
                  padding: const EdgeInsets.only(left: 12, right: 3),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Flexible(
                      child: Tooltip(
                        message: tab.title,
                        waitDuration: const Duration(milliseconds: 400),
                        // One weight for all: a bolder one would change the width of the tab.
                        child: Text(tab.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: ink, fontWeight: FontWeight.w600)),
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                        tooltip: 'Close tab',
                        icon: Icon(Icons.close, size: 13, color: ink),
                        onPressed: () => widget.onClose(tab),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(width: 22, height: 22),
                        style: IconButton.styleFrom(
                            minimumSize: const Size(22, 22), tapTargetSize: MaterialTapTargetSize.shrinkWrap)),
                  ]),
                ),
              ),
            ),
          ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(workspaceProvider);
    return Container(
      height: 42,
      padding: EdgeInsets.only(left: onMac && !now.fullScreen ? 84 : 10, right: 8),
      child: Row(children: [
        Expanded(
          child: LayoutBuilder(
            builder: (_, box) => Row(children: [
              ConstrainedBox(
                // Always leaves some room to drag the window by.
                constraints: BoxConstraints(maxWidth: max(0, box.maxWidth - 60)),
                child: SingleChildScrollView(
                  controller: row,
                  scrollDirection: Axis.horizontal,
                  // The full height leaves room for the shadows.
                  child: SizedBox(
                    height: 42,
                    child: Row(children: [
                      for (var i = 0; i < now.tabs.length; i++) chip(now, i),
                      NewTabButton(onPressed: ref.read(workspaceProvider.notifier).add),
                      const SizedBox(width: 6),
                    ]),
                  ),
                ),
              ),
              const Expanded(child: WindowHandle()),
            ]),
          ),
        ),
        const ThemeButton(),
      ]),
    );
  }
}

const _swift = Duration(milliseconds: 180);

/// The shape of a tab. Painted in one go: clipping or edging the bright colours
/// leaves a ragged ring on screens with large pixels.
BoxDecoration _pill(BuildContext context, bool filled) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  final plain = Colors.white.withValues(alpha: dark ? 0.12 : 0.6);
  return BoxDecoration(
    borderRadius: BorderRadius.circular(14),
    gradient: filled ? brandGradient : LinearGradient(colors: [plain, plain, plain]),
    boxShadow: [
      BoxShadow(
          color: const Color(0xFF5A2BF0).withValues(alpha: filled ? 0.35 : 0), blurRadius: 10, offset: const Offset(0, 2)),
    ],
  );
}

/// Two bars on whole pixels, where the icon of the font would be blurred.
class _Plus extends CustomPainter {
  _Plus(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final ink = Paint()..color = color, middle = size.center(Offset.zero);
    for (final bar in [const Size(12, 2), const Size(2, 12)]) {
      canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromCenter(center: middle, width: bar.width, height: bar.height), const Radius.circular(1)),
          ink);
    }
  }

  @override
  bool shouldRepaint(_Plus old) => old.color != color;
}

/// A round button as high as the tabs, which fills with their colour under the mouse.
class NewTabButton extends StatefulWidget {
  const NewTabButton({super.key, required this.onPressed});
  final VoidCallback onPressed;

  @override
  State<NewTabButton> createState() => _NewTabButtonState();
}

class _NewTabButtonState extends State<NewTabButton> {
  var over = false, down = false;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: 'New tab',
        waitDuration: const Duration(milliseconds: 400),
        child: AnimatedScale(
          scale: down ? 0.9 : 1,
          duration: const Duration(milliseconds: 90),
          child: AnimatedContainer(
            duration: _swift,
            width: 28,
            height: 28,
            decoration: _pill(context, over),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: widget.onPressed,
                onHover: (now) => setState(() => over = now),
                onHighlightChanged: (now) => setState(() => down = now),
                child: CustomPaint(
                    size: const Size.square(28),
                    painter: _Plus(over ? Colors.white : Theme.of(context).colorScheme.onSurface)),
              ),
            ),
          ),
        ),
      );
}
