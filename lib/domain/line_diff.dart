import 'dart:math';

import 'text_file.dart';

/// Lines [leftStart, leftEnd) of the old side became [rightStart, rightEnd) of the new side.
class Hunk {
  const Hunk(this.leftStart, this.leftEnd, this.rightStart, this.rightEnd);
  final int leftStart, leftEnd, rightStart, rightEnd;
  int get leftCount => leftEnd - leftStart;
  int get rightCount => rightEnd - rightStart;

  @override
  bool operator ==(Object other) =>
      other is Hunk &&
      other.leftStart == leftStart && other.leftEnd == leftEnd &&
      other.rightStart == rightStart && other.rightEnd == rightEnd;
  @override
  int get hashCode => Object.hash(leftStart, leftEnd, rightStart, rightEnd);
  @override
  String toString() => 'Hunk($leftStart, $leftEnd, $rightStart, $rightEnd)';
}

/// One aligned display row. A null index is a gap on that side.
class DiffRow {
  const DiffRow(this.left, this.right, this.hunk);
  final int? left, right, hunk;
}

/// Patience diff: lines that occur exactly once on each side are matched first, so
/// repeated lines (END IF, braces, blank lines) cannot tie two unrelated blocks together.
/// Stretches without such a line fall back to Myers' algorithm.
class _Differ {
  _Differ(this.a, this.b)
      : keptA = List.filled(a.length, false),
        keptB = List.filled(b.length, false);

  final List<int> a, b;
  final List<bool> keptA, keptB;

  void keep(int i, int j) {
    keptA[i] = true;
    keptB[j] = true;
  }

  void run() {
    final pending = [(0, a.length, 0, b.length)];
    while (pending.isNotEmpty) {
      var (al, ah, bl, bh) = pending.removeLast();
      while (al < ah && bl < bh && a[al] == b[bl]) {
        keep(al++, bl++);
      }
      while (al < ah && bl < bh && a[ah - 1] == b[bh - 1]) {
        keep(--ah, --bh);
      }
      if (al == ah || bl == bh) continue;

      final anchors = uniqueMatches(al, ah, bl, bh);
      if (anchors.isEmpty) {
        fallback(al, ah, bl, bh);
        continue;
      }
      var i = al, j = bl;
      for (final (ai, bj) in anchors) {
        keep(ai, bj);
        pending.add((i, ai, j, bj));
        i = ai + 1;
        j = bj + 1;
      }
      pending.add((i, ah, j, bh));
    }
  }

  /// Lines unique on both sides, reduced to the longest run that is in order on both.
  List<(int, int)> uniqueMatches(int al, int ah, int bl, int bh) {
    final inA = <int, int>{}, inB = <int, int>{}, at = <int, int>{};
    for (var i = al; i < ah; i++) {
      inA[a[i]] = (inA[a[i]] ?? 0) + 1;
    }
    for (var j = bl; j < bh; j++) {
      inB[b[j]] = (inB[b[j]] ?? 0) + 1;
      at[b[j]] = j;
    }
    final pairs = [
      for (var i = al; i < ah; i++)
        if (inA[a[i]] == 1 && inB[a[i]] == 1) (i, at[a[i]]!)
    ];
    // Longest increasing subsequence of the right-hand positions.
    final tails = <int>[];
    final previous = List.filled(pairs.length, -1);
    for (var n = 0; n < pairs.length; n++) {
      var low = 0, high = tails.length;
      while (low < high) {
        final mid = (low + high) >> 1;
        if (pairs[tails[mid]].$2 < pairs[n].$2) {
          low = mid + 1;
        } else {
          high = mid;
        }
      }
      if (low > 0) previous[n] = tails[low - 1];
      low == tails.length ? tails.add(n) : tails[low] = n;
    }
    final chain = <(int, int)>[];
    for (var n = tails.isEmpty ? -1 : tails.last; n >= 0; n = previous[n]) {
      chain.add(pairs[n]);
    }
    return chain.reversed.toList();
  }

