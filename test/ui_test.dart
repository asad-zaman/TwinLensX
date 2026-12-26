import 'package:twinlens/domain/text_file.dart';
import 'package:twinlens/domain/line_diff.dart';
import 'package:twinlens/domain/insight.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:twinlens/main.dart';
import 'package:twinlens/presentation/compare/compare_screen.dart';
import 'package:twinlens/domain/outline_entries.dart';
import 'package:twinlens/presentation/shared/picker.dart';
import 'package:twinlens/presentation/shell/workspace.dart';
import 'package:twinlens/presentation/shared/theme.dart';
import 'package:twinlens/presentation/shared/toolbar.dart';
import 'package:twinlens/presentation/compare/overview.dart';
import 'package:twinlens/presentation/compare/panels.dart';
import 'package:twinlens/application/merge_controller.dart';
import 'package:twinlens/application/settings.dart';
import 'package:twinlens/application/workspace.dart';
import 'package:twinlens/data/file_settings.dart';
import 'package:twinlens/data/platform_services.dart';
import 'package:twinlens/domain/settings.dart';

import 'support.dart';

void main() {
  useOwnFolder();

  testWidgets('copy, save and undo in a file comparison', (tester) async {
    final a = file('a', 'x\nleft\nz\n'), b = file('b', 'x\nright\nz\n');
    await open(tester, [a, b]);
    expect(find.textContaining('1 difference'), findsOneWidget);
    await press(tester, 'Move Right');
    await press(tester, 'Save');
    expect(File(b).readAsStringSync(), 'x\nleft\nz\n');
    await press(tester, 'Undo');
    await press(tester, 'Save');
    expect(File(b).readAsStringSync(), 'x\nright\nz\n');
  });

  testWidgets('dragged or shift-clicked lines are the only ones copied', (tester) async {
    final a = file('a', 'top\nA1\nA2\nA3\nA4\nend\n'), b = file('b', 'top\nB1\nB2\nB3\nB4\nend\n');
    await open(tester, [a, b]);
    Offset at(String text) => tester.getCenter(find.textContaining(text, findRichText: true).first);
    await tester.dragFrom(at('A2'), at('A3') - at('A2'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(find.textContaining('2 lines selected'), findsOneWidget);
    await press(tester, 'Move Right');
    await press(tester, 'Save');
    expect(File(b).readAsStringSync(), 'top\nB1\nA2\nA3\nB4\nend\n');
    await press(tester, 'Undo');
    await tester.tapAt(at('B3'));
    await tester.pump(const Duration(seconds: 1));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tapAt(at('B4'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    await press(tester, 'Move Left');
    await press(tester, 'Save');
    expect(File(a).readAsStringSync(), 'top\nA1\nA2\nB3\nB4\nend\n');
  });

  testWidgets('arrows between the panes move a whole change', (tester) async {
    final a = file('a', 'A1\nA2\nsame\nx\nend\n'), b = file('b', 'B1\nB2\nsame\ny\nend\n');
    await open(tester, [a, b]);
    expect(find.byTooltip('Move this change right'), findsNWidgets(2));
    await tester.tap(find.byTooltip('Move this change right').first);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Move this change right'), findsOneWidget);
    await tester.tap(find.byTooltip('Move this change left'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Move this change left'), findsNothing);
    await press(tester, 'Save');
    expect(File(b).readAsStringSync(), 'A1\nA2\nsame\ny\nend\n');
    expect(File(a).readAsStringSync(), 'A1\nA2\nsame\ny\nend\n');
  });

  testWidgets('arrows on a selection move only those lines', (tester) async {
    final a = file('a', 'top\nA1\nA2\nA3\nA4\nend\n'), b = file('b', 'top\nB1\nB2\nB3\nB4\nend\n');
    await open(tester, [a, b]);
    // Opening jumps to the first difference, which is not a selection by the user.
    expect(find.byTooltip('Move selected lines right'), findsNothing);
    Offset at(String text) => tester.getCenter(find.textContaining(text, findRichText: true).first);
    await tester.dragFrom(at('A2'), at('A3') - at('A2'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Move selected lines right'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Move selected lines right'), findsNothing);
    await press(tester, 'Save');
    expect(File(b).readAsStringSync(), 'top\nB1\nA2\nA3\nB4\nend\n');
  });

  testWidgets('ignoring blank lines hides extra empty lines', (tester) async {
    final a = file('a', 'x\ny\n'), b = file('b', 'x\n\n\ny\n');
    await open(tester, [a, b]);
    expect(find.textContaining('1 difference'), findsOneWidget);
    await press(tester, 'Ignore');
    await press(tester, 'Ignore blank lines');
    expect(find.text('Only ignored differences'), findsOneWidget);
    await press(tester, 'Ignore (1)');
    await press(tester, 'Ignore blank lines');
    expect(find.textContaining('1 difference'), findsOneWidget);
  });

  testWidgets('one line inside a larger change moves alone', (tester) async {
    final a = file('a', 'top\nA1\nA2\nA3\nend\n'), b = file('b', 'top\nB1\nB2\nB3\nend\n');
    await open(tester, [a, b]);
    await tester.tapAt(tester.getCenter(find.textContaining('A2', findRichText: true).first));
    await tester.pumpAndSettle();
    await press(tester, 'Move Right');
    await press(tester, 'Save');
    expect(File(b).readAsStringSync(), 'top\nB1\nA2\nB3\nend\n');
  });

  testWidgets('selected lines missing on one side are inserted or removed', (tester) async {
    final a = file('a', 'top\nn1\nn2\nn3\nend\n'), b = file('b', 'top\nend\n');
    await open(tester, [a, b]);
    Offset at(String text) => tester.getCenter(find.textContaining(text, findRichText: true).first);
    await tester.dragFrom(at('n2'), at('n3') - at('n2'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await press(tester, 'Move Right');
    await press(tester, 'Save');
    expect(File(b).readAsStringSync(), 'top\nn2\nn3\nend\n');
  });

  testWidgets('right-click menu copies, pastes, moves and undoes', (tester) async {
    String? clipboard;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') clipboard = (call.arguments as Map)['text'] as String;
      if (call.method == 'Clipboard.getData') return {'text': clipboard};
      return null;
    });
    final a = file('a', 'top\nL1\nL2\nend\n'), b = file('b', 'top\nR1\nR2\nend\n');
    await open(tester, [a, b]);
    Future<void> choose(String line, String item) async {
      await tester.tapAt(tester.getCenter(find.textContaining(line, findRichText: true).first), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      // Each side offers only the move towards the other one.
      final other = line.startsWith('L') ? 'Move Left' : 'Move Right';
      expect(find.widgetWithText(PopupMenuItem<VoidCallback>, other), findsNothing);
      await tester.tap(find.widgetWithText(PopupMenuItem<VoidCallback>, item));
      await tester.pumpAndSettle();
    }

    Future<String> saved(String path) async {
      await press(tester, 'Save');
      return File(path).readAsStringSync();
    }

    await choose('L1', 'Copy');
    expect(clipboard, 'L1\n');
    await choose('R2', 'Paste');
    expect(await saved(b), 'top\nR1\nL1\nend\n');
    await choose('L1', 'Undo');
    expect(await saved(b), 'top\nR1\nR2\nend\n');
    await choose('L1', 'Move Right');
    expect(await saved(b), 'top\nL1\nR2\nend\n');
    await choose('L1', 'Undo');
    await choose('R1', 'Move Left');
    expect(await saved(a), 'top\nR1\nL2\nend\n');
  });

  testWidgets('select all, then copy takes the whole clicked file', (tester) async {
    String? clipboard;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') clipboard = (call.arguments as Map)['text'] as String;
      return null;
    });
    final a = file('a', 'top\nL1\nend\n'), b = file('b', 'top\nR1\nR2\nend\n');
    await open(tester, [a, b]);
    await tester.tapAt(tester.getCenter(find.textContaining('R1', findRichText: true).first));
    await tester.pumpAndSettle();
    final modifier = Platform.isMacOS ? LogicalKeyboardKey.metaLeft : LogicalKeyboardKey.controlLeft;
    await tester.sendKeyDownEvent(modifier);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(modifier);
    await tester.pumpAndSettle();
    expect(clipboard, 'top\nR1\nR2\nend\n');
  });

  testWidgets('refresh reads the files again and asks before dropping edits', (tester) async {
    final a = file('a', 'same\n'), b = file('b', 'same\n');
    await open(tester, [a, b]);
    expect(find.textContaining('No differences'), findsOneWidget);
    File(b).writeAsStringSync('outside\n');
    await press(tester, 'Refresh');
    expect(find.textContaining('1 difference'), findsOneWidget);
    await press(tester, 'Next difference');
    await press(tester, 'Move Right');
    await press(tester, 'Refresh');
    await press(tester, 'Cancel');
    expect(find.textContaining('No differences'), findsOneWidget);
    await press(tester, 'Refresh');
    await press(tester, 'Reload');
    expect(find.textContaining('1 difference'), findsOneWidget);
  });

  testWidgets('each pane refreshes only its own file', (tester) async {
    final a = file('a', 'x\nsame\n'), b = file('b', 'x\nsame\n');
    await open(tester, [a, b]);
    File(a).writeAsStringSync('new left\nsame\n');
    File(b).writeAsStringSync('new right\nsame\n');
    await press(tester, 'Refresh right file');
    expect(find.textContaining('new right', findRichText: true), findsOneWidget);
    expect(find.textContaining('new left', findRichText: true), findsNothing);
    await press(tester, 'Refresh left file');
    expect(find.textContaining('new left', findRichText: true), findsOneWidget);
  });

  testWidgets('the theme button shows the choice even when the colours stay the same', (tester) async {
    for (final system in Brightness.values) {
      tester.platformDispatcher.platformBrightnessTestValue = system;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await tester.pumpWidget(const SizedBox());
      await open(tester, []);
      final same = system == Brightness.light ? 'Light' : 'Dark';
      final icon = system == Brightness.light ? Icons.light_mode_outlined : Icons.dark_mode_outlined;
      for (final (choice, shown) in [(same, icon), ('Follow system', Icons.brightness_auto_outlined), (same, icon)]) {
        await press(tester, 'Light or dark');
        await press(tester, choice);
        expect(find.byIcon(shown), findsOneWidget);
        final button = tester.widget<PopupMenuButton<ThemeMode>>(find.byType(PopupMenuButton<ThemeMode>));
        expect(button.initialValue!.name, state(tester).read(themeProvider).name);
      }
      state(tester).read(themeProvider.notifier).choose(AppTheme.system);
    }
  });

  testWidgets('the chosen theme applies and is remembered', (tester) async {
    await open(tester, []);
    await press(tester, 'Light or dark');
    await press(tester, 'Dark');
    expect(Theme.of(tester.element(find.byType(FileDiffScreen))).brightness, Brightness.dark);
    expect(FileSettings(dir.path).theme, AppTheme.dark);
  });

  testWidgets('every toolbar capsule has the same height', (tester) async {
    await open(tester, [file('a', 'one\n'), file('b', 'two\n')]);
    final capsules = find.descendant(of: find.byType(Toolbar), matching: find.byType(Glass));
    expect(capsules, findsNWidgets(6));
    expect({for (var i = 0; i < 6; i++) tester.getSize(capsules.at(i)).height}, {Toolbar.height});
  });

  /// Clicks a line, then puts the cursor [column] characters into it.
  Future<TextEditingController> cursor(WidgetTester tester, String text, int column) async {
    await tester.tap(find.textContaining(text, findRichText: true).first);
    await tester.pumpAndSettle();
    final box = tester.widget<TextField>(find.byType(TextField)).controller!;
    box.selection = TextSelection.collapsed(offset: column);
    return box;
  }

  testWidgets('Enter splits a line and Backspace or Delete joins it again', (tester) async {
    final a = file('a', 'x\n'), b = file('b', 'onetwo\nlast\n');
    await open(tester, [a, b]);
    await cursor(tester, 'onetwo', 3);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await press(tester, 'Save');
    expect(File(b).readAsStringSync(), 'one\ntwo\nlast\n');
    await cursor(tester, 'two', 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pumpAndSettle();
    await press(tester, 'Save');
    expect(File(b).readAsStringSync(), 'onetwo\nlast\n');
    await cursor(tester, 'onetwo', 6);
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    await press(tester, 'Save');
    expect(File(b).readAsStringSync(), 'onetwolast\n');
  });

  testWidgets('arrow keys keep the typing, and a paste becomes lines', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform,
        (call) async => call.method == 'Clipboard.getData' ? {'text': 'p1\np2'} : null);
    final a = file('a', 'x\n'), b = file('b', 'first\nsecond\n');
    await open(tester, [a, b]);
    await cursor(tester, 'first', 0);
    await tester.enterText(find.byType(TextField), 'FIRST');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    final box = tester.widget<TextField>(find.byType(TextField)).controller!;
    expect(box.text, 'second');
    box.selection = const TextSelection(baseOffset: 0, extentOffset: 6);
    Actions.invoke(tester.element(find.byType(EditableText)), const PasteTextIntent(SelectionChangedCause.keyboard));
    await tester.pumpAndSettle();
    await press(tester, 'Save');
    expect(File(b).readAsStringSync(), 'FIRST\np1\np2\n');
  });

  testWidgets('the difference follows the typing, and Undo takes the whole edit back', (tester) async {
    final a = file('a', 'same\n'), b = file('b', 'same\n');
    await open(tester, [a, b]);
    await cursor(tester, 'same', 0);
    Future<void> type(String text) async {
      await tester.enterText(find.byType(TextField), text);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
    }

    await type('sam');
    expect(find.textContaining('1 difference'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    await type('same');
    expect(find.textContaining('No differences'), findsOneWidget);
    await type('changed');
    expect(find.textContaining('1 difference'), findsOneWidget);
    await press(tester, 'Undo');
    expect(find.textContaining('No differences'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('typing in an empty place adds a line, and it counts as unsaved', (tester) async {
    final a = file('a', 'top\nextra\n'), b = file('b', 'top\n');
    await open(tester, [a, b]);
    final gap = tester.getCenter(find.textContaining('extra', findRichText: true).first);
    await tester.tapAt(Offset(1300 - gap.dx, gap.dy));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'typed');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Close tab'));
    await tester.pumpAndSettle();
    await press(tester, 'Cancel');
    await press(tester, 'Save');
    expect(File(b).readAsStringSync(), 'top\ntyped\n');
  });

  testWidgets('a clicked line can be typed in', (tester) async {
    final a = file('a', 'one\n'), b = file('b', 'two\n');
    await open(tester, [a, b]);
    final line = find.textContaining('two', findRichText: true).first;
    await tester.tap(line);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'three');
    await press(tester, 'Save');
    expect(File(b).readAsStringSync(), 'three\n');
  });

  testWidgets('the overview jumps to the end of a long file', (tester) async {
    final lines = [for (var i = 0; i < 2000; i++) 'line $i\n'];
    final a = file('a', lines.join());
    final b = file('b', (lines..[1990] = 'changed\n'..[5] = 'early\n').join());
    await open(tester, [a, b]);
    final box = tester.getRect(find.byType(Overview));
    await tester.tapAt(Offset(box.center.dx, box.bottom - 3));
    await tester.pumpAndSettle();
    expect(find.textContaining('line 1999', findRichText: true), findsWidgets);
  });

  testWidgets('a conflict is resolved and saved', (tester) async {
    final base = file('base', 'a\nb\nc\n'), local = file('local', 'a\nL\nc\n'), remote = file('remote', 'a\nR\nc\n');
    final out = file('out', '');
    await open(tester, ['--merge', local, remote, base, out]);
    expect(find.text('1 conflict left'), findsOneWidget);
    await press(tester, 'Use Both');
    await press(tester, 'Save Merge');
    expect(File(out).readAsStringSync(), 'a\nL\nR\nc\n');
    expect(state(tester).read(mergeSucceededProvider), isTrue);
  });

  testWidgets('each conflict is settled by its own buttons and undone again', (tester) async {
    final base = file('base', 'a\nb\nc\nd\ne\n'), local = file('local', 'a\nL1\nc\nL2\ne\n'), remote = file('remote', 'a\nR1\nc\nR2\ne\n');
    final out = file('out', '');
    await open(tester, ['--merge', local, remote, base, out]);
    expect(find.text('2 conflicts left'), findsOneWidget);
    expect(find.textContaining('<<<<<<<', findRichText: true), findsNothing);
    await tester.tap(find.text('Use Remote').last);
    await tester.pumpAndSettle();
    expect(find.text('Conflict 1 of 1'), findsOneWidget);
    await press(tester, 'Undo');
    expect(find.text('Conflict 2 of 2'), findsOneWidget);
    await tester.tap(find.text('Use Local').first);
    await tester.pumpAndSettle();
    await press(tester, 'Use Remote');
    expect(find.text('No conflicts left'), findsOneWidget);
    await press(tester, 'Save Merge');
    expect(File(out).readAsStringSync(), 'a\nL1\nc\nR2\ne\n');
  });

  testWidgets('every screen fits the smallest window', (tester) async {
    Future<void> small(List<String> args) async {
      await tester.pumpWidget(const SizedBox());
      tester.view.physicalSize = const Size(760, 480);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(app(args));
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    final a = file('a.sql', 'x\nPROCEDURE p IS\nPROCEDURE q IS\n'), b = file('b.sql', 'y\nPROCEDURE p IS\nPROCEDURE r IS\n');
    await small([]);
    await small([a, b]);
    await small([a, a]);
    await small(['--merge', a, b, file('base', 'z\n'), '${dir.path}/out']);
    for (final d in ['l', 'r']) {
      Directory('${dir.path}/$d').createSync();
      file('$d/one', d);
    }
    await small(['${dir.path}/l', '${dir.path}/r']);
    expect(find.text('1 file differs'), findsOneWidget);
  });

  testWidgets('two equal files are said to be identical', (tester) async {
    await open(tester, [file('a', 'x\n'), file('b', 'x\n')]);
    expect(find.text('No differences'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await open(tester, [file('c', 'x\n'), file('d', 'y\nz\n')]);
    expect(find.text('No differences'), findsNothing);
  });

  /// Answers the system picker with these paths, one per click.
  void picks(WidgetTester tester, List<String> answers) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(platformChannel, (_) async => answers.removeAt(0));
  }

  testWidgets('a blank window compares the files picked in its path bars', (tester) async {
    picks(tester, [file('a', 'one\n'), file('b', 'two\n')]);
    await open(tester, []);
    expect(find.byType(TextField), findsNWidgets(2));
    await press(tester, 'Choose left file or folder');
    expect(find.byType(TextField), findsOneWidget);
    await press(tester, 'Choose right file or folder');
    expect(find.byType(TextField), findsNothing);
    expect(find.textContaining('1 difference'), findsOneWidget);
  });

  testWidgets('text can be pasted anywhere on a start card, and the cursor stays', (tester) async {
    await open(tester, []);
    expect(find.text('What do you want to compare?'), findsOneWidget);
    expect(find.text('Recent'), findsNothing);
    await tester.tap(find.text('Left side'), warnIfMissed: false);
    await tester.pumpAndSettle();
    final state = tester.state<EditableTextState>(find.byType(EditableText).first);
    expect(state.widget.focusNode.hasFocus, isTrue);
    await tester.enterText(find.byType(TextField).first, 'a');
    await tester.pumpAndSettle();
    expect(find.text('What do you want to compare?'), findsNothing);
    expect(find.text('Right side'), findsOneWidget);
    expect(tester.state(find.byType(EditableText).first), same(state));
    expect(state.widget.focusNode.hasFocus, isTrue);
    // Clearing the box does not bring the start view back.
    await tester.enterText(find.byType(TextField).first, '');
    await tester.pumpAndSettle();
    expect(find.text('What do you want to compare?'), findsNothing);
  });

  testWidgets('text pasted into both panes is compared', (tester) async {
    await open(tester, []);
    await tester.enterText(find.byType(TextField).first, 'BEGIN\n  a := 1;\nEND;');
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNWidgets(2));
    await tester.enterText(find.byType(TextField).last, 'BEGIN\n  a := 2;\nEND;\n');
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.textContaining('1 difference'), findsOneWidget);
    await press(tester, 'Move Right');
    expect(find.textContaining('No differences'), findsOneWidget);
  });

  Future<void> shortcut(WidgetTester tester, LogicalKeyboardKey key) async {
    final modifier = Platform.isMacOS ? LogicalKeyboardKey.metaLeft : LogicalKeyboardKey.controlLeft;
    await tester.sendKeyDownEvent(modifier);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(modifier);
    await tester.pumpAndSettle();
  }

  /// A long package: one changed procedure near the end.
  (String, String) longPackage() {
    String body(String value) => [
          'CREATE OR REPLACE PACKAGE BODY dpk AS\n',
          for (var p = 0; p < 20; p++) ...[
            'PROCEDURE step_$p IS\n',
            'BEGIN\n',
            for (var i = 0; i < 6; i++) '  call_${p}_$i;\n',
            if (p == 17) '  v_status := $value;\n',
            'END step_$p;\n',
          ],
          'END;\n',
        ].join();
    return (file('old.pkb', body('1')), file('new.pkb', body('2')));
  }

  testWidgets('Find steps through matches and a line number can be typed', (tester) async {
    final (a, b) = longPackage();
    await open(tester, [a, b]);
    await shortcut(tester, LogicalKeyboardKey.keyF);
    await tester.enterText(find.widgetWithText(TextField, 'Find in both panes'), 'CALL_3_5');
    await tester.pumpAndSettle();
    await press(tester, 'Next match');
    expect(find.text('1 of 2'), findsOneWidget);
    expect(find.textContaining('call_3_5', findRichText: true), findsNWidgets(2));
    await press(tester, 'Next match');
    expect(find.text('2 of 2'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Line number'), '2');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.textContaining('PROCEDURE step_0 ', findRichText: true), findsWidgets);
    await press(tester, 'Close find');
    expect(find.text('Find in both panes'), findsNothing);
  });

  testWidgets('the procedure list marks what changed and jumps to it', (tester) async {
    final (a, b) = longPackage();
    await open(tester, [a, b]);
    await press(tester, 'Changed only');
    final panel = find.byType(OutlinePanel);
    expect(find.descendant(of: panel, matching: find.text('step_17')), findsOneWidget);
    expect(find.descendant(of: panel, matching: find.text('step_3')), findsNothing);
    await press(tester, 'Changed only');
    await tester.tap(find.descendant(of: panel, matching: find.text('step_1')));
    await tester.pumpAndSettle();
    expect(find.textContaining('PROCEDURE step_1 ', findRichText: true), findsWidgets);
  });

  testWidgets('the list is open by default, stays closed once closed, and hides when empty', (tester) async {
    final (a, b) = longPackage();
    await open(tester, [a, b]);
    expect(find.byType(OutlinePanel), findsOneWidget);
    await press(tester, 'Outline');
    expect(find.byType(OutlinePanel), findsNothing);
    expect(FileSettings(dir.path).outline, isFalse);
    await press(tester, 'Outline');
    expect(find.byType(OutlinePanel), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await open(tester, [file('a.txt', 'x\n'), file('b.txt', 'y\n')]);
    expect(find.byType(OutlinePanel), findsNothing);
    await press(tester, 'Outline');
    expect(find.text('There is nothing to list in this file.'), findsOneWidget);
  });

  testWidgets('a file holding one procedure has no list, even under another schema', (tester) async {
    String source(String name, int n) => 'CREATE OR REPLACE PROCEDURE $name (p IN NUMBER) IS\nBEGIN\n  a := $n;\nEND;\n';
    await open(tester, [file('a.prc', source('IBANKING.dpr_x', 1)), file('b.prc', source('MYBANK.dpr_x', 2))]);
    expect(find.byType(OutlinePanel), findsNothing);
    await tester.pumpWidget(const SizedBox());
    // A second procedure makes the list useful again.
    await open(tester, [file('c.prc', source('dpr_x', 1)), file('d.prc', source('dpr_x', 1) + source('dpr_y', 2))]);
    expect(find.byType(OutlinePanel), findsOneWidget);
  });

  testWidgets('unchanged lines can be hidden and opened again', (tester) async {
    final (a, b) = longPackage();
    await open(tester, [a, b]);
    await press(tester, 'Hide unchanged lines');
    expect(find.textContaining('unchanged lines'), findsNWidgets(2));
    expect(find.textContaining('call_0_0', findRichText: true), findsNothing);
    // Opening the first fold brings its lines back; the later fold is now far below.
    await tester.tap(find.textContaining('unchanged lines').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('call_0_0', findRichText: true), findsWidgets);
    await press(tester, 'Show all lines');
    expect(find.textContaining('unchanged lines'), findsNothing);
  });

  testWidgets('a change far to the right is scrolled into view, and back', (tester) async {
    final long = 'x' * 150;
    final a = file('a.txt', '$long ONE\nsame\nshort1\n'), b = file('b.txt', '$long TWO\nsame\nshort2\n');
    await open(tester, [a, b]);
    double left(String text) => tester.getTopLeft(find.textContaining(text, findRichText: true).first).dx;
    // The text starts left of its pane, so its end is inside.
    expect(left('ONE'), lessThan(0));
    final width = tester.getSize(find.textContaining('ONE', findRichText: true).first).width;
    expect(left('ONE') + width, inExclusiveRange(300, 628));
    await press(tester, 'Next difference');
    expect(left('ONE'), greaterThan(0));
    await press(tester, 'Previous difference');
    expect(left('ONE'), lessThan(0));
    await press(tester, 'Find');
    await tester.enterText(find.widgetWithText(TextField, 'Line number'), '2');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(left('ONE'), greaterThan(0));
  });

  test('a removed procedure is listed where it was', () {
    List<Symbol> read(List<String> names) =>
        outline([for (final n in names) ...['PROCEDURE $n IS\n', 'BEGIN\n', 'END $n;\n']], 'a.pkb');
    final entries = outlineEntries(read(['a', 'gone', 'b']), read(['a', 'b']), const [], {});
    expect([for (final e in entries) e.symbol.name], ['a', 'gone', 'b']);
  });

  testWidgets('hiding folds the stretch a clicked line is in', (tester) async {
    final (a, b) = longPackage();
    await open(tester, [a, b]);
    // Picking from the list leaves that unchanged line selected.
    await tester.tap(find.descendant(of: find.byType(OutlinePanel), matching: find.text('step_1')));
    await tester.pumpAndSettle();
    expect(find.textContaining('call_1_3', findRichText: true), findsWidgets);
    await press(tester, 'Hide unchanged lines');
    expect(find.textContaining('call_1_3', findRichText: true), findsNothing);
  });

  test('a lone class is listed only when it changed itself', () {
    List<String> listed(String old, String now) {
      List<Symbol> read(String text) => outline(TextFile.decode(utf8.encode(text))!.lines, 'a.dart');
      final a = TextFile.decode(utf8.encode(old))!.lines, b = TextFile.decode(utf8.encode(now))!.lines;
      return [for (final e in outlineEntries(read(old), read(now), diffHunks(a, b), {})) '${e.symbol.name} ${e.change}'];
    }

    const one = 'class A {\n  int x = 1;\n  void run() {\n    go(1);\n  }\n}\n';
    expect(listed(one, one.replaceFirst('go(1)', 'go(2)')), ['run changed']);
    expect(listed(one, one.replaceFirst('x = 1', 'x = 2')), ['A changed', 'run null']);
    expect(listed(one, one.replaceFirst('class A', 'class B')), ['A removed', 'B new', 'run null']);
    const two = '${one}class C {\n  void stop() {\n  }\n}\n';
    expect(listed(two, two), ['A null', 'run null', 'C null', 'stop null']);
    expect([for (final s in outline(TextFile.decode(utf8.encode(two))!.lines, 'a.dart')) s.nested], [false, true, false, true]);
  });

  testWidgets('a report is written', (tester) async {
    await open(tester, [file('a.sql', 'x := 1;\n'), file('b.sql', 'x := 2;\n')]);
    await press(tester, 'Export report');
    await press(tester, 'Cancel');
    final report = dir.listSync().whereType<File>().firstWhere((f) => f.path.endsWith('.html'));
    expect(report.path, contains('b.sql-diff-'));
    expect(report.readAsStringSync(), contains('x := <mark>2</mark>;'));
  });

  /// What the macOS window sends when files are dragged onto it.
  Future<void> drop(WidgetTester tester, List<String> paths, double x) async {
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(platformChannel.name,
        platformChannel.codec.encodeMethodCall(MethodCall('drop', {'paths': paths, 'x': x})), (_) {});
    await tester.pumpAndSettle();
  }

  testWidgets('dropped files are compared and remembered', (tester) async {
    final a = file('a', 'one\n'), b = file('b', 'two\n'), c = file('c', 'three\n');
    await open(tester, []);
    await drop(tester, [a], 0.2);
    expect(find.byType(TextField), findsOneWidget);
    await drop(tester, [b], 0.8);
    expect(find.textContaining('1 difference'), findsOneWidget);
    await drop(tester, [c], 0.8);
    expect(find.textContaining('three', findRichText: true), findsOneWidget);
    expect([for (final e in FileSettings(dir.path).recent()) (e.left, e.right)], [(a, c), (a, b)]);
    await press(tester, 'New tab');
    await tester.tap(find.text('a  ↔  b'));
    await tester.pumpAndSettle();
    expect(find.textContaining('two', findRichText: true), findsOneWidget);
  });

  testWidgets('a new tab grows in, and stays in view when there are many', (tester) async {
    await open(tester, []);
    final button = find.byType(NewTabButton);
    final before = tester.getTopLeft(button).dx;
    await tester.tap(button);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final during = tester.getTopLeft(button).dx;
    await tester.pumpAndSettle();
    final after = tester.getTopLeft(button).dx;
    expect(during, inExclusiveRange(before, after));
    // Choosing another tab does not move anything.
    await tester.tap(find.text('New').first);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(button).dx, after);
    for (var i = 0; i < 20; i++) {
      await tester.tap(button);
      await tester.pumpAndSettle();
    }
    expect(find.byTooltip('Close tab'), findsNWidgets(22));
    expect(tester.getTopRight(button).dx, lessThan(1300 - 60));
  });

  testWidgets('new and close tab work from the keyboard', (tester) async {
    await open(tester, []);
    final modifier = Platform.isMacOS ? LogicalKeyboardKey.metaLeft : LogicalKeyboardKey.controlLeft;
    Future<void> shortcut(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(modifier);
      await tester.pumpAndSettle();
    }

    await shortcut(LogicalKeyboardKey.keyT);
    expect(find.byTooltip('Close tab'), findsNWidgets(2));
    await shortcut(LogicalKeyboardKey.keyW);
    expect(find.byTooltip('Close tab'), findsOneWidget);
  });

  testWidgets('typed text is compared after a pause, with the cursor kept', (tester) async {
    await open(tester, []);
    expect(find.text('Compare'), findsNothing);
    await tester.enterText(find.byType(TextField).first, 'a');
    await tester.pump(const Duration(seconds: 2));
    expect(find.byType(TextField), findsNWidgets(2));
    await tester.enterText(find.byType(TextField).last, 'b');
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 difference'), findsOneWidget);
    final box = tester.widget<TextField>(find.byType(TextField)).controller!;
    expect(box.text, 'b');
    expect(box.selection.extentOffset, 1);
  });

  testWidgets('tabs keep their own work and closing asks about unsaved edits', (tester) async {
    final a = file('a', 'left\n'), b = file('b', 'right\n');
    await open(tester, [a, b]);
    await press(tester, 'Move Right');
    await press(tester, 'New tab');
    expect(find.byType(TextField), findsNWidgets(2));
    expect(find.text('New'), findsOneWidget);
    await tester.tap(find.text('b • Unsaved'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.byTooltip('Close tab').first);
    await tester.pumpAndSettle();
    await press(tester, 'Cancel');
    expect(find.text('b • Unsaved'), findsOneWidget);
    await tester.tap(find.byTooltip('Close tab').first);
    await tester.pumpAndSettle();
    await press(tester, "Don't Save");
    expect(find.text('b • Unsaved'), findsNothing);
    expect(find.byTooltip('Close tab'), findsOneWidget);
    expect(File(b).readAsStringSync(), 'right\n');
  });

  testWidgets('the built-in browser returns a file or a folder', (tester) async {
    file('a', 'x');
    Directory('${dir.path}/sub').createSync();
    String? chosen;
    await tester.pumpWidget(ProviderScope(
        overrides: realServices(const Launch(), home: dir.path, hasPicker: false),
        child: MaterialApp(
            home: Consumer(
                builder: (context, ref, _) => TextButton(
                    onPressed: () async => chosen = await pickPath(context, ref, '${dir.path}/a'),
                    child: const Text('go'))))));
    for (final (name, end) in [('a', '/a'), ('sub', '/sub')]) {
      await press(tester, 'go');
      await tester.tap(find.text(name));
      await tester.pump();
      await press(tester, 'Choose');
      expect(chosen, endsWith(end));
    }
    await press(tester, 'go');
    await press(tester, 'Choose This Folder');
    expect(chosen, dir.path);
  });
}
