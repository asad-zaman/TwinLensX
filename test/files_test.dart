import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:twinlens/presentation/compare/compare_screen.dart';
import 'package:twinlens/data/platform_services.dart';

import 'support.dart';

void main() {
  useOwnFolder();

  testWidgets('names are hidden, and a folder is synced with a backup', (tester) async {
    file('l/new/a.sql', 'a');
    file('l/both.sql', 'new');
    file('r/both.sql', 'old');
    file('r/extra.sql', 'x');
    file('r/keep.log', 'log');
    await open(tester, ['${dir.path}/l', '${dir.path}/r'], scan: true);
    expect(find.text('keep.log'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '*.log');
    await tester.pumpAndSettle();
    expect(find.text('keep.log'), findsNothing);
    await press(tester, 'Sync');
    await press(tester, 'Make right like left…');
    expect(find.textContaining('1 files exist only on the right'), findsOneWidget);
    await press(tester, 'Copy and Remove Extra');
    await settle(tester);
    expect(File('${dir.path}/r/new/a.sql').readAsStringSync(), 'a');
    expect(File('${dir.path}/r/both.sql').readAsStringSync(), 'new');
    expect(File('${dir.path}/r/extra.sql').existsSync(), isFalse);
    expect(File('${dir.path}/r/keep.log').existsSync(), isTrue);
    final kept = Directory('${dir.path}/backup').listSync().single.path;
    expect(File('$kept/both.sql').readAsStringSync(), 'old');
    expect(File('$kept/extra.sql').readAsStringSync(), 'x');
  });

  testWidgets('copying only leaves extra files, and removing asks and keeps a copy', (tester) async {
    file('l/a.sql', 'a');
    file('r/extra.sql', 'x');
    await open(tester, ['${dir.path}/l', '${dir.path}/r'], scan: true);
    await press(tester, 'Sync');
    await press(tester, 'Make right like left…');
    await press(tester, 'Copy Only');
    await settle(tester);
    expect(File('${dir.path}/r/a.sql').existsSync(), isTrue);
    expect(File('${dir.path}/r/extra.sql').existsSync(), isTrue);
    Future<void> remove(String answer) async {
      await tester.tap(find.text('extra.sql'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      await press(tester, 'Remove…');
      await press(tester, answer);
      await settle(tester);
    }

    await remove('Cancel');
    expect(File('${dir.path}/r/extra.sql').existsSync(), isTrue);
    await remove('Remove');
    expect(File('${dir.path}/r/extra.sql').existsSync(), isFalse);
    expect(Directory('${dir.path}/backup').listSync(recursive: true).whereType<File>().single.readAsStringSync(), 'x');
  });

  testWidgets('CSV opens as a table paired by the first column, or as text', (tester) async {
    await open(tester, [file('a.csv', 'id,name\n1,Ann\n2,Bob\n'), file('b.csv', 'id,name\n0,New\n1,Anna\n2,Bob\n')], scan: true);
    expect(code('1  │ Anna'), findsOneWidget);
    expect(tester.getCenter(code('1  │ Anna')).dy, tester.getCenter(code('1  │ Ann').first).dy);
    expect(find.textContaining('read-only'), findsOneWidget);
    expect(find.text('Move Right'), findsNothing);
    await press(tester, 'As text');
    expect(code('1,Anna'), findsOneWidget);
    expect(find.text('Move Right'), findsOneWidget);
    await press(tester, 'As table');
    await settle(tester);
    expect(code('1  │ Anna'), findsOneWidget);
  });

  testWidgets('binary files are compared as bytes', (tester) async {
    String bytes(String name, List<int> data) => (File('${dir.path}/$name')..writeAsBytesSync(data)).path;
    await open(tester, [bytes('a.bin', [0, 65]), bytes('b.bin', [0, 66])], scan: true);
    expect(code('00 41'), findsOneWidget);
    expect(code('00 42'), findsOneWidget);
    // Clicking does not start editing.
    await tester.tap(code('00 41'));
    await tester.pumpAndSettle();
    expect(find.byType(EditableText), findsNothing);
  });

  testWidgets('PDF text comes from the system; a scan is explained', (tester) async {
    final a = file('a.pdf', '%PDF'), b = file('b.pdf', '%PDF');
    var texts = {a: 'Total 10', b: 'Total 20'};
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(platformChannel, (call) async => texts[call.arguments]);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(platformChannel, null));
    await open(tester, [a, b], scan: true);
    expect(code('Total 20'), findsOneWidget);
    expect(find.text('1 of 1 difference  ·  Text only, read-only'), findsOneWidget);
    texts = {a: '', b: ''};
    await press(tester, 'Refresh');
    await settle(tester);
    expect(find.textContaining('probably a scan'), findsOneWidget);
  });

  testWidgets('pictures are compared by pixel', (tester) async {
    Future<String> picture(String name, Color dot) async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder)
        ..drawColor(Colors.white, BlendMode.src)
        ..drawRect(const Rect.fromLTWH(0, 0, 2, 1), Paint()..color = dot);
      final image = await recorder.endRecording().toImage(10, 10);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return (File('${dir.path}/$name')..writeAsBytesSync(data!.buffer.asUint8List())).path;
    }

    final paths = await tester.runAsync(() async => [await picture('a.png', Colors.red), await picture('b.png', Colors.blue)]);
    await open(tester, paths!, scan: true);
    expect(find.text('2 pixels differ (2.00%)'), findsOneWidget);
    expect(find.textContaining('10 × 10'), findsNWidgets(2));
    await press(tester, 'Show only what differs');
    expect(find.text('Black where the two are the same'), findsOneWidget);
  });

  testWidgets('a document waits for the other one in a new tab', (tester) async {
    final a = (File('${dir.path}/a.bin')..writeAsBytesSync(Uint8List.fromList([0, 1]))).path;
    final b = (File('${dir.path}/b.bin')..writeAsBytesSync(Uint8List.fromList([0, 2]))).path;
    await open(tester, []);
    Future<void> drop(String path, double x) async {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(platformChannel.name,
          platformChannel.codec.encodeMethodCall(MethodCall('drop', {'paths': [path], 'x': x})), (_) {});
      await settle(tester);
    }

    await drop(a, 0.2);
    expect(find.text('Now choose the other file to compare.'), findsOneWidget);
    await drop(b, 0.8);
    expect(code('00 02'), findsOneWidget);
    expect(find.byType(FileDiffScreen), findsOneWidget);
    expect(utf8.decode(File(a).readAsBytesSync()), '\u0000\u0001');
  });
}
