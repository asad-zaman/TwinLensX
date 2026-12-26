// Makes the start screen's logo and the app icons from tool/logo.webp and tool/name.webp.
// Run after changing either:
//   flutter test tool/make_icons_test.dart
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

// Where the tile and the letters sit in their pictures.
const tile = Rect.fromLTRB(57, 69, 1187, 1199);
const letters = Rect.fromLTRB(126, 187, 1871, 495);

Future<ui.Image> fromPixels(Uint8List pixels, int width, int height) {
  final descriptor = ui.ImmutableBuffer.fromUint8List(pixels).then((b) =>
      ui.ImageDescriptor.raw(b, width: width, height: height, pixelFormat: ui.PixelFormat.rgba8888));
  return descriptor.then((d) => d.instantiateCodec()).then((c) => c.getNextFrame()).then((f) => f.image);
}

Future<Uint8List> draw(int width, int height, void Function(Canvas canvas) paint) async {
  final recorder = ui.PictureRecorder();
  paint(Canvas(recorder));
  final image = await recorder.endRecording().toImage(width, height);
  return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}

final smooth = Paint()..filterQuality = FilterQuality.medium;

/// Reads a picture, passing every pixel (red, green, blue, alpha) through [change].
Future<ui.Image> load(String path, void Function(Uint8List pixels, int at) change) async {
  final codec = await ui.instantiateImageCodec(File(path).readAsBytesSync());
  final image = (await codec.getNextFrame()).image;
  final pixels = (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!.buffer.asUint8List();
  for (var i = 0; i < pixels.length; i += 4) {
    change(pixels, i);
    for (var k = 0; k < 3; k++) {
      pixels[i + k] = pixels[i + k] * pixels[i + 3] ~/ 255;
    }
  }
  return fromPixels(pixels, image.width, image.height);
}

Future<Uint8List> cut(ui.Image from, Rect part, int height) {
  final width = (height * part.width / part.height).round();
  return draw(width, height,
      (c) => c.drawImageRect(from, part, Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()), smooth));
}

void main() => testWidgets('make icons', (tester) => tester.runAsync(() async {
      // Specks too faint to see on white would show on other colours.
      final logo = await load('tool/logo.webp', (p, i) {
        if (p[i + 3] < 13) p[i + 3] = 0;
      });
      final name = await load('tool/name.webp', (_, _) {});
      // The dark letters turn light on a dark background; the X keeps its colours.
      final nameOnDark = await load('tool/name.webp', (p, i) {
        if ([p[i], p[i + 1], p[i + 2]].reduce(max) < 120) p.setAll(i, [240, 242, 255]);
      });
      File('assets/logo.png').writeAsBytesSync(await cut(logo, tile, 288));
      File('assets/name.png').writeAsBytesSync(await cut(name, letters, 120));
      File('assets/name_dark.png').writeAsBytesSync(await cut(nameOnDark, letters, 120));

      // The logo is open inside its frame. An icon is white there, so no wallpaper shows through.
      Future<Uint8List> icon(int size, {required double margin, required double radius, required double inset}) =>
          draw(size, size, (c) {
            final all = Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()).deflate(size * margin);
            // Without an inset the white still ends under the frame, not beside it.
            c.drawRRect(
                RRect.fromRectAndRadius(
                    inset > 0 ? all : all.deflate(all.width * 0.015), Radius.circular(all.width * radius)),
                Paint()..color = const Color(0xFFFFFFFF));
            c.drawImageRect(logo, tile, all.deflate(all.width * inset), smooth);
          });

      // The standard shape of a Mac icon. macOS shrinks any other onto a grey tile.
      for (final size in [16, 32, 64, 128, 256, 512, 1024]) {
        File('macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_$size.png')
            .writeAsBytesSync(await icon(size, margin: 100 / 1024, radius: 0.225, inset: 0.034));
      }
      for (final (density, size) in [('m', 48), ('h', 72), ('xh', 96), ('xxh', 144), ('xxxh', 192)]) {
        File('android/app/src/main/res/mipmap-${density}dpi/ic_launcher.png')
            .writeAsBytesSync(await icon(size, margin: 0.04, radius: 0.243, inset: 0));
      }
      // A Windows icon file is a list of pictures, which may be PNG.
      const sizes = [16, 32, 48, 256];
      final pictures = [for (final s in sizes) await icon(s, margin: 0.02, radius: 0.243, inset: 0)];
      final head = ByteData(6 + 16 * sizes.length)
        ..setUint16(2, 1, Endian.little)
        ..setUint16(4, sizes.length, Endian.little);
      var at = head.lengthInBytes;
      for (final (i, s) in sizes.indexed) {
        final entry = 6 + 16 * i;
        head
          ..setUint8(entry, s % 256)
          ..setUint8(entry + 1, s % 256)
          ..setUint16(entry + 4, 1, Endian.little)
          ..setUint16(entry + 6, 32, Endian.little)
          ..setUint32(entry + 8, pictures[i].length, Endian.little)
          ..setUint32(entry + 12, at, Endian.little);
        at += pictures[i].length;
      }
      File('windows/runner/resources/app_icon.ico')
          .writeAsBytesSync([...head.buffer.asUint8List(), for (final p in pictures) ...p]);
    }));
