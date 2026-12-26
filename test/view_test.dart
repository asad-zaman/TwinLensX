import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:twinlens/presentation/shared/code_line.dart';

import 'package:twinlens/data/file_settings.dart';
import 'package:twinlens/domain/settings.dart';

import 'support.dart';

void main() {
  useOwnFolder();

  testWidgets('case and comments can be ignored', (tester) async {
    await open(tester, [file('a.sql', "SELECT 1; -- old\nx := 'A';\n"), file('b.sql', "select 1; -- new\nx := 'A';\n")]);
    expect(find.text('1 of 1 difference'), findsOneWidget);
    await press(tester, 'Ignore');
    await press(tester, 'Ignore case, except in quotes');
    expect(find.text('1 of 1 difference'), findsOneWidget);
    await press(tester, 'Ignore (1)');
    await press(tester, 'Ignore comments');
    expect(find.text('Only ignored differences'), findsOneWidget);
  });

  testWidgets('zoom keys change the text size and it is remembered', (tester) async {
    await open(tester, [file('a.sql', 'a;\n'), file('b.sql', 'b;\n')]);
    final before = tester.getSize(find.byType(CodeLine).first).height;
    await shortcut(tester, LogicalKeyboardKey.equal);
    await shortcut(tester, LogicalKeyboardKey.equal);
    expect(tester.getSize(find.byType(CodeLine).first).height, greaterThan(before));
    expect(FileSettings(dir.path).codeView.size, 14);
    await shortcut(tester, LogicalKeyboardKey.digit0);
    expect(tester.getSize(find.byType(CodeLine).first).height, before);
  });

  testWidgets('long lines wrap, and clicking a lower row edits there', (tester) async {
    final long = [for (var i = 0; i < 60; i++) 'word$i'].join(' ');
    final a = file('a.txt', '$long\nshort\n'), b = file('b.txt', '$long changed\nshort\n');
    await open(tester, [a, b]);
    final before = tester.getSize(find.byType(CodeLine).first).height;
    await press(tester, 'Wrap long lines');
    final line = find.byType(CodeLine).first;
    final high = tester.getSize(line).height;
    expect(high, greaterThan(before));
    // Just after the line numbers on the second row: the first character that was carried over.
    await tester.tapAt(tester.getTopLeft(line) + Offset(const CodeView().numberWidth(2) + 1, const CodeView().rowHeight * 1.5));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), '$long!');
    await tester.pump(const Duration(milliseconds: 300));
    await shortcut(tester, LogicalKeyboardKey.keyS);
    expect(File(a).readAsStringSync(), '$long!\nshort\n');
    // The last line is still found under the tall one.
    await tester.tap(code('short').first);
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(find.byType(EditableText)).controller.text, 'short');
  });

  testWidgets('spaces and tabs can be shown', (tester) async {
    await open(tester, [file('a.txt', 'a b\tc\n'), file('b.txt', 'a b c\n')]);
    await press(tester, 'Show spaces and tabs');
    expect(code('a·b→   c'), findsOneWidget);
    expect(code('a·b·c'), findsOneWidget);
  });

  testWidgets('swapped sides are saved to their own files', (tester) async {
    final a = file('a.txt', 'one\nleft\n'), b = file('b.txt', 'one\nright\n');
    await open(tester, [a, b]);
    await press(tester, 'Swap sides');
    expect(tester.getCenter(code('right')).dx, lessThan(tester.getCenter(code('left')).dx));
    await press(tester, 'Move Right');
    await press(tester, 'Save');
    expect(File(a).readAsStringSync(), 'one\nright\n');
    expect(File(b).readAsStringSync(), 'one\nright\n');
    await press(tester, 'Undo');
    await press(tester, 'Save');
    expect(File(a).readAsStringSync(), 'one\nleft\n');
  });

  testWidgets('a file saved elsewhere is read again, unless there are edits here', (tester) async {
    final a = file('a.txt', 'one\n'), b = file('b.txt', 'two\n');
    await open(tester, [a, b]);
    File(b).writeAsStringSync('from toad\n');
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(code('from toad'), findsOneWidget);

    await press(tester, 'Move Right');
    File(b).writeAsStringSync('once more, longer\n');
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(code('once more'), findsNothing);
    await press(tester, 'Keep mine');
    await press(tester, 'Save');
    expect(File(b).readAsStringSync(), 'one\n');
    // Its own save is not taken for somebody else's.
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Keep mine'), findsNothing);
  });

  testWidgets('encoding and line endings are shown', (tester) async {
    await open(tester, [file('a.txt', 'one\r\n'), file('b.txt', 'one\n')]);
    expect(find.text('UTF-8 · CRLF'), findsOneWidget);
    expect(find.text('UTF-8 · LF'), findsOneWidget);
  });
}
