import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:twinlens/presentation/compare/compare_screen.dart';

import 'support.dart';

void main() {
  useOwnFolder();

  testWidgets('folders are compared and a missing file is copied across', (tester) async {
    for (final d in ['l', 'r']) {
      Directory('${dir.path}/$d').createSync();
    }
    file('l/only', '1');
    await tester.runAsync(() async {
      await tester.pumpWidget(app(['${dir.path}/l', '${dir.path}/r']));
      await Future.delayed(const Duration(seconds: 1));
    });
    await tester.pump();
    expect(find.byTooltip('Left only'), findsOneWidget);
    await tester.tap(find.text('only'));
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(find.text('Copy Right'));
      await Future.delayed(const Duration(seconds: 1));
    });
    await tester.pump();
    expect(File('${dir.path}/r/only').readAsStringSync(), '1');
    expect(find.byTooltip('Same'), findsOneWidget);
  });

  testWidgets("git's folder diff lists the changed files with one diff beside them", (tester) async {
    String put(String path, String text) {
      final f = File('${dir.path}/git-difftool.x/$path')
        ..createSync(recursive: true)
        ..writeAsStringSync(text);
      return f.path;
    }

    put('left/app/src/pay.sql', 'x := 1;\n');
    put('right/app/src/pay.sql', 'x := 2;\n');
    put('left/app/gone.sql', 'old_line;\n');
    put('right/web/deep/added.sql', 'new_line;\n');
    await tester.runAsync(() async {
      await open(tester, ['${dir.path}/git-difftool.x/left', '${dir.path}/git-difftool.x/right']);
      await Future.delayed(const Duration(milliseconds: 600));
    });
    await tester.pumpAndSettle();
    expect(find.text('3 changed files'), findsOneWidget);
    expect(find.text('app/src'), findsOneWidget);
    expect(find.textContaining('old_line', findRichText: true), findsOneWidget);
    await tester.tap(find.text('added.sql'));
    await tester.pumpAndSettle();
    expect(find.textContaining('new_line', findRichText: true), findsOneWidget);
    await tester.tap(find.text('pay.sql'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 difference'), findsOneWidget);
    expect(find.descendant(of: find.byType(FileDiffScreen), matching: find.byType(TextField)), findsNothing);
    await press(tester, 'Changed files');
    expect(find.text('3 changed files'), findsNothing);
    expect(find.text('app'), findsNWidgets(2));
  });

  testWidgets('of two versions the newer date stands out', (tester) async {
    File(file('l/a', 'old')).setLastModifiedSync(DateTime(2024, 1, 2, 3, 4));
    File(file('r/a', 'new')).setLastModifiedSync(DateTime(2025, 1, 2, 3, 4));
    await open(tester, ['${dir.path}/l', '${dir.path}/r'], scan: true);
    expect(find.text('Modified'), findsNWidgets(2));
    FontWeight? weight(String date) => tester.widget<Text>(find.text(date)).style?.fontWeight;
    expect(weight('2025-01-02 03:04'), FontWeight.w700);
    expect(weight('2024-01-02 03:04'), isNot(FontWeight.w700));
  });

  testWidgets('each pane shows its own tree', (tester) async {
    for (final d in ['l', 'r']) {
      Directory('${dir.path}/$d/sub').createSync(recursive: true);
    }
    file('l/sub/both', '1');
    file('r/sub/both', '1');
    file('l/sub/mine', '1');
    file('r/theirs', '1');
    await tester.runAsync(() async {
      await tester.pumpWidget(app(['${dir.path}/l', '${dir.path}/r']));
      await Future.delayed(const Duration(seconds: 1));
    });
    await tester.pumpAndSettle();
    await tester.tap(find.text('sub').first);
    await tester.pumpAndSettle();
    double middle = tester.view.physicalSize.width / tester.view.devicePixelRatio / 2;
    List<bool> sides(String name) => [for (final e in find.text(name).evaluate()) tester.getCenter(find.byWidget(e.widget)).dx < middle];
    expect(sides('sub'), [true, false]);
    expect(sides('both'), [true, false]);
    expect(sides('mine'), [true]);
    expect(sides('theirs'), [false]);
  });

  testWidgets('right-click on a folder row copies away from that side', (tester) async {
    for (final d in ['l', 'r']) {
      Directory('${dir.path}/$d').createSync();
    }
    file('l/mine', '1');
    await tester.runAsync(() async {
      await tester.pumpWidget(app(['${dir.path}/l', '${dir.path}/r']));
      await Future.delayed(const Duration(seconds: 1));
    });
    await tester.pumpAndSettle();
    await tester.tap(find.text('mine'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(find.text('Open in New Tab'), findsOneWidget);
    expect(find.widgetWithText(PopupMenuItem<VoidCallback>, 'Copy Left'), findsNothing);
    await tester.runAsync(() async {
      await tester.tap(find.widgetWithText(PopupMenuItem<VoidCallback>, 'Copy Right'));
      await Future.delayed(const Duration(seconds: 1));
    });
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future.delayed(const Duration(seconds: 1)));
    await tester.pumpAndSettle();
    expect(File('${dir.path}/r/mine').readAsStringSync(), '1');
    expect(find.byTooltip('Same'), findsOneWidget);
  });
}
