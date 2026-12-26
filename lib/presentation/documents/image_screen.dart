import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/documents.dart';
import '../../application/services.dart';
import '../../application/settings.dart';
import '../../domain/documents.dart';
import '../../domain/paths.dart';
import '../shared/dialogs.dart';
import '../shared/picker.dart';
import '../shared/scaffold.dart';
import '../shared/theme.dart';
import '../shared/toolbar.dart';
import '../shell/comparison_view.dart';

class _Picture {
  _Picture(this.image, this.bytes);
  final ui.Image? image;
  final int bytes;
  String get text => image == null ? 'No picture' : '${image!.width} × ${image!.height} · ${(bytes / 1024).toStringAsFixed(1)} KB';
}

/// Two pictures side by side, or laid over each other so that only what differs shows.
class ImageScreen extends ConsumerStatefulWidget {
  const ImageScreen(this.left, this.right, {super.key, this.embedded = false, this.sides});
  final String left, right;
  final bool embedded;
  final (String, String)? sides;
  @override
  ConsumerState<ImageScreen> createState() => _ImageState();
}

class _ImageState extends ConsumerState<ImageScreen> {
  late var paths = [widget.left, widget.right];
  late var sides = widget.sides;
  List<_Picture>? pictures;
  String status = 'Reading…';
  String? error;
  var overlaid = false;
  // One for both panes, so they zoom and move together.
  final place = TransformationController();

  @override
  void initState() {
    super.initState();
    read();
  }

  @override
  void dispose() {
    place.dispose();
    for (final p in pictures ?? <_Picture>[]) {
      p.image?.dispose();
    }
    super.dispose();
  }

  Future<void> read() async {
    try {
      final now = <_Picture>[];
      for (final path in paths) {
        final data = ref.read(fileRepositoryProvider).readBytes(path);
        if (data == null) {
          now.add(_Picture(null, 0));
          continue;
        }
        final codec = await ui.instantiateImageCodec(data);
        now.add(_Picture((await codec.getNextFrame()).image, data.length));
        codec.dispose();
      }
      final result = await compare(now[0].image, now[1].image);
      if (!mounted) return;
      setState(() {
        pictures = now;
        status = result;
        error = null;
      });
    } catch (e) {
      if (mounted) setState(() => error = 'This picture could not be read: $e');
    }
  }

  Future<String> compare(ui.Image? a, ui.Image? b) async {
    if (a == null || b == null) return a == null ? 'Added' : 'Deleted';
    if (a.width != b.width || a.height != b.height) return 'Different sizes';
    final x = (await a.toByteData())!.buffer.asUint32List(), y = (await b.toByteData())!.buffer.asUint32List();
    return pictureDifference(x, y);
  }

  Future<void> pick(int side) async {
    final path = await pickPath(context, ref, paths[side]);
    if (path == null || !mounted) return;
    final left = side == 0 ? path : paths[0], right = side == 1 ? path : paths[1];
    if (ref.read(viewKindProvider)(left, right) == ViewKind.mixed) return showMessage(context, notBoth);
    ref.read(recentProvider.notifier).add(left, right);
    await replaceScreen(context, ComparisonView(left, right));
  }

  void swap() => setState(() {
        paths = [paths[1], paths[0]];
        pictures = pictures == null ? null : [pictures![1], pictures![0]];
        sides = sides == null ? null : (sides!.$2, sides!.$1);
        status = switch (status) { 'Added' => 'Deleted', 'Deleted' => 'Added', _ => status };
      });

  Widget view(List<ui.Image> layers, String note) => Glass(
        solid: true,
        child: Column(children: [
          Expanded(
            child: InteractiveViewer(
              transformationController: place,
              maxScale: 20,
              child: Padding(
                  padding: const EdgeInsets.all(12), child: CustomPaint(size: Size.infinite, painter: _Layers(layers))),
            ),
          ),
          Padding(padding: const EdgeInsets.all(6), child: Text(note, style: const TextStyle(fontSize: 12))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final shown = pictures;
    final both = shown != null && shown.every((p) => p.image != null);
    final body = Column(children: [
      Toolbar(status: status, groups: [
        [iconTool(Icons.refresh, 'Refresh', read), iconTool(Icons.swap_horiz, 'Swap sides', swap)],
        if (both)
          [
            toggleTool('Show only what differs', Icons.layers_outlined, overlaid, () => setState(() => overlaid = !overlaid)),
          ],
        [iconTool(Icons.zoom_out_map, 'Fit to window', () => place.value = Matrix4.identity())],
      ]),
      PathBar([for (final p in paths) isNoFile(p) ? null : p],
          notes: sides == null ? null : [sides!.$1, sides!.$2], onPick: widget.embedded ? null : pick),
      Expanded(
        child: error != null || shown == null
            ? Center(child: Text(error ?? 'Reading…'))
            : overlaid && both
                ? view([for (final p in shown) p.image!], 'Black where the two are the same')
                : Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    for (final (i, p) in shown.indexed) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(child: view([?p.image], p.text)),
                    ]
                  ]),
      ),
    ]);
    return widget.embedded ? body : GlassScaffold(title: baseName(isNoFile(paths[1]) ? paths[0] : paths[1]), body: body);
  }
}

class _Layers extends CustomPainter {
  _Layers(this.images);
  final List<ui.Image> images;

  @override
  void paint(Canvas canvas, Size size) {
    if (images.isEmpty) return;
    // One scale for all layers, so equal parts of the pictures cover each other.
    final wide = images.map((i) => i.width).reduce((a, b) => a > b ? a : b);
    final high = images.map((i) => i.height).reduce((a, b) => a > b ? a : b);
    final fit = applyBoxFit(BoxFit.scaleDown, Size(wide.toDouble(), high.toDouble()), size).destination;
    final at = Alignment.center.inscribe(fit, Offset.zero & size);
    final scale = fit.width / wide;
    canvas.saveLayer(at, Paint());
    for (final (i, image) in images.indexed) {
      canvas.drawImageRect(
          image,
          Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
          at.topLeft & Size(image.width * scale, image.height * scale),
          Paint()
            ..filterQuality = FilterQuality.medium
            ..blendMode = i == 0 ? BlendMode.srcOver : BlendMode.difference);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Layers old) => old.images != images;
}
