import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:twinlens/main.dart';
import 'package:twinlens/presentation/shell/app.dart';

late Directory dir;
var _folders = 0;

/// Every file the app keeps goes to a folder of the test's own.
void useOwnFolder() {
  // Its path is on screen, so a random name could hold the very text a test looks for.
  setUp(() => dir = Directory('${Directory.systemTemp.path}/test_${pid}_${_folders++}')..createSync());
  tearDown(() => dir.deleteSync(recursive: true));
}

/// The app as it runs for real, but at home in the folder of the test.
Widget app(List<String> args) => ProviderScope(
    key: UniqueKey(),
    retry: (_, _) => null,
    overrides: realServices(readArguments(args)!,
        home: dir.path, reports: dir.path, backups: '${dir.path}/backup', hasPicker: true),
    child: const TwinlensApp());

/// What the screens on show are looking at.
ProviderContainer state(WidgetTester tester) => ProviderScope.containerOf(tester.element(find.byType(TwinlensApp)));

String file(String name, String text) => (File('${dir.path}/$name')
      ..createSync(recursive: true)
      ..writeAsStringSync(text))
    .path;

/// [scan] waits for work done outside the test's own clock, such as reading folders.
Future<void> open(WidgetTester tester, List<String> args, {bool scan = false}) async {
  tester.view.physicalSize = const Size(1300, 820);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(app(args));
  if (scan) await settle(tester);
  await tester.pumpAndSettle();
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 60)));
    await tester.pumpAndSettle();
  }
}

Future<void> press(WidgetTester tester, String button) async {
  final label = find.text(button);
  if (label.evaluate().isEmpty && find.byTooltip(button).evaluate().isEmpty) {
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
  }
  await tester.tap(label.evaluate().isEmpty ? find.byTooltip(button) : label);
  await tester.pumpAndSettle();
}

Finder code(String text) => find.textContaining(text, findRichText: true);

Future<void> shortcut(WidgetTester tester, LogicalKeyboardKey key) async {
  final modifier = Platform.isMacOS ? LogicalKeyboardKey.metaLeft : LogicalKeyboardKey.controlLeft;
  await tester.sendKeyDownEvent(modifier);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(modifier);
  await tester.pumpAndSettle();
}
