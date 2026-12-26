import 'dart:math';
import 'dart:ui';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// The line a scrollbar runs along: beside one edge of a pane, from end to end, and
/// round the pane's corners where it meets them.
class BentTrack {
  BentTrack._(Path path) : line = path.computeMetrics().first;
  final PathMetric line;

  /// Down the right edge of [pane], [inset] away from it. [top] and [bottom] say how far
  /// to turn into each corner, up to a quarter turn; with 0 the line just ends there.
  factory BentTrack.down(Rect pane, double radius, double inset, {double top = 0, double bottom = 0}) {
    final x = pane.right - inset, r = radius - inset;
    final path = Path();
    if (top > 0) {
      path.addArc(Rect.fromCircle(center: Offset(pane.right - radius, pane.top + radius), radius: r), -top, top);
    } else {
      path.moveTo(x, pane.top + 3);
    }
    path.lineTo(x, max(pane.top + 4, pane.bottom - (bottom > 0 ? radius : 3)));
    if (bottom > 0) {
      path.arcTo(Rect.fromCircle(center: Offset(pane.right - radius, pane.bottom - radius), radius: r), 0, bottom, false);
    }
    return BentTrack._(path);
  }

  /// Along the bottom edge, from left to right.
  factory BentTrack.along(Rect pane, double radius, double inset, {double left = 0, double right = 0}) {
    final y = pane.bottom - inset, r = radius - inset;
    final path = Path();
    if (left > 0) {
      path.addArc(Rect.fromCircle(center: Offset(pane.left + radius, pane.bottom - radius), radius: r), pi / 2 + left, -left);
    } else {
      path.moveTo(pane.left + 3, y);
    }
    path.lineTo(max(pane.left + 4, pane.right - (right > 0 ? radius : 3)), y);
    if (right > 0) {
      path.arcTo(Rect.fromCircle(center: Offset(pane.right - radius, pane.bottom - radius), radius: r), pi / 2, -right, false);
    }
    return BentTrack._(path);
  }

  double get length => line.length;

  /// Draws the part from [from] to [to] with round ends that stay within it. A part [cut]
  /// short before its end stops flat, so that all of the bend it has left can be seen.
  void draw(Canvas canvas, double from, double to, double width, Color color, {double cut = 0}) {
    if (cut > 0) {
      final at = line.getTangentForOffset((to - cut).clamp(0, length))!;
      canvas.save();
      final side = Offset(-at.vector.dy, at.vector.dx) * 9999;
      final back = at.vector * -9999;
      canvas.clipPath(Path()
        ..addPolygon([at.position + side, at.position - side, at.position - side + back, at.position + side + back], true));
      draw(canvas, from, to, width, color);
      canvas.restore();
      return;
    }
    if (to - from <= width) {
      // Too short for round ends: a small block, turned the way the line runs.
      final at = line.getTangentForOffset(((from + to) / 2).clamp(0, length))!;
      canvas.save();
      canvas.translate(at.position.dx, at.position.dy);
      canvas.rotate(atan2(at.vector.dy, at.vector.dx));
      canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: to - from, height: width), Radius.circular((to - from) / 2)),
          Paint()..color = color);
      canvas.restore();
      return;
    }
    canvas.drawPath(
        line.extractPath(from + width / 2, to - width / 2),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round
          ..color = color);
  }
}

/// A corner that two bars bend into, one from the right edge and one from the bottom. Each
/// has all of it while the other is elsewhere; when both come, they meet halfway.
class SharedCorner {
  /// How far each bar would turn into the corner, or less than 0 while it is short of it.
  double? Function()? right, bottom;

  /// How much both must hold back to leave a gap between them.
  double get excess {
    final a = right?.call(), b = bottom?.call();
    return a == null || b == null ? 0 : max(0, (a + b + 0.2 - pi / 2) / 2);
  }
}

/// Gives every list the bent scrollbar.
class BentScrollBehavior extends MaterialScrollBehavior {
  const BentScrollBehavior();

  @override
  Widget buildScrollbar(BuildContext context, Widget child, ScrollableDetails details) =>
      axisDirectionToAxis(details.direction) == Axis.vertical &&
              const {TargetPlatform.macOS, TargetPlatform.windows, TargetPlatform.linux}.contains(getPlatform(context)) &&
              // A text box always asks for a bar of its own, even with one around it.
              (details.controller == null ||
                  context.findAncestorWidgetOfExactType<BentScrollbar>()?.controller != details.controller)
          ? BentScrollbar(controller: details.controller, child: child)
          : child;
}

/// A scrollbar that goes from edge to edge of its pane and bends with the rounded corners.
/// Flutter's own does the scrolling and dragging, unseen; only the drawing is done here.
class BentScrollbar extends RawScrollbar {
  const BentScrollbar({super.key, required super.child, super.controller, super.thumbVisibility, this.corner, this.beyond = 0, this.other})
      : super(
            thickness: 10,
            minThumbLength: 36,
            thumbColor: Colors.transparent,
            fadeDuration: const Duration(milliseconds: 300),
            timeToFade: const Duration(milliseconds: 600),
            pressDuration: Duration.zero);

  /// The corner at the end of a bar along the bottom, if [other] scrolls a bar that shares it.
  final SharedCorner? corner;
  final Listenable? other;

  /// How far the bar goes on to the right of what it scrolls.
  final double beyond;

  @override
  RawScrollbarState<BentScrollbar> createState() => _BentScrollbarState();
}

class _BentScrollbarState extends RawScrollbarState<BentScrollbar> {
  final held = ValueNotifier(false);
  var over = false, dragged = false;

