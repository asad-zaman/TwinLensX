import 'insight.dart';
import 'line_diff.dart';

/// One entry of the procedure list.
class OutlineEntry {
  const OutlineEntry(this.symbol, this.side, this.change);
  final Symbol symbol;
  final int side;

  /// Null when nothing inside differs.
  final String? change;
}

/// Procedures of the right file, plus those only the left one has, with what happened to each.
List<OutlineEntry> outlineEntries(List<Symbol> left, List<Symbol> right, List<Hunk> hunks, Set<int> moved) {
  // One procedure is the whole file, so there is nowhere to jump to. Counted per side:
  // the same procedure under another schema has another name.
  if (left.length < 2 && right.length < 2) return const [];
  String key(Symbol s) => '${s.kind} ${s.name.toLowerCase()}';
  final inRight = {for (final s in right) key(s)};
  final inLeft = {for (final s in left) key(s)};
  bool touched(Symbol s, int side) => hunks.any((h) {
        final (from, to) = side == 0 ? (h.leftStart, h.leftEnd) : (h.rightStart, h.rightEnd);
        // Lines taken out leave an empty range at the place they were.
        return from == to ? from > s.line && from < s.end : from < s.end && to > s.line;
      });
  // Those only the left file has go after what they followed there.
  final after = <String?, List<OutlineEntry>>{};
  String? last;
  for (final s in left) {
    if (inRight.contains(key(s))) {
      last = key(s);
    } else {
      after.putIfAbsent(last, () => []).add(OutlineEntry(s, 0, 'removed'));
    }
  }
  final entries = [
    ...?after.remove(null),
    for (final s in right) ...[
      // Moved means its first line came from elsewhere.
      OutlineEntry(s, 1,
          !inLeft.contains(key(s)) ? 'new' : moved.contains(s.line) ? 'moved' : touched(s, 1) ? 'changed' : null),
      // Taken out, so that a name used twice does not list them twice.
      ...?after.remove(key(s)),
    ],
  ];
  // A file's only class or package says nothing, unless something happened to it.
  if (right.where((s) => s.container).length == 1) {
    entries.removeWhere((e) => e.symbol.container && (e.change == null || e.change == 'moved'));
  }
  return entries;
}
