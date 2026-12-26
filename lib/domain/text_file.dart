import 'dart:convert';
import 'dart:typed_data';

enum TextEncoding { utf8, latin1, utf16le, utf16be }

/// A text file split into lines, which never changes: an edit makes a new one. Every line keeps its own terminator,
/// so saving never changes line endings the user did not touch.
class TextFile {
  TextFile(String text, {this.encoding = TextEncoding.utf8, this.hasBom = false}) : lines = split(text);

  const TextFile.of(this.lines, {this.encoding = TextEncoding.utf8, this.hasBom = false});

  final List<String> lines;
  final TextEncoding encoding;
  final bool hasBom;

  String get text => lines.join();

  /// Returns null when the data looks binary.
  static TextFile? decode(Uint8List data) {
    if (data.length >= 2 &&
        ((data[0] == 0xFF && data[1] == 0xFE) || (data[0] == 0xFE && data[1] == 0xFF))) {
      final little = data[0] == 0xFF;
      if (data.length.isOdd) return null;
      final units = [
        for (var i = 2; i < data.length; i += 2)
          little ? data[i] | data[i + 1] << 8 : data[i] << 8 | data[i + 1]
      ];
      return TextFile(String.fromCharCodes(units),
          encoding: little ? TextEncoding.utf16le : TextEncoding.utf16be, hasBom: true);
    }
    if (data.take(8000).contains(0)) return null;
    final bom = data.length >= 3 && data[0] == 0xEF && data[1] == 0xBB && data[2] == 0xBF;
    try {
      // Dart's decoder drops a leading BOM itself; it is remembered in hasBom.
      return TextFile(utf8.decode(data), hasBom: bom);
    } on FormatException {
      return TextFile(latin1.decode(data), encoding: TextEncoding.latin1);
    }
  }

  /// Returns null if the text no longer fits the original encoding.
  Uint8List? encode() {
    final s = text;
    switch (encoding) {
      case TextEncoding.utf8:
        return Uint8List.fromList([if (hasBom) ...[0xEF, 0xBB, 0xBF], ...utf8.encode(s)]);
      case TextEncoding.latin1:
        return s.codeUnits.any((c) => c > 255) ? null : Uint8List.fromList(s.codeUnits);
      case TextEncoding.utf16le:
      case TextEncoding.utf16be:
        final little = encoding == TextEncoding.utf16le;
        return Uint8List.fromList([
          for (final c in [0xFEFF, ...s.codeUnits])
            ...(little ? [c & 0xFF, c >> 8] : [c >> 8, c & 0xFF])
        ]);
    }
  }

  static List<String> split(String text) {
    final result = <String>[];
    var start = 0;
    for (var i = text.indexOf('\n'); i >= 0; i = text.indexOf('\n', start)) {
      result.add(text.substring(start, i + 1));
      start = i + 1;
    }
    if (start < text.length) result.add(text.substring(start));
    return result;
  }

  static String content(String line) {
    var end = line.length;
    if (end > 0 && line[end - 1] == '\n') end--;
    if (end > 0 && line[end - 1] == '\r') end--;
    return line.substring(0, end);
  }

  static String terminator(String line) => line.substring(content(line).length);

  String get newline {
    final t = lines.isEmpty ? '' : terminator(lines.first);
    return t.isEmpty ? '\n' : t;
  }

  /// The same file with other lines.
  TextFile withLines(List<String> lines) => TextFile.of(lines, encoding: encoding, hasBom: hasBom);

  /// The file with a range of lines replaced. Terminators are added where two lines would otherwise fuse.
  TextFile replaced(int start, int end, List<String> added) {
    final nl = newline, now = [...lines.sublist(0, start), ...added, ...lines.sublist(end)];
    for (var i = 0; i < now.length - 1; i++) {
      if (terminator(now[i]).isEmpty) now[i] += nl;
    }
    return withLines(now);
  }
}
