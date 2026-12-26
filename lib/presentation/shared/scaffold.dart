import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/services.dart';
import '../../application/settings.dart';
import '../../application/workspace.dart';
import '../../domain/settings.dart';
import 'platform.dart';
import 'theme.dart';

ThemeMode modeOf(AppTheme theme) => ThemeMode.values.byName(theme.name);

/// Tells the screens inside a tab which one they are in.
class TabScope extends InheritedWidget {
  const TabScope({super.key, required this.id, required super.child});
  final int id;

  static TabScope? of(BuildContext context) => context.getInheritedWidgetOfExactType<TabScope>();

  /// Whether files dropped on the window are meant for the screen of [context].
  static bool takes(BuildContext context, Drop drop) =>
      of(context)?.id == drop.tab && (ModalRoute.of(context)?.isCurrent ?? true);

  @override
  bool updateShouldNotify(TabScope old) => false;
}

/// Switches between light, dark and what the system says.
class ThemeButton extends ConsumerWidget {
  const ThemeButton({super.key});
  static const choices = {
    ThemeMode.system: (Icons.brightness_auto_outlined, 'Follow system'),
    ThemeMode.light: (Icons.light_mode_outlined, 'Light'),
    ThemeMode.dark: (Icons.dark_mode_outlined, 'Dark'),
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chosen = modeOf(ref.watch(themeProvider));
    return PopupMenuButton<ThemeMode>(
      tooltip: 'Light or dark',
      icon: Icon(choices[chosen]!.$1, size: 19),
      initialValue: chosen,
      onSelected: (mode) => ref.read(themeProvider.notifier).choose(AppTheme.values.byName(mode.name)),
      itemBuilder: (_) => [
        for (final MapEntry(key: mode, value: (icon, label)) in choices.entries)
          PopupMenuItem(
              value: mode,
              height: 34,
              child: Row(children: [Icon(icon, size: 18), const SizedBox(width: 10), Text(label)])),
      ],
    );
  }
}

/// Empty room beside the tabs. On a Mac it stands in for the title bar: it moves the
/// window, and a double click zooms it.
class WindowHandle extends ConsumerWidget {
  const WindowHandle({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => !onMac
      ? const SizedBox.expand()
      : GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (_) => ref.read(systemServicesProvider).dragWindow(),
          onDoubleTap: () => ref.read(systemServicesProvider).zoomWindow(),
          child: const SizedBox.expand());
}

/// A screen with a title, inside a tab or filling the window.
class GlassScaffold extends ConsumerWidget {
  const GlassScaffold({super.key, required this.title, required this.body});
  final String title;
  final Widget body;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Inside a tab the title goes on the tab, and a header is needed only for "back".
    final tab = TabScope.of(context);
    final route = ModalRoute.of(context);
    if (tab != null && title.isNotEmpty && (route?.isCurrent ?? true)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) ref.read(workspaceProvider.notifier).rename(tab.id, title);
      });
    }
    final header = tab == null || (route?.canPop ?? false);
    final scaffold = Scaffold(
        appBar: header
            ? AppBar(
                flexibleSpace: tab == null ? const WindowHandle() : null,
                title: Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                actions: tab == null ? const [ThemeButton(), SizedBox(width: 8)] : null)
            : null,
        body: Padding(padding: const EdgeInsets.fromLTRB(10, 0, 10, 10), child: body),
    );
    // A tab's first screen sits on the window's backdrop, so no seam shows under the tabs.
    return header ? GlassBackdrop(child: scaffold) : scaffold;
  }
}
