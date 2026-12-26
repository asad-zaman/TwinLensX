import 'package:riverpod/riverpod.dart';

import '../domain/repositories.dart';

/// What the app needs from outside. main.dart supplies the real ones, tests their own.
final fileRepositoryProvider = Provider<FileRepository>((_) => throw UnimplementedError('fileRepositoryProvider'));
final folderRepositoryProvider = Provider<FolderRepository>((_) => throw UnimplementedError('folderRepositoryProvider'));
final settingsRepositoryProvider =
    Provider<SettingsRepository>((_) => throw UnimplementedError('settingsRepositoryProvider'));
final systemServicesProvider = Provider<SystemServices>((_) => throw UnimplementedError('systemServicesProvider'));

/// Counts saves, so that a folder comparison knows to look again.
final savesProvider = NotifierProvider<SaveCounter, int>(SaveCounter.new);

class SaveCounter extends Notifier<int> {
  @override
  int build() => 0;
  void saved() => state++;
}
