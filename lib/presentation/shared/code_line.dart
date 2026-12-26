import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../domain/insight.dart';
import '../../domain/settings.dart';
import '../../domain/syntax.dart';
import 'platform.dart';

/// The sizes that follow from how the user wants to see code.
extension CodeMetrics on CodeView {
  double get rowHeight => (size * 1.5).roundToDouble();

  /// The line numbers of a file with [lines] lines, and the space around them.
  double numberWidth(int lines) => (size * (1.9 + 0.605 * max(2, '$lines'.length))).roundToDouble();

  TextStyle get style => TextStyle(fontFamily: codeFont, fontSize: size, height: 1.3, letterSpacing: 0);

  /// The width of one character; all are equal in the code font.
  double charWidth(BuildContext context) {
    final painter = TextPainter(
        text: TextSpan(style: DefaultTextStyle.of(context).style.merge(style), text: 'M' * 100),
        textScaler: MediaQuery.textScalerOf(context),
        textDirection: TextDirection.ltr)
      ..layout();
    final width = painter.width / 100;
    painter.dispose();
    return width;
  }
}

/// The text of a line, coloured by syntax, with the changed parts and search hits marked.
/// Tabs become four spaces, unless [expandTabs] is off; [marks] shows spaces and tabs.
List<TextSpan> codeSpans(BuildContext context, String raw, List<Token> tokens,
    {List<Range> changed = const [], List<Range> found = const [], bool expandTabs = true, bool marks = false}) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  Color color(Kind kind) => switch (kind) {
        Kind.keyword => dark ? const Color(0xFFD29BFF) : const Color(0xFF7D12CC),
        Kind.string => dark ? const Color(0xFF8FD68F) : const Color(0xFF006030),
        Kind.number => dark ? const Color(0xFF7DB8FF) : const Color(0xFF0A4CC8),
        Kind.comment => dark ? const Color(0xFF8E98A8) : const Color(0xFF55606C),
      };
  final cuts = {
    0,
    raw.length,
    for (final (a, b) in [...changed, ...found]) ...[a, b],
    for (final (a, b, _) in tokens) ...[a, b]
  }.where((i) => i <= raw.length).toList()
    ..sort();
  var token = 0;
  return [
    for (var i = 0; i + 1 < cuts.length; i++)
      ...() {
        final a = cuts[i], b = cuts[i + 1];
        while (token < tokens.length && tokens[token].$2 <= a) {
          token++;
        }
        final kind = token < tokens.length && tokens[token].$1 <= a ? tokens[token].$3 : null;
        bool within(List<(int, int)> ranges) => ranges.any((r) => a >= r.$1 && b <= r.$2);
        final style = TextStyle(
            color: kind == null ? null : color(kind),
            backgroundColor: within(found)
                ? Colors.yellow.withValues(alpha: 0.65)
                : within(changed) ? Colors.orange.withValues(alpha: 0.42) : null);
        final text = raw.substring(a, b);
        if (!expandTabs) return [TextSpan(text: text, style: style)];
        if (!marks) return [TextSpan(text: text.replaceAll('\t', '    '), style: style)];
        // Marks as wide as what they stand for, and fainter than the code.
        final faint = style.copyWith(color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.35));
        return [
          for (final m in RegExp(r'[ \t]+|[^ \t]+').allMatches(text))
            m[0]!.trim().isEmpty
                ? TextSpan(text: m[0]!.replaceAll(' ', '·').replaceAll('\t', '→   '), style: faint)
                : TextSpan(text: m[0], style: style)
        ];
      }()
  ];
}

/// Breaks coloured text after every [columns] characters.
List<TextSpan> wrapSpans(List<TextSpan> spans, int columns) {
  final out = <TextSpan>[];
  var column = 0;
  for (final span in spans) {
    final text = span.text!, broken = StringBuffer();
    for (var at = 0; at < text.length;) {
      if (column == columns) {
        broken.write('\n');
        column = 0;
      }
      final take = min(columns - column, text.length - at);
      broken.write(text.substring(at, at + take));
      at += take;
      column += take;
    }
    out.add(TextSpan(text: '$broken', style: span.style));
  }
  return out;
}

/// One numbered line of code. [shift] scrolls long lines sideways.
class CodeLine extends StatelessWidget {
  const CodeLine({super.key, required this.code, required this.number, required this.spans, required this.start, this.bold = false, this.color, this.shift, this.child, this.hatched = false, this.height, this.columns});

  final CodeView code;

  /// Where the text begins; see [CodeMetrics.numberWidth].
  final double start;
  final bool bold;

  /// Given together for long lines shown on several rows.
  final double? height;
  final int? columns;
  final int? number;
  final List<TextSpan> spans;
  final Color? color;
  final ScrollController? shift;
  final Widget? child;

  /// Stripes, for the empty space opposite lines only the other side has.
  final bool hatched;

  @override
  Widget build(BuildContext context) {
    final wrapped = columns != null;
    final usual = code.style, rowHeight = code.rowHeight;
    final codeStyle = bold ? usual.copyWith(fontWeight: FontWeight.w700) : usual;
    final text = wrapped
        ? Text.rich(
            TextSpan(style: codeStyle.copyWith(height: rowHeight / code.size), children: wrapSpans(spans, columns!)),
            softWrap: false)
        : Text.rich(TextSpan(style: codeStyle, children: spans), softWrap: false, maxLines: 1);
    final row = Container(
      height: height ?? rowHeight,
      color: color,
      child: Row(crossAxisAlignment: wrapped ? CrossAxisAlignment.start : CrossAxisAlignment.center, children: [
        SizedBox(
            width: start - 10,
            child: Text(number == null ? '' : '$number',
                textAlign: TextAlign.right, style: usual.copyWith(color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.55)))),
        const SizedBox(width: 10),
        Expanded(
            child: child ??
                ClipRect(
                    child: OverflowBox(
                        alignment: wrapped ? Alignment.topLeft : Alignment.centerLeft,
                        maxWidth: double.infinity,
                        maxHeight: wrapped ? double.infinity : null,
                        child: shift == null || wrapped
                            ? text
                            : AnimatedBuilder(
                                animation: shift!,
                                builder: (_, _) => Transform.translate(
                                    offset: Offset(shift!.hasClients ? -shift!.offset : 0, 0), child: text))))),
      ]),
    );
    if (!hatched) return row;
    return CustomPaint(
        foregroundPainter: _Hatch(Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.16)), child: row);
  }
}

class _Hatch extends CustomPainter {
  _Hatch(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = color
      ..strokeWidth = 1;
    canvas.clipRect(Offset.zero & size);
    // The slant repeats every row, so the stripes run on from one row to the next.
    for (var x = -size.height; x < size.width; x += size.height / 2) {
      canvas.drawLine(Offset(x, size.height), Offset(x + size.height, 0), pen);
    }
  }

  @override
  bool shouldRepaint(_Hatch old) => old.color != color;
}
