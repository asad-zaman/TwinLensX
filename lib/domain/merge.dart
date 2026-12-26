import 'dart:math';

import 'line_diff.dart';
import 'text_file.dart';

const openMark = '<<<<<<< LOCAL', midMark = '=======', closeMark = '>>>>>>> REMOTE';

enum Choice { local, remote, both }

class Conflict {
  const Conflict(this.start, this.mid, this.end);
  final int start, mid, end;
}

/// Where a conflict came from: its lines, as (start, end), in each of the three files.
typedef Origin = ({(int, int) local, (int, int) base, (int, int) remote});

/// Standard three-way merge. Changes that touch or overlap and differ become conflicts,
/// whose places are added to [origins].
(List<String>, int) merge3(List<String> base, List<String> local, List<String> remote, [List<Origin>? origins]) {
  final l = diffHunks(base, local), r = diffHunks(base, remote);
  final out = <String>[];
  var conflicts = 0, pos = 0, li = 0, ri = 0, lShift = 0, rShift = 0;
  final nl = TextFile((local.isNotEmpty ? local : remote).take(1).join()).newline;

  while (li < l.length || ri < r.length) {
    final start = min(li < l.length ? l[li].leftStart : base.length + 1,
        ri < r.length ? r[ri].leftStart : base.length + 1);
    var end = start, lDelta = 0, rDelta = 0;
    var usedL = false, usedR = false, grew = true;
    while (grew) {
      grew = false;
      while (li < l.length && l[li].leftStart <= end) {
        end = max(end, l[li].leftEnd);
        lDelta += l[li].rightCount - l[li].leftCount;
        li++;
        usedL = grew = true;
      }
      while (ri < r.length && r[ri].leftStart <= end) {
        end = max(end, r[ri].leftEnd);
        rDelta += r[ri].rightCount - r[ri].leftCount;
        ri++;
        usedR = grew = true;
      }
    }
    out.addAll(base.getRange(pos, start));
    final mine = local.sublist(start + lShift, end + lShift + lDelta);
    final theirs = remote.sublist(start + rShift, end + rShift + rDelta);
    if (!usedR) {
      out.addAll(mine);
    } else if (!usedL || mine.join('\u0000') == theirs.join('\u0000')) {
      out.addAll(usedL ? mine : theirs);
    } else {
      conflicts++;
      origins?.add((
        local: (start + lShift, end + lShift + lDelta),
        base: (start, end),
        remote: (start + rShift, end + rShift + rDelta)
      ));
      Iterable<String> closed(List<String> lines) =>
          lines.map((s) => TextFile.terminator(s).isEmpty ? s + nl : s);
      out
        ..add(openMark + nl)
        ..addAll(closed(mine))
        ..add(midMark + nl)
        ..addAll(closed(theirs))
        ..add(closeMark + nl);
    }
    lShift += lDelta;
    rShift += rDelta;
    pos = end;
  }
  out.addAll(base.skip(pos));
  return (out, conflicts);
}

/// Unresolved conflict blocks in merged lines.
List<Conflict> findConflicts(List<String> lines) {
  final found = <Conflict>[];
  int? start, mid;
  for (var i = 0; i < lines.length; i++) {
    final c = TextFile.content(lines[i]);
    if (c == openMark) {
      start = i;
      mid = null;
    } else if (c == midMark && start != null && mid == null) {
      mid = i;
    } else if (c == closeMark && start != null && mid != null) {
      found.add(Conflict(start, mid, i));
      start = mid = null;
    }
  }
  return found;
}

List<String> resolveConflict(List<String> lines, int index, Choice choice) {
  final all = findConflicts(lines);
  if (index < 0 || index >= all.length) return lines;
  final c = all[index];
  final mine = lines.sublist(c.start + 1, c.mid);
  final theirs = lines.sublist(c.mid + 1, c.end);
  return [
    ...lines.take(c.start),
    if (choice != Choice.remote) ...mine,
    if (choice != Choice.local) ...theirs,
    ...lines.skip(c.end + 1),
  ];
}
