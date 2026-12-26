import 'package:riverpod/riverpod.dart';

import 'merge_controller.dart';

/// Two files or folders to show. A side without a path starts blank.
class Target {
  const Target([this.left, this.right]);
  final String? left, right;
}

/// What the command line asked for.
class Launch {
  const Launch({this.target = const Target(), this.merge});
  final Target target;
  final MergeRequest? merge;
}

final launchProvider = Provider<Launch>((_) => const Launch());

class TabInfo {
  const TabInfo(this.id, this.target, {this.title = 'New', this.asked = false});
  final int id;
  final Target target;
  final String title;

  /// Opened by hand while the app ran, not by the command line.
  final bool asked;

  TabInfo named(String title) => TabInfo(id, target, title: title, asked: asked);
}

class WorkspaceState {
  const WorkspaceState(this.tabs, this.current, {this.fullScreen = false});
  final List<TabInfo> tabs;

  /// The place, not the id, of the tab in front.
  final int current;

  /// The Mac's window buttons sit in the row of tabs, except in full screen.
  final bool fullScreen;
}

final workspaceProvider = NotifierProvider<WorkspaceController, WorkspaceState>(WorkspaceController.new);

/// The comparisons of one window.
class WorkspaceController extends Notifier<WorkspaceState> {
  var _ids = 0;

  TabInfo _tab(Target target, {bool asked = false}) => TabInfo(_ids++, target, asked: asked);

  @override
  WorkspaceState build() => WorkspaceState([_tab(ref.watch(launchProvider).target)], 0);

  void _set({List<TabInfo>? tabs, int? current, bool? fullScreen}) => state = WorkspaceState(
      tabs ?? state.tabs, current ?? state.current, fullScreen: fullScreen ?? state.fullScreen);

  void show(int index) => _set(current: index);

  void add([Target target = const Target()]) =>
      _set(tabs: [...state.tabs, _tab(target, asked: true)], current: state.tabs.length);

  /// Shows the two in a tab of their own, or returns to the tab already opened for them.
  void open(String? left, String? right) {
    final at = state.tabs.indexWhere((t) =>
        t.asked && (left ?? right) != null && t.target.left == left && t.target.right == right);
    at < 0 ? add(Target(left, right)) : show(at);
  }

  /// Closing the last tab leaves a blank one.
  void close(int id) {
    final at = state.tabs.indexWhere((t) => t.id == id);
    if (at < 0) return;
    final left = [...state.tabs]..removeAt(at);
    if (left.isEmpty) left.add(_tab(const Target()));
    final current = state.current > at ? state.current - 1 : state.current;
    _set(tabs: left, current: current.clamp(0, left.length - 1));
  }

  void rename(int id, String title) {
    if (!state.tabs.any((t) => t.id == id && t.title != title)) return;
    _set(tabs: [for (final t in state.tabs) t.id == id ? t.named(title) : t]);
  }

  void setFullScreen(bool on) => _set(fullScreen: on);
}

/// Files dragged onto the window, for the tab that was in front, and the half they fell on.
class Drop {
  const Drop(this.tab, this.paths, this.side);
  final int tab, side;
  final List<String> paths;
}

final dropProvider = NotifierProvider<DropController, Drop?>(DropController.new);

class DropController extends Notifier<Drop?> {
  @override
  Drop? build() => null;

  void dropped(List<String> paths, double x) {
    final now = ref.read(workspaceProvider);
    state = Drop(now.tabs[now.current].id, paths, x < 0.5 ? 0 : 1);
  }
}
