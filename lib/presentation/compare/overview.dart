import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/line_diff.dart';
import '../shared/scrollbars.dart';
import '../shared/theme.dart';

/// The whole file squeezed into a narrow strip: one colored mark per changed line and a
/// frame around the part now on screen. Click or drag to jump there.
class Overview extends StatefulWidget {
  const Overview({super.key, required this.rows, required this.scroll, required this.onPick, required this.placeAt, required this.rowHeight, required this.corner, this.sideways, this.moved = const {}});
  final double Function(double) placeAt;

  /// No mark is higher than a row, so a short file does not fill the strip.
  final double rowHeight;
  final List<DiffRow> rows;
  final Set<DiffRow> moved;
  final ScrollController scroll;

  /// What the bar along the bottom scrolls, which bends into the strip's lower corner.
  final ScrollController? sideways;
  final SharedCorner corner;
  final ValueChanged<int> onPick;

  @override
  State<Overview> createState() => _OverviewState();
}

class _OverviewState extends State<Overview> {
  /// Where the last move of a drag left the pointer on the strip, and the file.
  var held = 0.0, offset = 0.0;
  var bent = false;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 18,
        child: LayoutBuilder(builder: (_, box) {
          final rows = widget.rows, scroll = widget.scroll;
          final track = BentTrack.down(Rect.fromLTWH(0, 0, 18, box.maxHeight), 18, 7, top: pi / 2, bottom: pi / 2);
          final each = min(widget.rowHeight, track.length / max(1, rows.length));
          // The line is almost exactly as long as the strip is high, bends included.
          double along(Offset at) => (at.dy / box.maxHeight).clamp(0.0, 1.0) * track.length;
          bool moves() => scroll.hasClients && scroll.position.maxScrollExtent > 0;
          void moveBy(double distance) {
            final (from, to) = shownPart(scroll, widget.placeAt, each, track.length);
            final room = track.length - (to - from), end = scroll.position.maxScrollExtent;
            if (room <= 0) return;
            offset += distance / room * end;
            scroll.jumpTo(offset.clamp(0.0, end));
          }

          widget.corner.right = () => moves()
              ? (shownPart(scroll, widget.placeAt, each, track.length).$2 - track.length) / _OverviewPainter.bend + pi / 2
              : null;
          final sideways = widget.sideways;
          return ScrollsAlong(
            scroll: scroll,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                // The trackpad scrolls instead; ScrollsAlong sees to that.
                supportedDevices: {...PointerDeviceKind.values}..remove(PointerDeviceKind.trackpad),
                dragStartBehavior: DragStartBehavior.down,
                onTapUp: (d) {
                  if (rows.isNotEmpty) widget.onPick((along(d.localPosition) / each).floor().clamp(0, rows.length - 1));
                },
                onVerticalDragStart: (d) {
                  if (!moves()) return;
                  held = along(d.localPosition);
                  offset = scroll.offset;
                  // Taken beside the part on screen, that part comes to the pointer first.
                  final (from, to) = shownPart(scroll, widget.placeAt, each, track.length);
                  if (held < from || held > to) moveBy(held - (from + to) / 2);
                },
                onVerticalDragUpdate: (d) {
                  if (!moves()) return;
                  final now = along(d.localPosition);
                  moveBy(now - held);
                  held = now;
                },
                // The bend of the bottom bar lies on the strip. There, up and down takes the
                // one bar, left and right the other.
                onHorizontalDragStart: sideways == null ? null : (d) => bent = d.localPosition.dy > box.maxHeight - 18,
                onHorizontalDragUpdate: sideways == null ? null : (d) {
                  if (!bent || !sideways.hasClients) return;
                  final position = sideways.position, wide = position.viewportDimension;
                  final whole = position.maxScrollExtent + wide;
                  sideways.jumpTo((sideways.offset + d.delta.dx * whole / wide).clamp(0.0, position.maxScrollExtent));
                },
                child: CustomPaint(
                    size: Size(18, box.maxHeight),
                    painter: _OverviewPainter(rows, widget.moved, scroll, sideways, widget.corner, widget.placeAt, each, track,
                        Theme.of(context).brightness == Brightness.dark)),
              ),
            ),
          );
        }),
      );
}

/// From where to where on a strip of this [length] the part on screen reaches.
(double, double) shownPart(ScrollController scroll, double Function(double) placeAt, double each, double length) {
  final top = placeAt(scroll.offset) * each, bottom = placeAt(scroll.offset + scroll.position.viewportDimension) * each;
  final long = min(length, max(28.0, bottom - top)), from = min(top, length - long);
  return (from, from + long);
}

class _OverviewPainter extends CustomPainter {
  _OverviewPainter(this.rows, this.moved, this.scroll, ScrollController? sideways, this.corner, this.placeAt, this.each, this.track, this.dark)
      : super(repaint: Listenable.merge([scroll, sideways]));

  /// The radius of the strip's bends.
  static const bend = 11.0;
  final SharedCorner corner;
  final double Function(double) placeAt;
  final List<DiffRow> rows;
  final ScrollController scroll;
  final double each;
  final BentTrack track;
  final bool dark;
  final Set<DiffRow> moved;

  Color? mark(DiffRow r) => moved.contains(r)
      ? (dark ? const Color(0xFFB56BFF) : brandViolet)
      : r.hunk == null
          ? null
          : r.left == null
              ? (dark ? const Color(0xFF4CC274) : const Color(0xFF2FA35A))
              : r.right == null
                  ? (dark ? const Color(0xFFFF6B63) : const Color(0xFFE5484D))
                  : (dark ? const Color(0xFFFFB04D) : const Color(0xFFF5970A));

  @override
  void paint(Canvas canvas, Size size) {
    // The part on screen lies behind the marks and leaves their colours clean.
    // With the whole file on screen there is no such part.
    if (scroll.hasClients && scroll.position.hasContentDimensions && scroll.position.maxScrollExtent > 0) {
      final (from, to) = shownPart(scroll, placeAt, each, track.length);
      track.draw(canvas, from, to, 8, (dark ? Colors.white : brandBlue).withValues(alpha: 0.24), cut: corner.excess * bend);
    }
    var row = 0;
    while (row < rows.length) {
      final color = mark(rows[row]);
      if (color == null) {
        row++;
        continue;
      }
      var end = row + 1;
      while (end < rows.length && mark(rows[end]) == color) {
        end++;
      }
      // At least 4 pixels high, so a single line in a long file stays visible.
      final long = max(4.0, (end - row) * each), from = min(row * each, track.length - long);
      track.draw(canvas, from, from + long, 8, color);
      row = end;
    }
  }

  @override
  bool shouldRepaint(_OverviewPainter old) => true;
}