  void fallback(int al, int ah, int bl, int bh) {
    // A line missing from the other side cannot match anything. Leaving those out
    // of the search gives the same result and is far faster on very different files.
    final setA = {for (var i = al; i < ah; i++) a[i]};
    final setB = {for (var j = bl; j < bh; j++) b[j]};
    final x = [for (var i = al; i < ah; i++) if (setB.contains(a[i])) i];
    final y = [for (var j = bl; j < bh; j++) if (setA.contains(b[j])) j];
    myers(x, y, 0, x.length, 0, y.length);
  }

  /// Linear-space Myers over the positions listed in [x] and [y].
  void myers(List<int> x, List<int> y, int al, int ah, int bl, int bh) {
    while (al < ah && bl < bh && a[x[al]] == b[y[bl]]) {
      keep(x[al++], y[bl++]);
    }
    while (al < ah && bl < bh && a[x[ah - 1]] == b[y[bh - 1]]) {
      keep(x[--ah], y[--bh]);
    }
    if (al == ah || bl == bh) return;
    final n = ah - al, m = bh - bl;
    final limit = (n + m + 1) >> 1;
    final delta = n - m;
    final odd = delta.isOdd;
    final offset = limit + 1;
    final forward = List.filled(2 * limit + 3, 0);
    final backward = List.filled(2 * limit + 3, 0);
    for (var d = 0; d <= limit; d++) {
      for (var k = -d; k <= d; k += 2) {
        var i = k == -d || (k != d && forward[offset + k - 1] < forward[offset + k + 1])
            ? forward[offset + k + 1]
            : forward[offset + k - 1] + 1;
        var j = i - k;
        while (i < n && j < m && a[x[al + i]] == b[y[bl + j]]) {
          i++;
          j++;
        }
        forward[offset + k] = i;
        final other = delta - k;
        if (odd && other >= -(d - 1) && other <= d - 1 && i + backward[offset + other] >= n) {
          myers(x, y, al, al + i, bl, bl + j);
          myers(x, y, al + i, ah, bl + j, bh);
          return;
        }
      }
      for (var k = -d; k <= d; k += 2) {
        var i = k == -d || (k != d && backward[offset + k - 1] < backward[offset + k + 1])
            ? backward[offset + k + 1]
            : backward[offset + k - 1] + 1;
        var j = i - k;
        while (i < n && j < m && a[x[ah - 1 - i]] == b[y[bh - 1 - j]]) {
          i++;
          j++;
        }
        backward[offset + k] = i;
        final other = delta - k;
        if (!odd && other >= -d && other <= d && i + forward[offset + other] >= n) {
          myers(x, y, al, ah - i, bl, bh - j);
          myers(x, y, ah - i, ah, bh - j, bh);
          return;
        }
      }
    }
  }
}

/// The Myers step on its own, for tests: returns how many lines of each side it matched.
int myersMatches(List<int> a, List<int> b) {
  final differ = _Differ(a, b)..fallback(0, a.length, 0, b.length);
  return differ.keptA.where((k) => k).length;
}

bool isBlank(String line) => line.trim().isEmpty;

/// [asA] and [asB] stand in for the lines when comparing, such as without their comments.
/// A line of which nothing is left there is passed over.
List<Hunk> diffHunks(List<String> a, List<String> b,
    {bool ignoreWhitespace = false, bool ignoreBlankLines = false, List<String>? asA, List<String>? asB}) {
  final x = asA ?? a, y = asB ?? b;
  if (!ignoreBlankLines && asA == null && asB == null) return _hunks(a, b, x, y, ignoreWhitespace);
  bool skip(String line, String as) => isBlank(as) && (ignoreBlankLines || !isBlank(line));
  final keptA = [for (var i = 0; i < a.length; i++) if (!skip(a[i], x[i])) i];
  final keptB = [for (var i = 0; i < b.length; i++) if (!skip(b[i], y[i])) i];
  return _between(keptA, keptB,
      _hunks([for (final i in keptA) a[i]], [for (final i in keptB) b[i]], [for (final i in keptA) x[i]], [for (final i in keptB) y[i]], ignoreWhitespace));
}

