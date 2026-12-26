import 'dart:io';

import 'package:flutter/services.dart';

import '../domain/documents.dart';
import '../domain/paths.dart';
import '../domain/repositories.dart';
import '../domain/text_file.dart';
import 'office_files.dart';
import 'platform_services.dart';

/// Files on this computer.
class DiskFiles implements FileRepository {
  const DiskFiles({required this.reports});

  /// The folder exported reports go to.
  final String reports;

  static String usualReportFolder(String home) => Directory('$home/Downloads').existsSync() ? '$home/Downloads' : home;

  bool _missing(String path) => isNoFile(path) || !File(path).existsSync();

  @override
  bool isFolder(String path) => FileSystemEntity.isDirectorySync(path);

  @override
  FileKind? kindOf(String path) {
    if (_missing(path)) return null;
    final known = kindByName(path);
    if (known != null) return known;
    try {
      final file = File(path).openSync();
      try {
        return kindByContent(file.readSync(8000));
      } finally {
        file.closeSync();
      }
    } on FileSystemException {
      return FileKind.text; // Opening it will tell what is wrong.
    }
  }

  @override
  Stamp? stamp(String path) {
    if (isNoFile(path)) return null;
    final stat = FileStat.statSync(path);
    return stat.type == FileSystemEntityType.notFound ? null : (stat.modified, stat.size);
  }

  @override
  Uint8List? readBytes(String path) => _missing(path) ? null : _try(path, () => File(path).readAsBytesSync());

  @override
  TextFile read(String path) {
    final data = readBytes(path);
    if (data == null) return TextFile('');
    return TextFile.decode(data) ?? (throw FileProblem('${baseName(path)} is a binary file'));
  }

  @override
  void write(String path, TextFile file) {
    if (isNoFile(path)) throw const FileProblem('This side has no file to save to.');
    final data = file.encode();
    if (data == null) throw const FileProblem("The text cannot be saved in the file's original encoding.");
    _try(path, () => File(path).writeAsBytesSync(data));
  }

  @override
  String saveReport(String name, String html) {
    final path = '$reports/$name';
    _try(path, () => File(path).writeAsStringSync(html));
    return path;
  }

  @override
  Future<Converted> convert(List<String> paths) async {
    try {
      return await _convert(paths);
    } on FormatException catch (e) {
      throw FileProblem('This file could not be read: ${e.message}');
    } on MissingPluginException {
      throw const FileProblem('PDF files can be compared only on a Mac.');
    }
  }

  Future<Converted> _convert(List<String> paths) async {
    final kinds = [for (final p in paths) kindOf(p)];
    Uint8List bytes(int i) => readBytes(paths[i])!;
    if (kinds.every((k) => k == null || k == FileKind.table || k == FileKind.sheet)) {
      final [left, right] = [
        for (final (i, kind) in kinds.indexed)
          kind == null
              ? <String, List<List<String>>>{}
              : kind == FileKind.table ? {'': parseCsv(read(paths[i]).text)} : workbook(bytes(i))
      ];
      final (a, b) = tableTexts(left, right);
      return Converted([TextFile.of(a.lines), TextFile.of(b.lines)], 'Table, read-only', keys: [a.keys, b.keys]);
    }
    final notes = <String>{};
    final files = <TextFile>[];
    for (final (i, kind) in kinds.indexed) {
      switch (kind) {
        case null:
          files.add(TextFile(''));
        case FileKind.word:
          files.add(TextFile(wordText(bytes(i))));
          notes.add('Text only');
        case FileKind.pdf:
          final text = await platformChannel.invokeMethod<String>('pdfText', paths[i]);
          final name = baseName(paths[i]);
          if (text == null) throw FileProblem('$name could not be opened. It may be protected by a password.');
          if (text.trim().isEmpty) throw FileProblem('$name holds no text. It is probably a scan.');
          files.add(TextFile(text.endsWith('\n') ? text : '$text\n'));
          notes.add('Text only');
        case FileKind.sheet:
          files.add(TextFile.of(tableTexts(workbook(bytes(i)), {}).$1.lines));
        case FileKind.text || FileKind.table:
          files.add(read(paths[i]));
        case FileKind.image || FileKind.binary:
          files.add(TextFile(hexText(bytes(i))));
          notes.add('Bytes');
      }
    }
    return Converted(files, [...notes, 'read-only'].join(', '));
  }
}

T _try<T>(String path, T Function() act) {
  try {
    return act();
  } on FileSystemException catch (e) {
    throw FileProblem(e.message, e.path ?? path);
  }
}