  Listenable get changes => Listenable.merge([scrollbarPainter, held, widget.other]);
  double get shown => scrollbarPainter.fadeoutOpacityAnimation.value;

  void hold() => held.value = over || dragged;

  @override
  void handleHover(PointerHoverEvent event) {
    super.handleHover(event);
    over = isPointerOverScrollbar(event.position, event.kind, forHover: true);
    hold();
  }

  @override
  void handleHoverExit(PointerExitEvent event) {
    super.handleHoverExit(event);
    over = false;
    hold();
  }

  @override
  void handleThumbPressStart(Offset localPosition) {
    super.handleThumbPressStart(localPosition);
    dragged = true;
    hold();
  }

  @override
  void handleThumbPressEnd(Offset localPosition, Velocity velocity) {
    super.handleThumbPressEnd(localPosition, velocity);
    dragged = false;
    hold();
  }

  @override
  void dispose() {
    held.dispose();
    super.dispose();
  }

  /// The pane this is in, seen from here, and how round its corners are.
  (Rect, double)? pane() {
    (Rect, double)? found;
    context.visitAncestorElements((e) {
      final widget = e.widget;
      if (widget is! Glass) return true;
      final outer = e.findRenderObject() as RenderBox, own = context.findRenderObject() as RenderBox;
      found = (-own.localToGlobal(Offset.zero, ancestor: outer) & outer.size, widget.radius);
      return false;
    });
    return found;
  }

  /// The line the bar runs along and the part of it that the bar takes up now.
  (BentTrack, double, double)? bar(Size size) {
    final controller = widget.controller ?? PrimaryScrollController.maybeOf(context);
    if (controller == null || controller.positions.length != 1) return null;
    final position = controller.position;
    if (!position.hasContentDimensions || position.maxScrollExtent <= 0) return null;

    const inset = 6.0, near = 8.0, turn = pi / 2;
    final own = Offset.zero & Size(size.width + widget.beyond, size.height);
    final (pane, radius) = this.pane() ?? (own, 0.0);
    final BentTrack track;
    if (position.axis == Axis.vertical) {
      final beside = radius > 0 && pane.right - own.right < near;
      final top = beside && own.top - pane.top < near, bottom = beside && pane.bottom - own.bottom < near;
      track = BentTrack.down(
          Rect.fromLTRB(own.left, top ? pane.top : own.top, beside ? pane.right : own.right, bottom ? pane.bottom : own.bottom),
          radius, inset, top: top ? turn : 0, bottom: bottom ? turn : 0);
    } else {
      final below = radius > 0 && pane.bottom - own.bottom < near;
      final left = below && own.left - pane.left < near, right = below && pane.right - own.right < near;
      track = BentTrack.along(
          Rect.fromLTRB(left ? pane.left : own.left, own.top, right ? pane.right : own.right, below ? pane.bottom : own.bottom),
          radius, inset, left: left ? turn : 0, right: right ? turn : 0);
    }
    final whole = position.maxScrollExtent + position.viewportDimension;
    final long = min(track.length, max(36.0, track.length * position.viewportDimension / whole));
    final from = (position.pixels / position.maxScrollExtent).clamp(0.0, 1.0) * (track.length - long);
    return (track, from, from + long);
  }

  /// The radius of the bend at the end of a bar along the bottom of a pane.
  static const bend = 12.0;

  @override
  Widget build(BuildContext context) {
    widget.corner?.bottom = () {
      final now = mounted ? bar((this.context.findRenderObject() as RenderBox).size) : null;
      return now == null ? null : (now.$3 - now.$1.length) / bend + pi / 2;
    };
    return CustomPaint(
        foregroundPainter: _BentPainter(this, Theme.of(context).colorScheme.onSurface), child: super.build(context));
  }
}

class _BentPainter extends CustomPainter {
  _BentPainter(this.state, this.ink) : super(repaint: state.changes);
  final _BentScrollbarState state;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final bar = state.shown == 0 ? null : state.bar(size);
    if (bar == null) return;
    final (track, from, to) = bar;
    final back = (state.widget.corner?.excess ?? 0) * _BentScrollbarState.bend;
    track.draw(canvas, from, to, 6, ink.withValues(alpha: (state.held.value ? 0.5 : 0.28) * state.shown), cut: back);
  }

  @override
  bool shouldRepaint(_BentPainter old) => true;
}

/// Lets the wheel and the trackpad move [scroll] over something beside the list it belongs to.
class ScrollsAlong extends StatefulWidget {
  const ScrollsAlong({super.key, required this.scroll, required this.child});
  final ScrollController scroll;
  final Widget child;

  @override
  State<ScrollsAlong> createState() => _ScrollsAlongState();
}

class _ScrollsAlongState extends State<ScrollsAlong> {
  Drag? drag;

  @override
  Widget build(BuildContext context) => Listener(
        onPointerSignal: (e) {
          if (e is PointerScrollEvent && e.scrollDelta.dy != 0 && widget.scroll.hasClients) {
            widget.scroll.position.pointerScroll(e.scrollDelta.dy);
          }
        },
        child: GestureDetector(
          supportedDevices: const {PointerDeviceKind.trackpad},
          onVerticalDragStart: (d) {
            if (widget.scroll.hasClients) drag = widget.scroll.position.drag(d, () => drag = null);
          },
          onVerticalDragUpdate: (d) => drag?.update(d),
          onVerticalDragEnd: (d) => drag?.end(d),
          onVerticalDragCancel: () => drag?.cancel(),
          child: widget.child,
        ),
      );
}
