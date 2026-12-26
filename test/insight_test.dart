import 'package:flutter_test/flutter_test.dart';
import 'package:twinlens/domain/insight.dart';
import 'package:twinlens/domain/line_diff.dart';
import 'package:twinlens/domain/report.dart';

void main() {
  String marked(String text, List<Range> ranges) =>
      [for (final (a, b) in ranges) text.substring(a, b)].join('|');

  test('two changes on one line are marked separately', () {
    const a = "pay(v_amount, 'BDT', 1);", b = "pay(v_total, 'BDT', 2);";
    final (x, y) = wordDiff(a, b);
    expect(marked(a, x), 'v_amount|1');
    expect(marked(b, y), 'v_total|2');
  });

  test('a moved block is recognised, a single moved line is not', () {
    const block = ['PROCEDURE p IS\n', 'BEGIN\n', '  log_it;\n', 'END p;\n'];
    final a = [...block, 'one;\n', 'two;\n', 'three;\n', 'four;\n', 'five;\n'];
    final b = ['one;\n', 'two;\n', 'three;\n', 'four;\n', 'five;\n', ...block];
    final (from, to) = movedLines(a, b, diffHunks(a, b));
    expect(from, {0: 5, 1: 6, 2: 7, 3: 8});
    expect(to, {5: 0, 6: 1, 7: 2, 8: 3});
    final c = ['x;\n', 'one;\n', 'two;\n'], d = ['one;\n', 'two;\n', 'x;\n'];
    expect(movedLines(c, d, diffHunks(c, d)).$1, isEmpty);
  });

  test('procedures and functions are listed, commented ones are not', () {
    final found = outline([
      'CREATE OR REPLACE PACKAGE BODY bank.dpk_pay AS\n',
      '/*\n',
      'PROCEDURE old_one IS\n',
      '*/\n',
      '  PROCEDURE pay (p IN NUMBER) IS\n',
      '  END pay;\n',
      '  -- FUNCTION gone\n',
      '  function total return number is\n',
      'END;\n'
    ], 'a.pkb');
    expect([for (final s in found) '${s.kind} ${s.name} ${s.line}-${s.end}'],
        ['package body bank.dpk_pay 0-4', 'procedure pay 4-7', 'function total 7-9']);
  });

  test('unchanged stretches fold around the changes', () {
    final view = fold(30, (i) => i == 15);
    expect([for (final s in view) s.folded ? '${s.start}..${s.end}' : '${s.start}'],
        ['0..12', '12', '13', '14', '15', '16', '17', '18', '19..30']);
    expect(fold(30, (i) => i == 15, open: {0}).length, 20);
    expect(fold(3, (i) => false, hide: false).length, 3);
  });

  test('the report holds the changes and escapes the text', () {
    final a = [for (var i = 0; i < 20; i++) 'line $i\n', 'if a < b then\n'];
    final b = [...a]..[20] = 'if a < c then\n';
    final rows = diffRows(a.length, b.length, diffHunks(a, b));
    final html = htmlReport('old.sql', 'new.sql', a, b, rows, DateTime(2026, 12, 23, 10, 30));
    expect(html, contains('1 difference &middot; 2026-12-23 10:30'));
    expect(html, contains('if a &lt; <mark>c</mark> then'));
    expect(html, contains('unchanged lines'));
    expect(html, isNot(contains('line 2<')));
  });

  List<String> listed(String name, List<String> lines) =>
      [for (final s in outline(lines, name)) '${s.kind} ${s.name} ${s.line}'];

  test('classes and methods of C-style files', () {
    expect(
        listed('A.java', [
          'public class A {\n',
          '  private int x = compute(1);\n',
          '  public static List<String> names(int a) throws IOException {\n',
          '    if (a > 0) {\n',
          '    return new Thing(a) {\n',
          '    } else if (ready(a)) {\n',
          '  }\n',
          '  // void gone() {\n',
          '  void long(\n',
          '      int a) {\n',
          '}\n'
        ]),
        ['class A 0', 'method names 2', 'method long 8']);
    expect(
        listed('a.ts', [
          'export function load(id) {\n',
          'const save = async (x) => {\n',
          'class B {\n',
          '  run(x) {\n',
          '    for (const i of x) {\n'
        ]),
        ['function load 0', 'method save 1', 'class B 2', 'method run 3']);
    expect(listed('a.go', ['func (s *Server) Start() error {\n']), ['func Start 0']);
    expect(listed('a.dart', ['  Widget build(BuildContext context) => Text(x);\n']), ['method build 0']);
  });

  test('keys of JSON, YAML and properties files', () {
    expect(listed('a.json', ['{\n', '  "name": "x{",\n', '  "deps": {\n', '    "inner": 1\n', '  },\n', '  "list": [{"deep": 1}]\n', '}\n']),
        ['key name 1', 'key deps 2', 'key list 5']);
    expect(listed('a.yml', ['server:\n', '  port: 1\n', '# no: 1\n', '- item: 2\n', 'spring:\n']), ['key server 0', 'key spring 4']);
    expect(listed('a.properties', ['# c=1\n', 'db.url=jdbc:x\n', 'name : y\n', '\n']), ['key db.url 1', 'key name 2']);
  });

  test('elements of XML and headings of HTML', () {
    expect(
        listed('a.xml', [
          '<?xml version="1.0"?>\n',
          '<beans>\n',
          '  <!-- <bean id="old"/> -->\n',
          '  <bean id="pay">\n',
          '    <property name="x"/>\n',
          '  </bean>\n',
          '  <import resource="a>b"/>\n',
          '</beans>\n'
        ]),
        ['bean pay 3', 'element import 6']);
    expect(listed('a.html', ['<h1>Top <b>title</b></h1>\n', '<br>\n', '<div id="main">\n', '<p>x</p>\n']),
        ['h1 Top title 0', 'div main 2']);
    expect(listed('a.txt', ['procedure x is\n']), isEmpty);
    expect(listed('a', ['class X {\n']), isEmpty);
  });

  test('calls that take a block are not listed as methods', () {
    expect(
        listed('a.dart', [
          '  void load() {\n',
          '    setState(() {\n',
          "      textTool('Ignore (x)', () {\n",
          '      LayoutBuilder(builder: (_, box) {\n',
          "          ? item('Move', () => go())\n",
          '      const SizedBox(\n',
          '  Widget box(String hint, double width,\n',
          '  Future<void> pick(int side, {\n',
          '  (int, int) get span => (1, 2);\n',
          '  (int, int) ends(int a) {\n',
          '  testWidgets(\'x\', (tester) async {\n'
        ]),
        ['method load 0', 'method box 6', 'method pick 7', 'method ends 9']);
    expect(listed('a.cs', ['  public void Run(int a)\n', '  {\n', '  Call(a)\n']), ['method Run 0']);
  });
}
