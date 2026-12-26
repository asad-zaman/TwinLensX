import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:twinlens/presentation/shared/scrollbars.dart';
import 'package:twinlens/presentation/shared/theme.dart';

import 'package:twinlens/presentation/compare/overview.dart';

import 'support.dart';

void main() {
  useOwnFolder();

  test('a track goes from edge to edge and stays inside the rounded corners', () {
    const pane = Rect.fromLTWH(10, 20, 300, 400), radius = 18.0, inset = 6.0;
    // Everything a bar 6 wide covers lies inside this.
    final room = RRect.fromRectAndRadius(pane.deflate(inset - 0.1), const Radius.circular(radius - inset + 0.1));
    for (final (track, start, end) in [
      (BentTrack.down(pane, radius, inset, top: pi / 2, bottom: pi / 2), Offset(292, 26), Offset(292, 414)),
      (BentTrack.along(pane, radius, inset, left: pi / 2, right: pi / 2), Offset(16, 402), Offset(304, 402)),
    ]) {
      expect((track.line.getTangentForOffset(0)!.position - start).distance, lessThan(0.5));
      expect((track.line.getTangentForOffset(track.length)!.position - end).distance, lessThan(0.5));
      for (var d = 0.0; d <= track.length; d++) {
        expect(room.contains(track.line.getTangentForOffset(d)!.position), isTrue, reason: 'at $d');
      }
    }
  });

  test('bars that share a corner each have all of it alone, and half of it together', () {
    double? right, bottom;
    final corner = SharedCorner()
      ..right = (() => right)
      ..bottom = (() => bottom);
    bottom = pi / 2;
    expect(corner.excess, 0);
    right = -5;
    expect(corner.excess, 0);
    right = pi / 2;
    expect(pi / 2 - corner.excess, inInclusiveRange(0.5, pi / 4));
  });

  testWidgets('a text box has one bar, not two', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    final scroll = ScrollController(), text = TextEditingController(text: 'line\n' * 200);
    addTearDown(scroll.dispose);
    addTearDown(text.dispose);
    await tester.pumpWidget(MaterialApp(
        scrollBehavior: const BentScrollBehavior(),
        home: Material(
            child: BentScrollbar(
                controller: scroll,
                child: TextField(controller: text, scrollController: scroll, expands: true, maxLines: null)))));
    expect(find.byType(BentScrollbar), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('the bar can be dragged from the very top to the very end', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(MaterialApp(
        scrollBehavior: const BentScrollBehavior(),
        home: Glass(solid: true, child: ListView.builder(controller: scroll, itemExtent: 20, itemCount: 200, itemBuilder: (_, i) => Text('$i')))));
    scroll.jumpTo(1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final mouse = await tester.startGesture(const Offset(795, 60), kind: PointerDeviceKind.mouse);
    await mouse.moveBy(const Offset(0, 300));
    await tester.pump();
    await mouse.moveBy(const Offset(0, 400));
    await tester.pump();
    expect(scroll.offset, scroll.position.maxScrollExtent);
    await mouse.up();
    await tester.pumpAndSettle(const Duration(seconds: 1));
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('the bottom right corner of a comparison scrolls and drags', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    String body(int k) => [for (var i = 0; i < 300; i++) 'line $i ${i % 50 == 0 ? k : 0} ${'long ' * 40}\n'].join();
    await open(tester, [file('a', body(1)), file('b', body(2))]);
    final strip = tester.getRect(find.byType(Overview)), corner = strip.bottomRight - const Offset(12, 8);
    final sideways = find.byWidgetPredicate((w) => w is BentScrollbar && w.thumbVisibility == true);
    final scroll = tester.widget<Overview>(find.byType(Overview)).scroll, end = scroll.position.maxScrollExtent;

    for (final place in [strip.center, corner, tester.getCenter(sideways)]) {
      scroll.jumpTo(0);
      await tester.pump();
      final wheel = TestPointer(9, PointerDeviceKind.mouse)..hover(place);
      await tester.sendEventToBinding(wheel.scroll(const Offset(0, 100)));
      await tester.pumpAndSettle();
      expect(scroll.offset, 100);
      final pad = await tester.createGesture(kind: PointerDeviceKind.trackpad);
      await pad.panZoomStart(place);
      for (var i = 1; i <= 5; i++) {
        await pad.panZoomUpdate(place, pan: Offset(0, -20.0 * i));
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(scroll.offset, inInclusiveRange(150, 201));
      await pad.panZoomEnd();
      await tester.pumpAndSettle();
    }

    // Taken by its bend, the bar moves as far as the mouse does, and no line is chosen.
    scroll.jumpTo(end);
    await tester.pump();
    final mouse = await tester.startGesture(corner, kind: PointerDeviceKind.mouse);
    await mouse.moveBy(const Offset(0, -5));
    await tester.pump();
    expect(end - scroll.offset, inInclusiveRange(1, 80));
    await mouse.moveBy(const Offset(0, -800));
    await tester.pump();
    expect(scroll.offset, 0);
    await mouse.moveBy(const Offset(0, 805));
    await tester.pump();
    expect(scroll.offset, closeTo(end, 1));
    await mouse.up();
    await tester.pumpAndSettle();

    scroll.jumpTo(0);
    await tester.pump();
    await tester.tapAt(corner, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(scroll.offset, end);

    final side = tester.widget<BentScrollbar>(sideways).controller!..jumpTo(0);
    await tester.pump();
    final hold = await tester.startGesture(tester.getRect(sideways).bottomLeft + const Offset(40, -6), kind: PointerDeviceKind.mouse);
    await hold.moveBy(const Offset(600, 0));
    await hold.moveBy(const Offset(600, 0));
    await tester.pump();
    expect(side.offset, side.position.maxScrollExtent);
    await hold.up();
    await tester.pumpAndSettle();
    // Its bend can be taken too, and leaves the other bar alone.
    final place = scroll.offset, tip = await tester.startGesture(corner, kind: PointerDeviceKind.mouse);
    await tip.moveBy(const Offset(-20, 0));
    await tip.moveBy(const Offset(-20, 0));
    await tester.pump();
    expect(side.offset, lessThan(side.position.maxScrollExtent));
    expect(scroll.offset, place);
    await tip.up();
    await tester.pumpAndSettle();
    debugDefaultTargetPlatformOverride = null;
  });
}