List<Hunk> _hunks(List<String> a, List<String> b, List<String> asA, List<String> asB, bool ignoreWhitespace) {
  final ids = <String, int>{};
  final spaces = RegExp(r'[ \t\r\n]');
  int id(String s) => ids.putIfAbsent(
      ignoreWhitespace ? s.replaceAll(spaces, '') : s, () => ids.length);
  final ka = [for (final s in asA) id(s)], kb = [for (final s in asB) id(s)];
  final differ = _Differ(ka, kb)..run();

  final result = <Hunk>[];
  var i = 0, j = 0;
  while (i < a.length || j < b.length) {
    if (i < a.length && j < b.length && differ.keptA[i] && differ.keptB[j]) {
      i++;
      j++;
      continue;
    }
    final si = i, sj = j;
    while (i < a.length && !differ.keptA[i]) {
      i++;
    }
    while (j < b.length && !differ.keptB[j]) {
      j++;
    }
    result.add(Hunk(si, i, sj, j));
  }
  return _slide(result, a, b, ka, kb);
}

/// Hunks found among the kept lines, in the files' own numbering.
List<Hunk> _between(List<int> keptA, List<int> keptB, List<Hunk> hunks) {
  (int, int) range(List<int> kept, int start, int end) {
    if (start < end) return (kept[start], kept[end - 1] + 1);
    final at = start == 0 ? 0 : kept[start - 1] + 1;
    return (at, at);
  }

  return [
    for (final h in hunks)
      () {
        final (ls, le) = range(keptA, h.leftStart, h.leftEnd);
        final (rs, re) = range(keptB, h.rightStart, h.rightEnd);
        return Hunk(ls, le, rs, re);
      }()
  ];
}

/// A block that was only added or only removed can often sit at several positions that
/// all describe the same change. Pick the one that starts after a blank line and at the
/// shallowest indent, which is where a whole procedure or function begins.
List<Hunk> _slide(List<Hunk> hunks, List<String> a, List<String> b, List<int> ka, List<int> kb) {
  for (var n = 0; n < hunks.length; n++) {
    final h = hunks[n];
    if ((h.leftCount == 0) == (h.rightCount == 0)) continue;
    final added = h.leftCount == 0;
    final lines = added ? b : a;
    final keys = added ? kb : ka;
    final start = added ? h.rightStart : h.leftStart;
    final end = added ? h.rightEnd : h.leftEnd;
    final floor = n == 0 ? 0 : (added ? hunks[n - 1].rightEnd : hunks[n - 1].leftEnd);
    final ceiling = n + 1 == hunks.length
        ? lines.length
        : (added ? hunks[n + 1].rightStart : hunks[n + 1].leftStart);
    var up = 0, down = 0;
    while (start - up - 1 >= floor && keys[start - up - 1] == keys[end - up - 1]) {
      up++;
    }
    while (end + down < ceiling && keys[start + down] == keys[end + down]) {
      down++;
    }
    if (up == 0 && down == 0) continue;

    bool blank(int i) => lines[i].trim().isEmpty;
    (int, int) score(int shift) {
      final s = start + shift;
      var first = s;
      while (first < s + end - start - 1 && blank(first)) {
        first++;
      }
      final line = lines[first];
      final indent = line.length - line.trimLeft().length;
      return (s == 0 || blank(s - 1) ? 0 : 1, indent);
    }

    // Searched from the lowest position upwards, so ties keep the block low.
    var best = down;
    var bestScore = score(down);
    for (var shift = down - 1; shift >= -up; shift--) {
      final s = score(shift);
      if (s.$1 < bestScore.$1 || (s.$1 == bestScore.$1 && s.$2 < bestScore.$2)) {
        best = shift;
        bestScore = s;
      }
    }
    hunks[n] = Hunk(h.leftStart + best, h.leftEnd + best, h.rightStart + best, h.rightEnd + best);
  }
  return hunks;
}

