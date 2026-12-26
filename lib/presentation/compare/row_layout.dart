import 'dart:math';

import '../../domain/comparison.dart';
import '../../domain/insight.dart';
import '../../domain/text_file.dart';

/// Where each row of a comparison lies on screen. Rows are equally high until long
/// lines are wrapped.
class RowLayout {
  /// [wrapAt] is how many characters fit across a pane, or null for lines that run on.
  RowLayout(this.view, Comparison comparison, {required this.rowHeight, this.wrapAt})
      : _tops = wrapAt == null ? null : _measure(view, comparison, rowHeight, wrapAt);

  final List<Shown> view;
  final double rowHeight;
  final int? wrapAt;
  final List<double>? _tops;

  static List<double> _measure(List<Shown> view, Comparison comparison, double rowHeight, int columns) {
    int rowsFor(int row, int side) {
      final index = comparison.lineAt(row, side);
      if (index == null) return 1;
      final line = comparison.lines[side][index];
      // Most lines are short; only long ones need their tabs counted.
      if (line.length * 4 <= columns) return 1;
      return max(1, (TextFile.content(line).replaceAll('\t', '    ').length / columns).ceil());
    }

    final tops = <double>[0];
    for (final item in view) {
      final high = item.folded ? 1 : max(rowsFor(item.start, 0), rowsFor(item.start, 1));
      tops.add(tops.last + high * rowHeight);
    }
    return tops;
  }

  bool get even => _tops == null;

  bool sameHeights(RowLayout other) => rowHeight == other.rowHeight && wrapAt == other.wrapAt;

  /// Where a place in [view] starts, in pixels from the top.
  double topOf(int v) => _tops?[v] ?? v * rowHeight;
  double heightOf(int v) => topOf(v + 1) - topOf(v);
  double get height => topOf(view.length);

  /// The place in [view] at a height, with the part of it already passed.
  double placeAt(double y) {
    final tops = _tops;
    if (tops == null) return y / rowHeight;
    var low = 0, high = tops.length - 1;
    while (low + 1 < high) {
      final mid = (low + high) ~/ 2;
      tops[mid] <= y ? low = mid : high = mid;
    }
    return high == 0 ? 0 : low + (y - tops[low]) / (tops[high] - tops[low]);
  }

  int viewAt(double y) => placeAt(y).floor().clamp(0, max(0, view.length - 1));
}
