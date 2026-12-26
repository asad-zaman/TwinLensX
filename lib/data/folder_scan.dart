import 'dart:io';
import 'dart:typed_data';

import '../domain/folder_diff.dart';

bool sameFileContents(String a, String b) {
  if (File(a).lengthSync() != File(b).lengthSync()) return false;
  final x = File(a).openSync(), y = File(b).openSync();
  try {
    final p = Uint8List(1 << 16), q = Uint8List(1 << 16);
    while (true) {
      final n = x.readIntoSync(p);
      if (y.readIntoSync(q) != n) return false;
      if (n == 0) return true;
      for (var i = 0; i < n; i++) {
        if (p[i] != q[i]) return false;
      }
    }
  } finally {
    x.closeSync();
    y.closeSync();
  }
}

/// Either root may be null, which lists the other folder on its own.
List<FolderNode> compareFolders(String? left, String? right, [String path = '']) {
  Set<String> names(String? root) {
    if (root == null) return {};
    final dir = Directory(path.isEmpty ? root : '$root/$path');
    if (!dir.existsSync()) return {};
    return {
      for (final e in dir.listSync(followLinks: false))
        e.uri.pathSegments.lastWhere((s) => s.isNotEmpty)
    }..removeAll(ignoredNames);
  }

  final nodes = <FolderNode>[];
  for (final name in names(left).union(names(right))) {
    final rel = path.isEmpty ? name : '$path/$name';
    final a = '$left/$rel', b = '$right/$rel';
    const none = FileSystemEntityType.notFound;
    final ka = left == null ? none : FileSystemEntity.typeSync(a, followLinks: false);
    final kb = right == null ? none : FileSystemEntity.typeSync(b, followLinks: false);
    final isDir = (ka != none ? ka : kb) == FileSystemEntityType.directory;
    final children = isDir && (ka == none || kb == none || ka == kb)
        ? compareFolders(left, right, rel)
        : <FolderNode>[];
    Status status;
    try {
      if (ka == none) {
        status = Status.rightOnly;
      } else if (kb == none) {
        status = Status.leftOnly;
      } else if (ka != kb) {
        status = Status.different;
      } else if (isDir) {
        status = children.every((c) => c.status == Status.same) ? Status.same : Status.different;
      } else if (ka == FileSystemEntityType.link) {
        status = Link(a).targetSync() == Link(b).targetSync() ? Status.same : Status.different;
      } else {
        status = sameFileContents(a, b) ? Status.same : Status.different;
      }
    } on FileSystemException {
      status = Status.different;
    }
    (int, DateTime)? facts(String path, FileSystemEntityType kind) {
      if (kind != FileSystemEntityType.file) return null;
      final stat = File(path).statSync();
      return (stat.size, stat.modified);
    }

    nodes.add(FolderNode(name, rel, isDir, status, children, left: facts(a, ka), right: facts(b, kb)));
  }
  nodes.sort((x, y) => x.isDirectory != y.isDirectory
      ? (x.isDirectory ? -1 : 1)
      : x.name.toLowerCase().compareTo(y.name.toLowerCase()));
  return nodes;
}