/// Splits hunks so that rows with the same key, such as the first cell of a table,
/// stand opposite each other instead of whichever rows happen to be level.
List<Hunk> pairByKey(List<Hunk> hunks, List<String> keysA, List<String> keysB) {
  final result = <Hunk>[];
  for (final h in hunks) {
    if (h.leftCount == 0 || h.rightCount == 0) {
      result.add(h);
      continue;
    }
    final a = keysA.sublist(h.leftStart, h.leftEnd), b = keysB.sublist(h.rightStart, h.rightEnd);
    var i = 0, j = 0;
    void upTo(int left, int right) {
      // Rows without a partner are removed or added, not changed into one another.
      if (left > i) result.add(Hunk(h.leftStart + i, h.leftStart + left, h.rightStart + j, h.rightStart + j));
      if (right > j) result.add(Hunk(h.leftStart + left, h.leftStart + left, h.rightStart + j, h.rightStart + right));
    }

    final others = _hunks(a, b, a, b, false);
    if (others.length == 1 && others.first.leftCount == a.length && others.first.rightCount == b.length) {
      result.add(h); // No key in common, so level rows are as good as any.
      continue;
    }
    for (final other in [...others, Hunk(a.length, a.length, b.length, b.length)]) {
      while (i < other.leftStart) {
        result.add(Hunk(h.leftStart + i, h.leftStart + i + 1, h.rightStart + j, h.rightStart + j + 1));
        i++;
        j++;
      }
      upTo(other.leftEnd, other.rightEnd);
      i = other.leftEnd;
      j = other.rightEnd;
    }
  }
  return result;
}

List<DiffRow> diffRows(int leftCount, int rightCount, List<Hunk> hunks,
    {bool Function(int side, int index)? blank}) {
  final rows = <DiffRow>[];
  var i = 0, j = 0;

  /// The unchanged lines up to a hunk. With blank lines ignored the two sides can
  /// hold different numbers of them, and the extra ones get a gap opposite.
  void same(int leftEnd, int rightEnd) {
    while (i < leftEnd || j < rightEnd) {
      final l = i < leftEnd, r = j < rightEnd;
      if (l && r && (blank == null || blank(0, i) == blank(1, j))) {
        rows.add(DiffRow(i++, j++, null));
      } else if (l && (!r || blank!(0, i))) {
        rows.add(DiffRow(i++, null, null));
      } else {
        rows.add(DiffRow(null, j++, null));
      }
    }
  }

  for (var n = 0; n < hunks.length; n++) {
    final h = hunks[n];
    same(h.leftStart, h.rightStart);
    for (var k = 0; k < max(h.leftCount, h.rightCount); k++) {
      rows.add(DiffRow(k < h.leftCount ? h.leftStart + k : null,
          k < h.rightCount ? h.rightStart + k : null, n));
    }
    i = h.leftEnd;
    j = h.rightEnd;
  }
  same(leftCount, rightCount);
  return rows;
}

/// Length of the common start and end of two lines; the middle is what changed.
(int, int) inlineDiff(String a, String b) {
  a = TextFile.content(a);
  b = TextFile.content(b);
  var p = 0;
  while (p < a.length && p < b.length && a[p] == b[p]) {
    p++;
  }
  var s = 0;
  while (s < a.length - p && s < b.length - p && a[a.length - 1 - s] == b[b.length - 1 - s]) {
    s++;
  }
  // Never cut a surrogate pair in half.
  bool high(int c) => c >= 0xD800 && c < 0xDC00;
  bool low(int c) => c >= 0xDC00 && c < 0xE000;
  if (p > 0 && high(a.codeUnitAt(p - 1))) p--;
  if (s > 0 && low(a.codeUnitAt(a.length - s))) s--;
  return (p, s);
}
