import 'package:riverpod/riverpod.dart';

import '../domain/repositories.dart';
import '../domain/settings.dart';
import 'services.dart';

final themeProvider = NotifierProvider<ThemeController, AppTheme>(ThemeController.new);

class ThemeController extends Notifier<AppTheme> {
  @override
  AppTheme build() => ref.watch(settingsRepositoryProvider).theme;

  void choose(AppTheme theme) => ref.read(settingsRepositoryProvider).theme = state = theme;
}

final codeViewProvider = NotifierProvider<CodeViewController, CodeView>(CodeViewController.new);

class CodeViewController extends Notifier<CodeView> {
  @override
  CodeView build() => ref.watch(settingsRepositoryProvider).codeView;

  void change({double? size, bool? wrap, bool? spaces}) => ref.read(settingsRepositoryProvider).codeView =
      state = state.change(size: size, wrap: wrap, spaces: spaces);

  void larger() => change(size: state.size + 1);
  void smaller() => change(size: state.size - 1);
  void usual() => change(size: CodeView.usual);
}

/// Pairs chosen in the app, newest first. What Sourcetree opens is not recorded: those
/// are temporary files. Read anew for every start page, since files come and go.
final recentProvider = NotifierProvider.autoDispose<RecentController, List<RecentPair>>(RecentController.new);

class RecentController extends Notifier<List<RecentPair>> {
  SettingsRepository get _settings => ref.read(settingsRepositoryProvider);

  @override
  List<RecentPair> build() => _settings.recent();

  void add(String left, String right) {
    _settings.addRecent(left, right);
    state = _settings.recent();
  }
}
