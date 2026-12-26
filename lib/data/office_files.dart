import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// The files inside a zip archive, unpacked when asked for.
class Zip {
  Zip(this.data) : _view = ByteData.sublistView(data) {
    // The directory is found from the end, before a comment of up to 64 KB.
    var end = data.length - 22;
    while (end >= 0 && _view.getUint32(end, Endian.little) != 0x06054b50) {
      end--;
    }
    if (end < 0) throw const FormatException('Not a zip archive');
    var at = _view.getUint32(end + 16, Endian.little);
    for (var n = _view.getUint16(end + 10, Endian.little); n > 0; n--) {
      if (_view.getUint32(at, Endian.little) != 0x02014b50) throw const FormatException('Damaged zip archive');
      final name = _view.getUint16(at + 28, Endian.little);
      _entries[utf8.decode(data.sublist(at + 46, at + 46 + name), allowMalformed: true)] = at;
      at += 46 + name + _view.getUint16(at + 30, Endian.little) + _view.getUint16(at + 32, Endian.little);
    }
  }

  final Uint8List data;
  final ByteData _view;
  final _entries = <String, int>{};

  /// Null when there is no such file.
  String? text(String name) {
    final entry = _entries[name];
    if (entry == null) return null;
    final method = _view.getUint16(entry + 10, Endian.little);
    final size = _view.getUint32(entry + 20, Endian.little);
    final local = _view.getUint32(entry + 42, Endian.little);
    final start = local + 30 + _view.getUint16(local + 26, Endian.little) + _view.getUint16(local + 28, Endian.little);
    final packed = Uint8List.sublistView(data, start, start + size);
    if (method != 0 && method != 8) throw const FormatException('Unknown compression');
    return utf8.decode(method == 0 ? packed : ZLibDecoder(raw: true).convert(packed), allowMalformed: true);
  }
}

