import 'dart:math';

import 'insight.dart';
import 'line_diff.dart';
import 'paths.dart';
import 'syntax.dart';
import 'text_file.dart';

/// What does not count as a difference.
class IgnoreOptions {
  const IgnoreOptions({this.whitespace = false, this.blankLines = false, this.letterCase = false, this.comments = false});
  final bool whitespace, blankLines, letterCase, comments;

  int get active => [whitespace, blankLines, letterCase, comments].where((on) => on).length;

  IgnoreOptions change({bool? whitespace, bool? blankLines, bool? letterCase, bool? comments}) => IgnoreOptions(
      whitespace: whitespace ?? this.whitespace,
      blankLines: blankLines ?? this.blankLines,
      letterCase: letterCase ?? this.letterCase,
      comments: comments ?? this.comments);
}

/// A row and a side of it: 0 is left, 1 is right.
typedef Place = (int row, int side);

/// Two texts laid opposite each other. Made anew whenever either one changes.
class Comparison {
  /// [keys] tell which rows of two tables belong together.
  factory Comparison(List<List<String>> lines, {IgnoreOptions ignore = const IgnoreOptions(), Language? language, List<List<String>>? keys}) {
    final colors = [for (final side in lines) highlight([for (final l in side) TextFile.content(l)], language)];
    final plain = !ignore.letterCase && !ignore.comments
        ? null
        : [
            for (final i in [0, 1])
              plainLines(lines[i], colors[i], ignoreCase: ignore.letterCase, ignoreComments: ignore.comments)
          ];
    var hunks = diffHunks(lines[0], lines[1],
        ignoreWhitespace: ignore.whitespace, ignoreBlankLines: ignore.blankLines, asA: plain?[0], asB: plain?[1]);
    if (keys != null) hunks = pairByKey(hunks, keys[0], keys[1]);
    // Lines passed over by the comparison pair up only with each other.
    bool passed(int side, int i) =>
        isBlank(plain?[side][i] ?? lines[side][i]) && (ignore.blankLines || !isBlank(lines[side][i]));
    final rows = diffRows(lines[0].length, lines[1].length, hunks,
        blank: ignore.blankLines || ignore.comments ? passed : null);
    final (from, to) = movedLines(lines[0], lines[1], hunks);
    return Comparison._(lines, ignore, language, colors, hunks, rows, from, to);
  }

  Comparison._(this.lines, this.ignore, this.language, this.colors, this.hunks, this.rows, this.movedFrom, this.movedTo);

  final List<List<String>> lines;
  final IgnoreOptions ignore;
  final Language? language;
  final List<List<List<Token>>> colors;
  final List<Hunk> hunks;
  final List<DiffRow> rows;

  /// From a line on the left to where it went on the right, and back.
  final Map<int, int> movedFrom, movedTo;

  /// The length of the longest line.
  late final int longest = lines.expand((l) => l).fold(0, (n, l) => max(n, l.length));

  static int? _of(DiffRow row, int side) => side == 0 ? row.left : row.right;

  /// The number, from 0, of the line a row shows on one side.
  int? lineAt(int row, int side) => _of(rows[row], side);

  String textAt(int row, int side) {
    final index = lineAt(row, side);
    return index == null ? '' : TextFile.content(lines[side][index]);
  }

  /// Where a row's line is, or would be inserted, in its file.
  int position(int row, int side) => rows.take(row).where((r) => _of(r, side) != null).length;

  /// The row showing a line of one file.
  int rowOf(int side, int line) => rows.indexWhere((r) => _of(r, side) == line);

  /// Line numbers, in one file, of the rows [first] to [last].
  List<int> linesIn(int first, int last, int side) => [for (final r in rows.sublist(first, last + 1)) ?_of(r, side)];

  bool differsIn(int first, int last) => rows.sublist(first, last + 1).any((r) => r.hunk != null);

  bool startsHunk(int row) => rows[row].hunk != null && (row == 0 || rows[row - 1].hunk != rows[row].hunk);

  bool isMoved(int row, int side) {
    final index = lineAt(row, side);
    return index != null && (side == 0 ? movedFrom : movedTo).containsKey(index);
  }

  /// What differs inside two lines that stand opposite each other.
  (List<Range>, List<Range>) changedParts(int row) {
    // Differences in case are not marked while they do not count.
    String cased(String s) => ignore.letterCase && s.toLowerCase().length == s.length ? s.toLowerCase() : s;
    return wordDiff(cased(textAt(row, 0)), cased(textAt(row, 1)));
  }

  /// The first row of the difference after, or before, a row; past the end it starts over.
  int? nextDifference(int from, int direction) {
    final starts = [for (var i = 0; i < rows.length; i++) if (startsHunk(i)) i];
    if (starts.isEmpty) return null;
    return direction > 0
        ? starts.firstWhere((i) => i > from, orElse: () => starts.first)
        : starts.lastWhere((i) => i < from, orElse: () => starts.last);
  }

  List<Place> find(String text) {
    final wanted = text.toLowerCase();
    return [
      if (wanted.isNotEmpty)
        for (var i = 0; i < rows.length; i++)
          for (final side in [0, 1])
            if (textAt(i, side).toLowerCase().contains(wanted)) (i, side)
    ];
  }

  /// How many differences change, add and remove lines.
  ({int changed, int added, int removed}) get tally {
    final added = hunks.where((h) => h.leftStart == h.leftEnd).length;
    final removed = hunks.where((h) => h.rightStart == h.rightEnd).length;
    return (changed: hunks.length - added - removed, added: added, removed: removed);
  }

  /// The rows from [first] to [last] of side [from] put in place of those opposite:
  /// which lines of the other file go, and what comes there.
  ({int start, int end, List<String> added}) transfer(int first, int last, int from) {
    final start = position(first, 1 - from);
    return (
      start: start,
      end: start + linesIn(first, last, 1 - from).length,
      added: [for (final i in linesIn(first, last, from)) lines[from][i]]
    );
  }
}

/// Every place of [wanted] in a line, whatever the case.
List<Range> placesOf(String wanted, String line) {
  if (wanted.isEmpty) return const [];
  final low = wanted.toLowerCase(), text = line.toLowerCase();
  return [for (var at = text.indexOf(low); at >= 0; at = text.indexOf(low, at + low.length)) (at, at + low.length)];
}

/// Chosen by file name, the right one first; pasted text that looks like SQL counts as SQL.
Language? languageOf(List<String?> paths, List<TextFile> files) {
  for (final path in [paths[1], paths[0]]) {
    if (path != null && !isNoFile(path)) return languageFor(path);
  }
  final sql = RegExp(r'\b(BEGIN|SELECT|PROCEDURE|FUNCTION|DECLARE|CREATE OR REPLACE)\b', caseSensitive: false);
  return files.any((f) => f.lines.any(sql.hasMatch)) ? languageFor('pasted.sql') : null;
}
