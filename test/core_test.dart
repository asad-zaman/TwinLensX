import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:twinlens/data/folder_scan.dart';
import 'package:twinlens/domain/folder_diff.dart';
import 'package:twinlens/domain/line_diff.dart';
import 'package:twinlens/domain/merge.dart';
import 'package:twinlens/domain/syntax.dart';
import 'package:twinlens/domain/text_file.dart';

List<String> lines(String s) => TextFile.split(s);

void main() {
  test('hunks and rows', () {
    final a = lines('a\nb\nc\n'), b = lines('a\nB\nc\nd\n');
    final h = diffHunks(a, b);
    expect(h, const [Hunk(1, 2, 1, 2), Hunk(3, 3, 3, 4)]);
    expect(diffRows(3, 4, h).length, 4);
  });

  test('ignore whitespace', () {
    expect(diffHunks(lines('a = 1\r\n'), lines('a=1\n'), ignoreWhitespace: true), isEmpty);
    expect(diffHunks(lines('a\r\n'), lines('a\n')), isNotEmpty);
  });

  test('saving keeps the bytes', () {
    for (final s in ['a\r\nb\r\nc', '\u{FEFF}x\n', 'café\n', '']) {
      final d = Uint8List.fromList(utf8.encode(s));
      expect(TextFile.decode(d)!.encode(), d);
    }
    for (final d in [[0xFF, 0xFE, 65, 0, 10, 0], [99, 0xE9, 10]]) {
      expect(TextFile.decode(Uint8List.fromList(d))!.encode(), d);
    }
    expect(TextFile.decode(Uint8List.fromList([1, 0, 2])), isNull);
  });

  test('replace does not fuse lines', () {
    final f = TextFile('a\nb').replaced(2, 2, ['c']);
    expect(f.text, 'a\nb\nc');
  });

  test('duplicated procedure is one block', () {
    String procedure(String n) =>
        '-- $n - START\nPROCEDURE $n\nBEGIN\n   IF x\n   THEN\n      GOTO done;\n   END IF;\n   log (\'$n\');\nEND;\n\n';
    final old = lines(procedure('nps') + procedure('last'));
    final now = lines(procedure('nps') + procedure('p2p') + procedure('last'));
    expect(diffHunks(old, now), const [Hunk(10, 10, 10, 20)]);
    expect(diffHunks(now, old), const [Hunk(10, 20, 10, 10)]);
  });

  test('random hunks are a valid edit', () {
    final random = Random(1);
    final words = ['a\n', ' b\n', '\n', 'c\n', 'd\n', 'e\n'];
    for (var round = 0; round < 4000; round++) {
      List<String> make() => [for (var i = random.nextInt(15); i > 0; i--) words[random.nextInt(words.length)]];
      final a = make(), b = make();
      final rebuilt = <String>[];
      var pos = 0;
      for (final h in diffHunks(a, b)) {
        rebuilt.addAll(a.sublist(pos, h.leftStart));
        expect(rebuilt.length, h.rightStart);
        rebuilt.addAll(b.sublist(h.rightStart, h.rightEnd));
        pos = h.leftEnd;
      }
      rebuilt.addAll(a.sublist(pos));
      expect(rebuilt, b);
    }
  });

  test('Myers finds the longest common subsequence', () {
    final random = Random(3);
    for (var round = 0; round < 5000; round++) {
      final alphabet = 2 + round % 4;
      List<int> make() => [for (var i = random.nextInt(25); i > 0; i--) random.nextInt(alphabet)];
      final a = make(), b = make();
      final lcs = List.generate(a.length + 1, (_) => List.filled(b.length + 1, 0));
      for (var i = a.length - 1; i >= 0; i--) {
        for (var j = b.length - 1; j >= 0; j--) {
          lcs[i][j] = a[i] == b[j] ? lcs[i + 1][j + 1] + 1 : max(lcs[i + 1][j], lcs[i][j + 1]);
        }
      }
      expect(myersMatches(a, b), lcs[0][0], reason: '$a $b');
    }
  });

  test('a merge tells where each conflict came from', () {
    final origins = <Origin>[];
    merge3(lines('a\nb\nc\nd\n'), lines('new\na\nL\nc\nd\n'), lines('a\nR\nR\nc\nd\n'), origins);
    expect(origins, [(local: (2, 3), base: (1, 2), remote: (1, 3))]);
  });

  test('merge', () {
    final (clean, none) = merge3(lines('1\n2\n3\n4\n5\n'), lines('one\n2\n3\n4\n5\n'), lines('1\n2\n3\n4\nfive\n'));
    expect((clean.join(), none), ('one\n2\n3\n4\nfive\n', 0));
    final (out, n) = merge3(lines('a\nb\nc\n'), lines('a\nL\nc\n'), lines('a\nR\nc\n'));
    expect(n, 1);
    expect(resolveConflict(out, 0, Choice.local).join(), 'a\nL\nc\n');
    expect(resolveConflict(out, 0, Choice.remote).join(), 'a\nR\nc\n');
    expect(resolveConflict(out, 0, Choice.both).join(), 'a\nL\nR\nc\n');
    final random = Random(2);
    for (var i = 0; i < 500; i++) {
      List<String> make() => [for (var k = random.nextInt(9); k > 0; k--) '${'abc'[random.nextInt(3)]}\n'];
      final base = make(), changed = make();
      expect(merge3(base, changed, base).$1, changed);
      expect(merge3(base, base, changed).$1, changed);
      merge3(base, changed, make());
    }
  });

  test('folder compare', () {
    final root = Directory.systemTemp.createTempSync();
    addTearDown(() => root.deleteSync(recursive: true));
    for (final (p, s) in [('l/same', '1'), ('r/same', '1'), ('l/sub/x', '1'), ('r/sub/x', '2'), ('l/only', '1')]) {
      File('${root.path}/$p')
        ..createSync(recursive: true)
        ..writeAsStringSync(s);
    }
    final nodes = compareFolders('${root.path}/l', '${root.path}/r');
    expect(nodes.map((n) => n.name), ['sub', 'only', 'same']);
    expect(nodes.map((n) => n.status), [Status.different, Status.leftOnly, Status.same]);
  });

  test('each file type is coloured', () {
    List<String> colored(String name, List<String> lines) {
      final tokens = highlight(lines, languageFor(name));
      return [
        for (var i = 0; i < lines.length; i++)
          for (final (a, b, kind) in tokens[i]) '${kind.name} ${lines[i].substring(a, b)}'
      ];
    }

    expect(colored('a.pkb', ["BEGIN /* x", "y */ v := 'a'; -- z"]),
        ['keyword BEGIN', 'comment /* x', 'comment y */', "string 'a'", 'comment -- z']);
    expect(colored('a.py', ['def f():  # c', '  """doc', '  more"""', "  return '#'"]),
        ['keyword def', 'comment # c', 'string """doc', 'string   more"""', 'keyword return', "string '#'"]);
    expect(colored('a.xml', ['<a id="1">don\'t 5</a> <!-- n -->']),
        ['keyword <a', 'number id', 'string "1"', 'keyword >', 'keyword </a', 'keyword >', 'comment <!-- n -->']);
    expect(colored('a.html', ['<br/>']), ['keyword <br', 'keyword />']);
    expect(colored('a.json', ['{"k": "v//", "n": -2.5, "b": true}']),
        ['keyword "k"', 'string "v//"', 'keyword "n"', 'number -2.5', 'keyword "b"', 'keyword true']);
    expect(colored('a.yml', ['  - name: "x" # c', "note: it's on", 'url: http://h/#top']),
        ['keyword name', 'string "x"', 'comment # c', 'keyword note', 'keyword on', 'keyword url']);
    expect(colored('a.properties', ['# c', 'db.url=jdbc:x#1', 'n : 5']),
        ['comment # c', 'keyword db.url', 'number 1', 'keyword n', 'number 5']);
    expect(colored('a.txt', ['select 1']), isEmpty);
  });

  test('blank lines can be ignored', () {
    final a = ['one\n', 'two\n', '\n', 'three\n', 'end\n'];
    final b = ['\n', 'one\n', '  \n', '\n', 'two\n', 'three\n', 'END\n', '\n'];
    expect(diffHunks(a, b).length, greaterThan(1));
    final hunks = diffHunks(a, b, ignoreBlankLines: true);
    expect(hunks, [const Hunk(4, 5, 6, 7)]);
    final rows = diffRows(a.length, b.length, hunks, blank: (side, i) => isBlank((side == 0 ? a : b)[i]));
    // Every line appears once, in order, and unchanged rows pair equal text.
    expect([for (final r in rows) ?r.left], [0, 1, 2, 3, 4]);
    expect([for (final r in rows) ?r.right], [0, 1, 2, 3, 4, 5, 6, 7]);
    for (final r in rows) {
      if (r.hunk == null && r.left != null && r.right != null) expect(a[r.left!].trim(), b[r.right!].trim());
    }
    expect(diffHunks(['x\n'], ['\n', 'x\n', '\n'], ignoreBlankLines: true), isEmpty);
    expect(diffHunks(<String>[], ['\n', 'x\n'], ignoreBlankLines: true), [const Hunk(0, 0, 1, 2)]);
  });
}
