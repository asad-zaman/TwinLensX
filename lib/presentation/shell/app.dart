import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/merge_controller.dart';
import '../../application/services.dart';
import '../../application/settings.dart';
import '../../application/workspace.dart';
import '../merge/merge_screen.dart';
import '../shared/editors.dart';
import '../shared/platform.dart';
import '../shared/scaffold.dart';
import '../shared/scrollbars.dart';
import '../shared/theme.dart';
import 'workspace.dart';

class TwinlensApp extends ConsumerStatefulWidget {
  const TwinlensApp({super.key});
  @override
  ConsumerState<TwinlensApp> createState() => _TwinlensState();
}

class _TwinlensState extends ConsumerState<TwinlensApp> {
  final navigator = GlobalKey<NavigatorState>();
  late final AppLifecycleListener lifecycle;
  var asking = false;

  @override
  void initState() {
    super.initState();
    lifecycle = AppLifecycleListener(onExitRequested: onExit);
  }

  // The calling tool (Sourcetree, git) reads the exit code to know whether a merge finished.
  Future<AppExitResponse> onExit() async {
    if (asking) return AppExitResponse.cancel;
    asking = true;
    for (final editor in ref.read(editorsProvider).all.reversed) {
      if (!await confirmDiscard(navigator.currentState!.overlay!.context, editor)) {
        asking = false;
        return AppExitResponse.cancel;
      }
    }
    final unfinished = ref.read(launchProvider).merge != null && !ref.read(mergeSucceededProvider);
    ref.read(systemServicesProvider).quit(unfinished ? 1 : 0);
    return AppExitResponse.exit;
  }

  @override
  void dispose() {
    lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        themeMode: modeOf(ref.watch(themeProvider)),
        scrollBehavior: const BentScrollBehavior(),
        title: 'TwinLensX',
        navigatorKey: navigator,
        debugShowCheckedModeBanner: false,
        builder: (_, child) => ZoomKeys(child: child!),
        theme: glassTheme(Brightness.light),
        darkTheme: glassTheme(Brightness.dark),
        home: switch (ref.watch(launchProvider).merge) {
          final request? => MergeScreen(request),
          null => const Workspace(),
        },
      );
}

/// The keys that change the size of code, wherever the focus is.
class ZoomKeys extends ConsumerWidget {
  const ZoomKeys({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void larger() => ref.read(codeViewProvider.notifier).larger();
    void smaller() => ref.read(codeViewProvider.notifier).smaller();
    return CallbackShortcuts(bindings: {
      for (final key in [LogicalKeyboardKey.equal, LogicalKeyboardKey.add, LogicalKeyboardKey.numpadAdd]) command(key): larger,
      // On many keyboards plus is Shift and the equals key.
      command(LogicalKeyboardKey.equal, shift: true): larger,
      for (final key in [LogicalKeyboardKey.minus, LogicalKeyboardKey.numpadSubtract]) command(key): smaller,
      command(LogicalKeyboardKey.digit0): () => ref.read(codeViewProvider.notifier).usual(),
    }, child: child);
  }
}
