// Makes the pictures of the README in docs/images, from made-up code. Run on a Mac, for its fonts:
//   flutter test tool/make_screenshots_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test/support.dart';

Future<void> font(String name, String path) =>
    (FontLoader(name)..addFont(Future.value(ByteData.sublistView(File(path).readAsBytesSync())))).load();

String package({required bool released}) => '''
CREATE OR REPLACE PACKAGE BODY shop_orders IS

  c_free_shipping CONSTANT NUMBER := ${released ? 50 : 75};

  -- Adds one line to an open order
  PROCEDURE add_item (p_order IN NUMBER, p_product IN VARCHAR2, p_quantity IN NUMBER) IS
  BEGIN
${released ? '' : '''
    IF p_quantity <= 0 THEN
      raise_application_error(-20001, 'Quantity must be positive');
    END IF;
'''}    INSERT INTO order_items (order_id, product_code, quantity)
    VALUES (p_order, p_product, p_quantity);
  END add_item;

  FUNCTION order_total (p_order IN NUMBER) RETURN NUMBER IS
    v_total NUMBER := 0;
  BEGIN
    SELECT SUM(i.quantity * p.${released ? 'price' : 'sale_price'})
      INTO v_total
      FROM order_items i JOIN products p ON p.code = i.product_code
     WHERE i.order_id = p_order;
    RETURN ${released ? 'v_total' : 'NVL(v_total, 0)'};
  END order_total;

${released ? '''
  PROCEDURE print_receipt (p_order IN NUMBER) IS
  BEGIN
    dbms_output.put_line('Total: ' || order_total(p_order));
  END print_receipt;

''' : ''}  PROCEDURE close_order (p_order IN NUMBER) IS
  BEGIN
    UPDATE orders
       SET status = '${released ? 'DONE' : 'CLOSED'}', closed_on = SYSDATE
     WHERE id = p_order;
  END close_order;

${released ? '' : '''
  PROCEDURE cancel_order (p_order IN NUMBER) IS
  BEGIN
    UPDATE orders SET status = 'CANCELLED' WHERE id = p_order;
  END cancel_order;

'''}END shop_orders;
''';

void main() {
  // A short path, because the app shows it.
  setUp(() => dir = Directory('/tmp/twinlensx-shop')..createSync());
  tearDown(() => dir.deleteSync(recursive: true));

  Future<void> show(WidgetTester tester, List<String> args) async {
    tester.view.physicalSize = const Size(2560, 1520);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app(args));
    await settle(tester);
  }

  Future<void> save(WidgetTester tester, String name) => tester.runAsync(() async {
        final layer = RendererBinding.instance.renderViews.first.debugLayer! as OffsetLayer;
        final image = await layer.toImage(Offset.zero & tester.view.physicalSize);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        (File('docs/images/$name.png')..createSync(recursive: true)).writeAsBytesSync(png!.buffer.asUint8List());
      });

  testWidgets('make screenshots', (tester) async {
    debugDisableShadows = false;
    await tester.runAsync(() async {
      final dart = Platform.resolvedExecutable;
      final flutter = dart.substring(0, dart.indexOf('/bin/cache'));
      await font('MaterialIcons', '$flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
      for (final name in ['.AppleSystemUIFont', 'CupertinoSystemText', 'CupertinoSystemDisplay', 'Roboto']) {
        await font(name, '/System/Library/Fonts/SFNS.ttf');
      }
      await font('Menlo', '/System/Library/Fonts/Menlo.ttc');
    });
    final old = file('released/packages/shop_orders.pkb', package(released: true));
    final now = file('next/packages/shop_orders.pkb', package(released: false));
    for (final (name, inReleased, inNext) in [
      ('config.yaml', 'debug: true\n', 'debug: false\n'),
      ('README.md', 'Shop\n', 'Shop\n'),
      ('packages/shop_stock.pkb', 'END;\n', 'END;\n'),
      ('packages/shop_refunds.pkb', null, 'END;\n'),
      ('tables/orders.sql', 'id NUMBER\n', 'id NUMBER(12)\n'),
      ('tables/products.sql', 'code VARCHAR2(20)\n', 'code VARCHAR2(20)\n'),
      ('tables/old_prices.sql', 'price NUMBER\n', null),
    ]) {
      if (inReleased != null) file('released/$name', inReleased);
      if (inNext != null) file('next/$name', inNext);
    }

    for (final mode in ['light', 'dark']) {
      tester.platformDispatcher.platformBrightnessTestValue = mode == 'dark' ? Brightness.dark : Brightness.light;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await show(tester, [old, now]);
      await save(tester, 'compare_$mode');
    }
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;

    await show(tester, ['${dir.path}/released', '${dir.path}/next']);
    for (final folder in ['packages', 'tables']) {
      await tester.tap(find.text(folder).first);
      await tester.pumpAndSettle();
    }
    await save(tester, 'folders');

    String version(String limit, String status) => 'Order rules\n\nfree_shipping = $limit\n'
        'currency = EUR\nmax_items = 100\n\nclosed_status = $status\nkeep_days = 365\n';
    await show(tester, [
      '--merge',
      file('mine/rules.properties', version('75', 'CLOSED')),
      file('theirs/rules.properties', version('60', 'DONE')),
      file('base/rules.properties', version('50', 'DONE')),
      file('rules.properties', ''),
    ]);
    await save(tester, 'merge');
    debugDisableShadows = true;
  });
}
