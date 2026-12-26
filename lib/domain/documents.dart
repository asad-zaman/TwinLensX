import 'dart:math';
import 'dart:typed_data';

import 'text_file.dart';

enum FileKind { text, table, sheet, word, pdf, image, binary }

/// Null where the name does not tell, and only the content can.
FileKind? kindByName(String path) => switch (path.split('.').last.toLowerCase()) {
      'csv' || 'tsv' => FileKind.table,
      'xlsx' || 'xlsm' => FileKind.sheet,
      'docx' || 'docm' => FileKind.word,
      'pdf' => FileKind.pdf,
      'png' || 'jpg' || 'jpeg' || 'gif' || 'bmp' || 'webp' => FileKind.image,
      _ => null,
    };

/// Judges by zero bytes in the [start] of a file.
FileKind kindByContent(Uint8List start) {
  final utf16 = start.length >= 2 && start[0] + start[1] == 0xFF + 0xFE && (start[0] == 0xFF || start[0] == 0xFE);
  return !utf16 && start.contains(0) ? FileKind.binary : FileKind.text;
}

/// Text made out of two files that are not text.
class Converted {
  const Converted(this.files, this.note, {this.keys});
  final List<TextFile> files;
  final String note;

  /// For tables: what tells which row is which.
  final List<List<String>>? keys;
}

/// How many pixels of two equally large pictures are not the same, and what that says.
String pictureDifference(Uint32List a, Uint32List b) {
  var differing = 0;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) differing++;
  }
  if (differing == 0) return 'Same picture';
  final part = differing / a.length * 100;
  return '$differing pixels differ (${part < 0.01 ? 'under 0.01' : part.toStringAsFixed(2)}%)';
}

/// Rows of a CSV file, whichever of the usual separators it uses.
List<List<String>> parseCsv(String text) {
  final first = text.split('\n').first;
  var separator = ',';
  for (final s in [';', '\t', '|']) {
    if (s.allMatches(first).length > separator.allMatches(first).length) separator = s;
  }
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  void endRow() {
    row.add(cell.toString());
    cell.clear();
    rows.add(row);
    row = [];
  }

  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (quoted) {
      if (c != '"') {
        cell.write(c);
      } else if (i + 1 < text.length && text[i + 1] == '"') {
        cell.write('"');
        i++;
      } else {
        quoted = false;
      }
    } else if (c == '"' && cell.isEmpty) {
      quoted = true;
    } else if (c == separator) {
      row.add(cell.toString());
      cell.clear();
    } else if (c == '\n') {
      endRow();
    } else if (c != '\r') {
      cell.write(c);
    }
  }
  if (cell.isNotEmpty || row.isNotEmpty) endRow();
  return rows;
}

/// A table written out as text, with what identifies each row: its first cell.
class TableText {
  final lines = <String>[], keys = <String>[];
}

/// Writes both versions with the same column widths, so that equal rows are equal text.
(TableText, TableText) tableTexts(Map<String, List<List<String>>> left, Map<String, List<List<String>>> right) {
  final out = (TableText(), TableText());
  String clean(String cell) => cell.replaceAll(RegExp(r'\r?\n'), '⏎').replaceAll('\t', ' ');
  for (final name in {...left.keys, ...right.keys}) {
    final widths = <int>[];
    for (final row in [...?left[name], ...?right[name]]) {
      for (final (i, cell) in row.indexed) {
        if (i == widths.length) widths.add(0);
        // A very long cell pushes its own row out rather than widening every row.
        widths[i] = max(widths[i], min(60, clean(cell).length));
      }
    }
    for (final (rows, to) in [(left[name], out.$1), (right[name], out.$2)]) {
      if (rows == null) continue;
      if (name.isNotEmpty) {
        to.lines.add('▌ $name\n');
        to.keys.add('▌ $name');
      }
      for (final row in rows) {
        to.lines.add('${[
          for (var i = 0; i < widths.length; i++) clean(i < row.length ? row[i] : '').padRight(widths[i])
        ].join(' │ ').trimRight()}\n');
        to.keys.add(row.isEmpty ? '' : row.first);
      }
    }
  }
  return out;
}

/// Bytes as text, sixteen to a line. Past a megabyte only a checksum is given.
String hexText(Uint8List data) {
  const limit = 1 << 20;
  final out = StringBuffer();
  for (var at = 0; at < min(data.length, limit); at += 16) {
    final part = data.sublist(at, min(at + 16, data.length));
    out
      ..write([for (final b in part) b.toRadixString(16).padLeft(2, '0')].join(' ').padRight(49))
      ..write(String.fromCharCodes([for (final b in part) b >= 32 && b < 127 ? b : 46]))
      ..write('\n');
  }
  if (data.length > limit) {
    var sum = 0x811c9dc5;
    for (var i = limit; i < data.length; i++) {
      sum = ((sum ^ data[i]) * 0x01000193) & 0xFFFFFFFF;
    }
    out.write('… ${data.length - limit} more bytes, checksum ${sum.toRadixString(16)}\n');
  }
  return out.toString();
}

/// Encoding and line endings, such as "UTF-8 · CRLF".
String describe(TextFile file) {
  final ends = {for (final l in file.lines) TextFile.terminator(l)}..remove('');
  final encoding = switch (file.encoding) {
    TextEncoding.utf8 => file.hasBom ? 'UTF-8 BOM' : 'UTF-8',
    TextEncoding.latin1 => 'Latin-1',
    TextEncoding.utf16le => 'UTF-16 LE',
    TextEncoding.utf16be => 'UTF-16 BE',
  };
  return [encoding, if (ends.length > 1) 'Mixed' else if (ends.isNotEmpty) ends.first == '\n' ? 'LF' : 'CRLF'].join(' · ');
}
