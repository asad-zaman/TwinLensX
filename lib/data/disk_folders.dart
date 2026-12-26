import 'dart:io';
import 'dart:isolate';

import '../domain/folder_diff.dart';
import '../domain/paths.dart';
import '../domain/repositories.dart';
import 'folder_scan.dart';

/// Folders on this computer.
class DiskFolders implements FolderRepository {
  const DiskFolders({required this.backups});

  /// Where replaced and removed files go.
  final String backups;

  // Static on purpose: only the two paths go to the background isolate.
  static Future<List<FolderNode>> _scan(String? left, String? right) => Isolate.run(() => compareFolders(left, right));

  @override
  Future<List<FolderNode>> compare(String? left, String? right) => _scan(left, right);

  @override
  List<({String path, bool isFolder})> list(String folder) => _try(() => [
        for (final e in Directory(folder).listSync()) (path: e.path, isFolder: e is Directory)
      ]..sort((a, b) => a.isFolder != b.isFolder
          ? (a.isFolder ? -1 : 1)
          : a.path.toLowerCase().compareTo(b.path.toLowerCase())));

  @override
  EntryKind kindAt(String path) => switch (FileSystemEntity.typeSync(path, followLinks: false)) {
        FileSystemEntityType.notFound => EntryKind.none,
        FileSystemEntityType.directory => EntryKind.folder,
        FileSystemEntityType.link => EntryKind.link,
        _ => EntryKind.file,
      };

  @override
  void createFolder(String path) => _try(() => Directory(path).createSync(recursive: true));

  @override
  void copy(String from, String to, {bool Function(String inside, bool isFolder)? leaveOut}) =>
      _try(() => _copy(from, to, '', leaveOut));

  void _copy(String from, String to, String inside, bool Function(String, bool)? leaveOut) {
    switch (kindAt(from)) {
      case EntryKind.folder:
        Directory(to).createSync(recursive: true);
        for (final e in Directory(from).listSync(followLinks: false)) {
          final name = baseName(e.path), rel = inside.isEmpty ? name : '$inside/$name';
          if (leaveOut?.call(rel, e is Directory) ?? false) continue;
          _copy(e.path, '$to/$name', rel, leaveOut);
        }
      case EntryKind.link:
        Link(to).createSync(Link(from).targetSync(), recursive: true);
      case EntryKind.file || EntryKind.none:
        File(to).parent.createSync(recursive: true);
        File(from).copySync(to);
    }
  }

  @override
  String newBackup() => '$backups/${DateTime.now().millisecondsSinceEpoch}';

  @override
  void moveAway(String path, String to) => _try(() {
        Directory(to).parent.createSync(recursive: true);
        final FileSystemEntity entity = switch (kindAt(path)) {
          EntryKind.folder => Directory(path),
          EntryKind.link => Link(path),
          _ => File(path),
        };
        try {
          entity.renameSync(to);
        } on FileSystemException {
          // Another disk: copy first, and remove only once that has worked.
          _copy(path, to, '', null);
          entity.deleteSync(recursive: entity is Directory);
        }
      });

  @override
  void removeIfEmpty(String folder) => _try(() {
        if (Directory(folder).listSync().isEmpty) Directory(folder).deleteSync();
      });
}

T _try<T>(T Function() act) {
  try {
    return act();
  } on FileSystemException catch (e) {
    throw FileProblem(e.message, e.path);
  }
}
