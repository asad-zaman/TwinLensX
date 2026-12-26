import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:twinlens/data/folder_scan.dart';
import 'package:twinlens/data/office_files.dart';
import 'package:twinlens/domain/documents.dart';
import 'package:twinlens/domain/folder_diff.dart';
import 'package:twinlens/domain/insight.dart';
import 'package:twinlens/domain/line_diff.dart';
import 'package:twinlens/domain/syntax.dart';
import 'package:twinlens/domain/text_file.dart';

/// Packs files with the system's zip, so the reader is not tested against itself.
Uint8List zipped(Map<String, String> files) {
  final dir = Directory.systemTemp.createTempSync();
  try {
    files.forEach((name, text) => File('${dir.path}/$name')
      ..createSync(recursive: true)
      ..writeAsStringSync(text));
    final made = Process.runSync('zip', ['-q', '-r', 'out.zip', '.'], workingDirectory: dir.path);
    expect(made.exitCode, 0);
    return File('${dir.path}/out.zip').readAsBytesSync();
  } finally {
    dir.deleteSync(recursive: true);
  }
}

void main() {
  List<Hunk> sql(String a, String b, {bool ignoreCase = false, bool ignoreComments = false}) {
    final x = TextFile.split(a), y = TextFile.split(b);
    List<String> plain(List<String> lines) => plainLines(
        lines, highlight([for (final l in lines) TextFile.content(l)], languageFor('a.sql')),
        ignoreCase: ignoreCase, ignoreComments: ignoreComments);
    return diffHunks(x, y, asA: plain(x), asB: plain(y));
  }

  test('case is ignored outside quotes only', () {
    expect(sql("SELECT a FROM t;\n", "select A from T;\n", ignoreCase: true), isEmpty);
    expect(sql("x := 'ACTIVE';\n", "X := 'active';\n", ignoreCase: true), hasLength(1));
  });

  test('comments are ignored, on code lines and on their own', () {
    expect(sql('a; -- old\nb;\n', '-- p2p start\na;\n/* two\nlines */\nb; -- new\n', ignoreComments: true), isEmpty);
    final hunks = sql('a;\nb;\n', '-- p2p start\na;\nc;\n', ignoreComments: true);
    expect([for (final h in hunks) (h.leftStart, h.leftEnd, h.rightStart, h.rightEnd)], [(1, 2, 2, 3)]);
    expect(sql("x := '--1';\n", "x := '--2';\n", ignoreComments: true), hasLength(1));
    // A blank line still counts unless blank lines are ignored too.
    expect(sql('a;\nb;\n', 'a;\n\nb;\n', ignoreComments: true), hasLength(1));
  });

  test('table rows are paired by their first cell', () {
    final hunks = pairByKey([const Hunk(0, 3, 0, 3)], ['1', '2', '3'], ['0', '1', '3']);
    expect([for (final h in hunks) (h.leftStart, h.leftEnd, h.rightStart, h.rightEnd)],
        [(0, 0, 0, 1), (0, 1, 1, 2), (1, 2, 2, 2), (2, 3, 2, 3)]);
    expect(pairByKey([const Hunk(0, 1, 0, 1)], ['1'], ['2']), hasLength(1));
  });

  test('CSV with quotes, separators and line breaks', () {
    expect(parseCsv('id;name\r\n1;"a;""b""\nc"\r\n'), [['id', 'name'], ['1', 'a;"b"\nc']]);
    expect(parseCsv('a,b\n1,'), [['a', 'b'], ['1', '']]);
    final (left, right) = tableTexts({'': [['1', 'ab']]}, {'': [['1', 'abcd'], ['22', 'x']]});
    expect(left.lines, ['1  │ ab\n']);
    expect(right.lines, ['1  │ abcd\n', '22 │ x\n']);
  });

  test('Excel cells: shared, inline, number, date and gaps', () {
    final book = workbook(zipped({
      'xl/workbook.xml': '<workbook><sheets><sheet name="A &amp; B" sheetId="1" r:id="rId7"/></sheets></workbook>',
      'xl/_rels/workbook.xml.rels': '<Relationships><Relationship Id="rId7" Target="worksheets/sheet1.xml"/></Relationships>',
      'xl/sharedStrings.xml': '<sst><si><t>one</t></si><si><r><t>t</t></r><r><t xml:space="preserve">wo </t></r></si></sst>',
      'xl/styles.xml': '<styleSheet><numFmts><numFmt numFmtId="164" formatCode="dd/mm/yyyy"/></numFmts>'
          '<cellXfs><xf numFmtId="0"/><xf numFmtId="164"/></cellXfs></styleSheet>',
      'xl/worksheets/sheet1.xml': '<worksheet><sheetData><row r="1"><c r="A1" t="s"><v>0</v></c><c r="C1" t="s"><v>1</v></c></row>'
          '<row r="3"><c r="A3" s="1"><v>45292</v></c><c r="B3"><f>1+1</f><v>2</v></c>'
          '<c r="C3" t="inlineStr"><is><t>in</t></is></c><c r="D3" s="1"/></row></sheetData></worksheet>',
    }));
    expect(book, {'A & B': [['one', '', 'two '], [], ['2024-01-01', '2', 'in', '']]});
  });

  test('Word paragraphs', () {
    final data = zipped({
      'word/document.xml': '<w:document><w:body><w:p><w:r><w:t>Pay</w:t></w:r><w:r><w:t xml:space="preserve"> &lt;now&gt;</w:t>'
          '</w:r></w:p><w:p/><w:p><w:r><w:t>a</w:t><w:tab/><w:t>b</w:t></w:r></w:p></w:body></w:document>'
    });
    expect(wordText(data), 'Pay <now>\n\na\tb\n');
    expect(() => wordText(utf8.encode('nonsense')), throwsFormatException);
  });

  test('bytes, encodings and kinds', () {
    expect(hexText(Uint8List.fromList([0, 65, 255])), '${'00 41 ff'.padRight(49)}.A.\n');
    final big = Uint8List((1 << 20) + 5), other = Uint8List((1 << 20) + 5)..last = 1;
    expect(hexText(big), isNot(hexText(other)));
    expect(describe(TextFile('a\r\nb\r\n')), 'UTF-8 · CRLF');
    expect(describe(TextFile('a\nb\r\n', encoding: TextEncoding.latin1)), 'Latin-1 · Mixed');
    expect(kindByName('/nowhere/a.PNG'), FileKind.image);
    expect(kindByName('/nowhere/a.sql'), isNull);
  });

  test('hidden names and the sync plan', () {
    final hidden = hiddenBy('*.log, build/; docs/*.txt');
    expect([hidden('a/x.LOG', false), hidden('build', true), hidden('build', false), hidden('docs/a.txt', false), hidden('a.txt', false)],
        [true, true, false, true, false]);
    expect(hiddenBy(' , ')('a', false), isFalse);

    final dir = Directory.systemTemp.createTempSync();
    addTearDown(() => dir.deleteSync(recursive: true));
    void put(String path, String text) => File('${dir.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
    put('l/same', '1');
    put('r/same', '1');
    put('l/sub/changed', '1');
    put('r/sub/changed', '2');
    put('l/new/file', '1');
    put('r/old/file', '1');
    put('r/old/x.log', '1');
    put('l/clash/file', '1');
    put('r/clash', '1');
    final nodes = compareFolders('${dir.path}/l', '${dir.path}/r');
    final plan = SyncPlan(withoutHidden(nodes, hidden), toRight: true);
    expect(plan.added, ['new/file']);
    expect(plan.changed, ['sub/changed']);
    expect(plan.extras, ['old/file']);
    expect(plan.clashes, ['clash']);
    expect(SyncPlan(nodes, toRight: false).added, ['old/file', 'old/x.log']);
    final only = withoutHidden(nodes, hiddenBy('changed')).firstWhere((n) => n.name == 'sub');
    expect(only.status, Status.same);
  });
}
