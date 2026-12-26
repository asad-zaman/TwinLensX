import 'insight.dart';
import 'line_diff.dart';
import 'text_file.dart';

String _escape(String text) => text.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');

String _marked(String text, List<Range> ranges) {
  final out = StringBuffer();
  var at = 0;
  for (final (start, end) in ranges) {
    out.write('${_escape(text.substring(at, start))}<mark>${_escape(text.substring(start, end))}</mark>');
    at = end;
  }
  out.write(_escape(text.substring(at)));
  return out.toString();
}

/// The differences of two files as one web page, with a few lines around each.
String htmlReport(String leftName, String rightName, List<String> a, List<String> b, List<DiffRow> rows,
    DateTime when) {
  final changes = {for (final r in rows) if (r.hunk != null) r.hunk}.length;
  String date(DateTime d) => d.toString().substring(0, 16);
  final out = StringBuffer('''<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>${_escape(rightName)} - differences</title><style>
body{font:14px -apple-system,Segoe UI,sans-serif;margin:24px;color:#1c1c1e}
table{border-collapse:collapse;width:100%;table-layout:fixed;font:12px Menlo,Consolas,monospace}
td,th{padding:1px 6px;vertical-align:top;white-space:pre-wrap;word-break:break-all}
th{text-align:left;border-bottom:1px solid #ccc;font-family:-apple-system,Segoe UI,sans-serif}
td.n{width:48px;text-align:right;color:#999}
.del{background:#fdecec}.add{background:#e9f7ea}.chg{background:#fff3df}.gap{background:#f2f2f2}
mark{background:#ffd27a}tr.skip td{text-align:center;color:#888;background:#f7f7fa;padding:4px}
</style></head><body>
<h2>${_escape(rightName)}</h2>
<p>$changes difference${changes == 1 ? '' : 's'} &middot; ${date(when)}</p>
<table><colgroup><col style="width:48px"><col><col style="width:48px"><col></colgroup>
<tr><th></th><th>${_escape(leftName)}</th><th></th><th>${_escape(rightName)}</th></tr>
''');
  for (final item in fold(rows.length, (i) => rows[i].hunk != null)) {
    if (item.folded) {
      out.writeln('<tr class="skip"><td colspan="4">${item.end - item.start} unchanged lines</td></tr>');
      continue;
    }
    final r = rows[item.start];
    final left = r.left == null ? '' : TextFile.content(a[r.left!]);
    final right = r.right == null ? '' : TextFile.content(b[r.right!]);
    var (x, y) = (const <Range>[], const <Range>[]);
    if (r.hunk != null && r.left != null && r.right != null) (x, y) = wordDiff(left, right);
    String style(int? index, String one) => r.hunk == null
        ? ''
        : index == null ? ' class="gap"' : r.left != null && r.right != null ? ' class="chg"' : ' class="$one"';
    out.writeln('<tr><td class="n">${r.left == null ? '' : r.left! + 1}</td><td${style(r.left, 'del')}>${_marked(left, x)}</td>'
        '<td class="n">${r.right == null ? '' : r.right! + 1}</td><td${style(r.right, 'add')}>${_marked(right, y)}</td></tr>');
  }
  out.writeln('</table></body></html>');
  return out.toString();
}
