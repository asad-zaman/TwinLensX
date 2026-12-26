import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:twinlens/presentation/folder/folder_screen.dart';
import 'package:twinlens/data/platform_services.dart';

import 'support.dart';

void main() {
  useOwnFolder();

  void picks(WidgetTester tester, List<String> answers) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(platformChannel, (_) async => answers.removeAt(0));
  }

  testWidgets('double-clicking a file opens it in one new tab, and saving updates the folders', (tester) async {
    for (final d in ['l', 'r']) {
      Directory('${dir.path}/$d').createSync();
    }
    file('l/note', 'left\n');
    file('r/note', 'right\n');
    Directory('${dir.path}/l/only').createSync();
    file('l/only/inside', '1');
    tester.view.physicalSize = const Size(1300, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<void> scanned(Future<void> Function() action) async {
      await tester.runAsync(() async {
        await action();
        await Future.delayed(const Duration(seconds: 1));
      });
      await tester.pumpAndSettle();
    }

    await scanned(() => tester.pumpWidget(app(['${dir.path}/l', '${dir.path}/r'])));
    // A folder on the left only does not open from the blank right half.
    final only = tester.getCenter(find.text('only'));
    await tester.tapAt(Offset(1300 - only.dx, only.dy));
    await tester.pumpAndSettle();
    expect(find.text('inside'), findsNothing);
    await tester.tap(find.text('only'));
    await tester.pumpAndSettle();
    expect(find.text('inside'), findsOneWidget);

    Future<void> openNote() async {
      await tester.tap(find.text('note').first);
      await tester.tap(find.text('note').first);
      await tester.pumpAndSettle();
    }

    await openNote();
    expect(find.byTooltip('Close tab'), findsNWidgets(2));
    await tester.tap(find.text('l ↔ r'));
    await tester.pumpAndSettle();
    await openNote();
    expect(find.byTooltip('Close tab'), findsNWidgets(2));
    await press(tester, 'Move Right');
    await scanned(() => tester.tap(find.byTooltip('Save')));
    await tester.tap(find.text('l ↔ r'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Same'), findsOneWidget);
  });

  testWidgets('a folder side can be refreshed and replaced', (tester) async {
    for (final d in ['l', 'r', 'other']) {
      Directory('${dir.path}/$d').createSync();
    }
    file('l/one', '1');
    file('r/one', '1');
    file('other/two', '2');
    picks(tester, ['${dir.path}/other']);
    Future<void> scanned(Future<void> Function() action) async {
      await tester.runAsync(() async {
        await action();
        await Future.delayed(const Duration(seconds: 1));
      });
      await tester.pumpAndSettle();
    }

    await scanned(() => tester.pumpWidget(app(['${dir.path}/l', '${dir.path}/r'])));
    expect(find.text('Folders match'), findsOneWidget);
    file('r/new', 'x');
    await scanned(() => tester.tap(find.byTooltip('Refresh right folder')));
    expect(find.byTooltip('Right only'), findsOneWidget);
    await scanned(() => tester.tap(find.byTooltip('Choose right file or folder')));
    expect(find.text('two'), findsOneWidget);
    expect(find.text('l ↔ other'), findsOneWidget);
  });

  testWidgets('two picked folders open a folder comparison in the tab', (tester) async {
    for (final d in ['l', 'r']) {
      Directory('${dir.path}/$d').createSync();
    }
    file('l/shown', '1');
    picks(tester, ['${dir.path}/l', '${dir.path}/r']);
    await open(tester, []);
    await tester.runAsync(() async {
      await tester.tap(find.byTooltip('Choose left file or folder'));
      await Future.delayed(const Duration(seconds: 1));
    });
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future.delayed(const Duration(seconds: 1)));
    await tester.pumpAndSettle();
    // One folder is listed straight away, with nothing marked as different yet.
    expect(find.text('shown'), findsOneWidget);
    expect(find.byTooltip('Left only'), findsNothing);
    await tester.runAsync(() async {
      await tester.tap(find.byTooltip('Choose right file or folder'));
      await Future.delayed(const Duration(seconds: 1));
    });
    await tester.pumpAndSettle();
    expect(find.byType(FolderScreen), findsOneWidget);
    expect(find.text('l ↔ r'), findsOneWidget);
  });
}