String _unescape(String s) => !s.contains('&')
    ? s
    : s.replaceAllMapped(RegExp(r'&(#x?[0-9A-Fa-f]+|\w+);'), (m) {
        final name = m[1]!;
        if (name.startsWith('#x')) return String.fromCharCode(int.parse(name.substring(2), radix: 16));
        if (name.startsWith('#')) return String.fromCharCode(int.parse(name.substring(1)));
        return const {'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'"}[name] ?? m[0]!;
      });

String? _attribute(String tag, String name) {
  final m = RegExp('(?:^|\\s)$name="([^"]*)"').firstMatch(tag);
  return m == null ? null : _unescape(m[1]!);
}

/// The words of a Word document, one line per paragraph.
String wordText(Uint8List data) {
  final xml = Zip(data).text('word/document.xml');
  if (xml == null) throw const FormatException('Not a Word document');
  final out = StringBuffer();
  for (final m in RegExp(r'<w:t(?:\s[^>]*)?>([^<]*)</w:t>|<w:tab/>|<w:br[^>]*/>|</w:p>|<w:p(?:\s[^>]*)?/>').allMatches(xml)) {
    final part = m[0]!;
    out.write(m[1] != null ? _unescape(m[1]!) : part.startsWith('<w:tab') ? '\t' : '\n');
  }
  return out.toString();
}

/// The sheets of an Excel workbook, by name, each as rows of cells.
Map<String, List<List<String>>> workbook(Uint8List data) {
  final zip = Zip(data);
  final book = zip.text('xl/workbook.xml'), links = zip.text('xl/_rels/workbook.xml.rels');
  if (book == null || links == null) throw const FormatException('Not an Excel workbook');
  String texts(String xml) =>
      [for (final t in RegExp(r'<t(?:\s[^>]*)?>([^<]*)</t>').allMatches(xml)) _unescape(t[1]!)].join();
  final shared = [
    for (final m in RegExp(r'<si>([\s\S]*?)</si>|<si/>').allMatches(zip.text('xl/sharedStrings.xml') ?? '')) texts(m[1] ?? '')
  ];
  final targets = {
    for (final m in RegExp(r'<Relationship\s([^>]*)>').allMatches(links)) _attribute(m[1]!, 'Id'): _attribute(m[1]!, 'Target')
  };
  final dates = _dateStyles(zip.text('xl/styles.xml') ?? '');
  return {
    for (final m in RegExp(r'<sheet\s([^>]*)>').allMatches(book))
      _attribute(m[1]!, 'name') ?? '': () {
        final target = targets[_attribute(m[1]!, 'r:id')] ?? '';
        return _sheet(zip.text(target.startsWith('/') ? target.substring(1) : 'xl/$target') ?? '', shared, dates, texts);
      }()
  };
}

/// Which cell styles show a number as a date.
Set<int> _dateStyles(String xml) {
  final custom = {
    for (final m in RegExp(r'<numFmt\s([^>]*)>').allMatches(xml))
      if (RegExp('[ymdhs]', caseSensitive: false)
          .hasMatch((_attribute(m[1]!, 'formatCode') ?? '').replaceAll(RegExp(r'"[^"]*"|\[[^\]]*\]|\\.'), '')))
        int.tryParse(_attribute(m[1]!, 'numFmtId') ?? '')
  };
  final formats = RegExp(r'<cellXfs[^>]*>([\s\S]*?)</cellXfs>').firstMatch(xml)?[1] ?? '';
  return {
    for (final (i, m) in RegExp(r'<xf\s([^>]*)>').allMatches(formats).indexed)
      if (int.tryParse(_attribute(m[1]!, 'numFmtId') ?? '') case final id?)
        if ((id >= 14 && id <= 22) || (id >= 45 && id <= 47) || custom.contains(id)) i
  };
}

/// Excel counts days from the end of 1899.
String _date(double serial) {
  final time = DateTime.utc(1899, 12, 30).add(Duration(seconds: (serial * 86400).round()));
  final text = time.toIso8601String();
  if (serial < 1) return text.substring(11, 19);
  return serial == serial.floorToDouble() ? text.substring(0, 10) : '${text.substring(0, 10)} ${text.substring(11, 19)}';
}

List<List<String>> _sheet(String xml, List<String> shared, Set<int> dates, String Function(String) texts) {
  final rows = <List<String>>[];
  for (final r in RegExp(r'<row((?:\s[^>]*?)?)(?:/>|>([\s\S]*?)</row>)').allMatches(xml)) {
    // Empty rows are left out of the file. Keep them, so line numbers match Excel's.
    final number = int.tryParse(_attribute(r[1]!, 'r') ?? '');
    if (number != null && number - rows.length <= 1000) {
      while (rows.length < number - 1) {
        rows.add([]);
      }
    }
    final cells = <String>[];
    for (final c in RegExp(r'<c((?:\s[^>]*?)?)(?:/>|>([\s\S]*?)</c>)').allMatches(r[2] ?? '')) {
      var column = 0;
      for (final letter in (_attribute(c[1]!, 'r') ?? '').codeUnits.where((u) => u >= 65 && u <= 90)) {
        column = column * 26 + letter - 64;
      }
      while (cells.length < column - 1) {
        cells.add('');
      }
      final inside = c[2] ?? '';
      final value = _unescape(RegExp(r'<v(?:\s[^>]*)?>([^<]*)</v>').firstMatch(inside)?[1] ?? '');
      final number = double.tryParse(value);
      cells.add(switch (_attribute(c[1]!, 't')) {
        's' => shared.elementAtOrNull(int.tryParse(value) ?? -1) ?? '',
        'inlineStr' => texts(inside),
        'b' => value == '1' ? 'TRUE' : 'FALSE',
        null || 'n' when number != null && dates.contains(int.tryParse(_attribute(c[1]!, 's') ?? '')) => _date(number),
        _ => value,
      });
    }
    rows.add(cells);
  }
  return rows;
}
