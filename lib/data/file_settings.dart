import 'dart:io';

import '../domain/repositories.dart';
import '../domain/settings.dart';

/// Settings in small files in the home folder, because Sourcetree starts a fresh app for
/// every comparison. One that cannot be written still applies until the app closes.
class FileSettings implements SettingsRepository {
  FileSettings(String home) : _base = '$home/.twinlens_';
  final String _base;

  String? _read(String name) {
    try {
      return File('$_base$name').readAsStringSync();
    } on FileSystemException {
      return null; // Nothing chosen yet.
    }
  }

  void _write(String name, String text) {
    try {
      File('$_base$name').writeAsStringSync(text);
    } on FileSystemException {
      // Not worth stopping the user for.
    }
  }

  @override
  AppTheme get theme => AppTheme.values.asNameMap()[_read('theme')?.trim()] ?? AppTheme.system;
  @override
  set theme(AppTheme value) => _write('theme', value.name);

  @override
  CodeView get codeView => switch (_read('view')?.split(' ')) {
        [final size, final wrap, final spaces] => const CodeView()
            .change(size: double.tryParse(size) ?? CodeView.usual, wrap: wrap == 'true', spaces: spaces == 'true'),
        _ => const CodeView(),
      };
  @override
  set codeView(CodeView value) => _write('view', '${value.size} ${value.wrap} ${value.spaces}');

  @override
  bool get outline => _read('outline') != 'hidden';
  @override
  set outline(bool value) => _write('outline', value ? 'shown' : 'hidden');

  @override
  String get hiddenNames => _read('filter') ?? '';
  @override
  set hiddenNames(String value) => _write('filter', value);

  @override
  List<RecentPair> recent() => [
        for (final line in (_read('recent') ?? '').split('\n'))
          if (line.split('\t') case [final left, final right])
            // Files that are gone are not worth offering.
            if ([left, right].every((p) => FileSystemEntity.typeSync(p) != FileSystemEntityType.notFound))
              (left: left, right: right, folders: FileSystemEntity.isDirectorySync(left))
      ];

  @override
  void addRecent(String left, String right) {
    final older = recent().where((e) => e.left != left || e.right != right).map((e) => (e.left, e.right));
    _write('recent', [for (final (a, b) in [(left, right), ...older].take(10)) '$a\t$b\n'].join());
  }
}
