import 'dart:math';

import 'line_diff.dart';
import 'syntax.dart';
import 'text_file.dart';

typedef Range = (int start, int end);

final _token = RegExp(r'[A-Za-z0-9_$#]+|\s+|.');

/// The parts of two lines that differ, compared word by word.
(List<Range>, List<Range>) wordDiff(String a, String b) {
  final x = _token.allMatches(a).map((m) => m[0]!).toList();
  final y = _token.allMatches(b).map((m) => m[0]!).toList();
  if (x.length * y.length > 250000) {
    // Too long to compare word by word: mark everything between the common ends.
    final (p, s) = inlineDiff(a, b);
    return ([(p, a.length - s)], [(p, b.length - s)]);
  }
  // Longest common subsequence, filled from the end so it can be read from the start.
  final table = [for (var i = 0; i <= x.length; i++) List.filled(y.length + 1, 0)];
  for (var i = x.length - 1; i >= 0; i--) {
    for (var j = y.length - 1; j >= 0; j--) {
      table[i][j] = x[i] == y[j] ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1]);
    }
  }
  final left = <Range>[], right = <Range>[];
  var i = 0, j = 0, atA = 0, atB = 0;
  void mark(List<Range> ranges, int start, int end) {
    if (ranges.isNotEmpty && ranges.last.$2 == start) {
      ranges.last = (ranges.last.$1, end);
    } else {
      ranges.add((start, end));
    }
  }

  while (i < x.length || j < y.length) {
    if (i < x.length && j < y.length && x[i] == y[j]) {
      atA += x[i++].length;
      atB += y[j++].length;
    } else if (j == y.length || (i < x.length && table[i + 1][j] >= table[i][j + 1])) {
      mark(left, atA, atA += x[i++].length);
    } else {
      mark(right, atB, atB += y[j++].length);
    }
  }
  return (left, right);
}

/// The lines as they are compared when case or comments do not count.
/// Text inside quotes keeps its case: 'ACTIVE' and 'active' are different values.
List<String> plainLines(List<String> lines, List<List<Token>> tokens, {required bool ignoreCase, required bool ignoreComments}) => [
      for (final (i, line) in lines.indexed)
        () {
          final text = TextFile.content(line);
          final out = StringBuffer();
          String cased(String s) => ignoreCase ? s.toLowerCase() : s;
          var at = 0, cut = false;
          for (final (start, end, kind) in tokens[i]) {
            if (kind != Kind.comment && kind != Kind.string) continue;
            out.write(cased(text.substring(at, start)));
            if (kind == Kind.string) {
              out.write(text.substring(start, end));
            } else if (ignoreComments) {
              cut = true;
            } else {
              out.write(cased(text.substring(start, end)));
            }
            at = end;
          }
          out.write(cased(text.substring(at)));
          // The space before a removed comment goes with it.
          return (cut ? out.toString().trimRight() : out.toString()) + TextFile.terminator(line);
        }()
    ];

/// Blocks that were taken out in one place and put in, unchanged, at another.
/// Gives, for each side, the moved lines and where each went or came from.
(Map<int, int>, Map<int, int>) movedLines(List<String> a, List<String> b, List<Hunk> hunks) {
  final removed = <int>{for (final h in hunks) for (var i = h.leftStart; i < h.leftEnd; i++) i};
  final added = <int>{for (final h in hunks) for (var i = h.rightStart; i < h.rightEnd; i++) i};
  final where = <String, List<int>>{};
  for (final j in added) {
    final text = b[j].trim();
    if (text.isNotEmpty) (where[text] ??= []).add(j);
  }
  final from = <int, int>{}, to = <int, int>{};
  for (final i in removed) {
    if (from.containsKey(i) || a[i].trim().isEmpty) continue;
    var best = 0, bestAt = -1;
    // A line such as "END IF;" occurs everywhere, so only a few places are tried.
    for (final j in (where[a[i].trim()] ?? const <int>[]).take(40)) {
      var n = 0;
      while (removed.contains(i + n) && added.contains(j + n) && !to.containsKey(j + n) && a[i + n].trim() == b[j + n].trim()) {
        n++;
      }
      if (n > best) (best, bestAt) = (n, j);
    }
    var solid = 0;
    for (var n = 0; n < best; n++) {
      if (a[i + n].trim().length > 1) solid++;
    }
    if (solid < 3) continue;
    for (var n = 0; n < best; n++) {
      from[i + n] = bestAt + n;
      to[bestAt + n] = i + n;
    }
  }
  return (from, to);
}

/// A procedure, function or similar, from its first line up to [end].
class Symbol {
  const Symbol(this.kind, this.name, this.line, this.end, {this.container = false, this.nested = false});
  final String kind, name;
  final int line, end;

  /// A class, package or the like, which holds other entries.
  final bool container;

  /// Sits inside one.
  final bool nested;
}

final _sqlSymbol = RegExp(
    r'^\s*(?:create\s+(?:or\s+replace\s+)?)?(procedure|function|package\s+body|package|trigger|view|type\s+body)\s+([\w$#."]+)',
    caseSensitive: false);
final _pythonSymbol = RegExp(r'^\s*(?:async\s+)?(def|class)\s+(\w+)');

// C-style languages, tried in this order.
final _type = RegExp(
    r'^\s*(?:(?:export|public|private|protected|internal|abstract|final|static|sealed|partial|open|data|default)\s+)*'
    r'(class|interface|enum|struct|mixin|extension|protocol|record|object)\s+(\w+)');
final _keywordFunction = RegExp(r'^\s*(?:[\w@]+\s+)*?(func|function|fun)\b\s*\*?\s*(?:\([^)]*\)\s*)?(\w+)');
final _arrow = RegExp(r'^\s*(?:export\s+)?(?:const|let|var)\s+(\w+)\s*=\s*(?:async\s+)?(?:\([^)]*\)|\w+)\s*=>');
// "Type name(" followed by a body, or by parameters on the next lines.
// "Type name(" and, without a type, "name(". What follows decides whether it is a call.
final _typedMethod = RegExp(r'^\s*(?:(?:[A-Za-z_@][\w<>\[\]?,.@]*|\([\w<>?, ]*\)\??)\s+)+(\w+)\s*(?:<[^>()]*>)?\(');
final _bareMethod = RegExp(r'^\s+(?:(?:async|static|get|set)\s+)*(\w+)\s*\(');
const _notNames = {
  'if', 'for', 'while', 'switch', 'catch', 'return', 'new', 'else', 'await', 'throw', 'do', 'try', 'function', 'with',
  'synchronized', 'using', 'lock', 'foreach', 'yield', 'case', 'super', 'this', 'assert', 'const'
};

/// Whether the parenthesis at [open] starts the parameters of something with a body.
bool _hasBody(List<String> text, int line, int open, {required bool typed}) {
  final s = text[line];
  var depth = 0;
  String? quote;
  for (var i = open; i < s.length; i++) {
    final c = s[i];
    if (quote != null) {
      if (c == r'\') {
        i++;
      } else if (c == quote) {
        quote = null;
      }
    } else if (c == '"' || c == "'" || c == '`') {
      quote = c;
    } else if (c == '(') {
      depth++;
    } else if (c == ')' && --depth == 0) {
      final rest = s.substring(i + 1).trim();
      if (!typed) return rest.startsWith('{');
      // The brace may be on a line of its own.
      if (rest.isEmpty) return line + 1 < text.length && text[line + 1].trim().startsWith('{');
      return RegExp(r'^(\{|=>|async\b|sync\b|throws\b|where\b|const\s*\{)').hasMatch(rest);
    }
  }
  // Parameters carried on to the next lines. A call ending "() {" is not that.
  return typed && RegExp(r'(\(|,)\s*[\[{]?\s*$').hasMatch(s);
}

const _containers = {
  'package', 'class', 'interface', 'enum', 'struct', 'mixin', 'extension', 'protocol', 'record', 'object', 'type'
};

const _sqlFiles = {'sql', 'pks', 'pkb', 'pls', 'plb', 'prc', 'fnc', 'trg', 'vw', 'tps', 'tpb', 'pck'};
const _cFiles = {'dart', 'java', 'js', 'ts', 'jsx', 'tsx', 'swift', 'kt', 'c', 'h', 'cpp', 'cs', 'go'};
const _markupFiles = {'html', 'htm', 'xhtml', 'xml', 'xsd', 'xsl', 'xslt', 'wsdl', 'svg', 'plist'};

typedef _Found = (String kind, String name, int line);

/// What [outline] lists for this type of file.
String outlineTitle(String path) {
  final extension = path.split('.').last.toLowerCase();
  if (_sqlFiles.contains(extension)) return 'Procedures & functions';
  if (extension == 'py' || extension == 'pyw') return 'Classes & functions';
  if (_cFiles.contains(extension)) return 'Classes & methods';
  if (_markupFiles.contains(extension)) return extension.contains('htm') ? 'Headings & ids' : 'Elements';
  return 'Keys';
}

/// The named parts of a file: procedures, classes, keys or elements, by its type.
/// Empty for types with nothing to list.
List<Symbol> outline(List<String> lines, String path) {
  final extension = path.split('.').last.toLowerCase();
  final text = [for (final l in lines) TextFile.content(l)];
  final List<_Found> found;
  if (_sqlFiles.contains(extension) || extension == 'py' || extension == 'pyw') {
    found = _declarations(text, path, [_sqlFiles.contains(extension) ? _sqlSymbol : _pythonSymbol]);
  } else if (_cFiles.contains(extension)) {
    found = _declarations(text, path, [_type, _keywordFunction, _arrow, _typedMethod, _bareMethod]);
  } else if (extension == 'json') {
    found = _jsonKeys(text);
  } else if (extension == 'yaml' || extension == 'yml') {
    found = _keys(text, RegExp(r'''^("[^"]*"|'[^']*'|[^\s#'"\[\]{}-][^:#]*?)\s*:(?:\s|$)'''));
  } else if (extension == 'properties') {
    found = _keys(text, RegExp(r'^\s*((?:\\.|[^#!\s=:\\])(?:\\.|[^\s=:\\])*)\s*[=:]'));
  } else if (_markupFiles.contains(extension)) {
    found = _elements(text.join('\n'), html: extension.contains('htm'));
  } else {
    found = const [];
  }
  final sql = _sqlFiles.contains(extension);
  // Elements and keys may share these words without holding anything.
  final code = sql || _cFiles.contains(extension) || extension == 'py' || extension == 'pyw';
  final symbols = <Symbol>[];
  var inside = false;
  for (var n = 0; n < found.length; n++) {
    final (kind, name, line) = found[n];
    final container = code && _containers.contains(kind.split(RegExp(r'\s')).first);
    // PL/SQL is often not indented inside its package; elsewhere indentation tells.
    final nested = sql ? inside && !container : code && text[line].startsWith(RegExp(r'\s'));
    inside = inside || container;
    symbols.add(Symbol(kind, name, line, n + 1 < found.length ? found[n + 1].$3 : text.length,
        container: container, nested: nested));
  }
  return symbols;
}

List<_Found> _declarations(List<String> text, String path, List<RegExp> patterns) {
  final colors = highlight(text, languageFor(path));
  final found = <_Found>[];
  for (var i = 0; i < text.length; i++) {
    for (final pattern in patterns) {
      final m = pattern.firstMatch(text[i]);
      if (m == null) continue;
      // Two groups are the kind and the name; one is the name of a method.
      final kind = m.groupCount == 2 ? m[1]!.toLowerCase() : 'method';
      final name = m[m.groupCount]!;
      // An arrow function starts with "const"; a method never starts with one of these words.
      final method = pattern == _typedMethod || pattern == _bareMethod;
      if (method && (_notNames.contains(name) || _notNames.contains(text[i].trim().split(RegExp(r'\W')).first))) {
        continue;
      }
      if (method && !_hasBody(text, i, m.end - 1, typed: pattern == _typedMethod)) {
        continue;
      }
      // A declaration that is commented out, or inside a string, is not one.
      final word = text[i].indexOf(name);
      if (colors[i].any((t) => (t.$3 == Kind.comment || t.$3 == Kind.string) && t.$1 <= word && word < t.$2)) continue;
      found.add((kind, name, i));
      break;
    }
  }
  return found;
}

List<_Found> _keys(List<String> text, RegExp pattern) => [
      for (var i = 0; i < text.length; i++)
        if (pattern.firstMatch(text[i]) case final m?) ('key', m[1]!, i)
    ];

/// Keys of the outermost object.
List<_Found> _jsonKeys(List<String> text) {
  final token = RegExp(r'"((?:\\.|[^"\\])*)"(\s*:)?|[{}\[\]]|//.*');
  final found = <_Found>[];
  var depth = 0;
  for (var i = 0; i < text.length; i++) {
    for (final m in token.allMatches(text[i])) {
      final part = m[0]!;
      if (part == '{' || part == '[') {
        depth++;
      } else if (part == '}' || part == ']') {
        depth--;
      } else if (depth == 1 && m[2] != null) {
        found.add(('key', m[1]!, i));
      }
    }
  }
  return found;
}

/// Headings and ids in a web page; the root's children and ids in other XML.
List<_Found> _elements(String text, {required bool html}) {
  final token = RegExp(
      r'<!--[\s\S]*?(?:-->|$)|<!\[CDATA\[[\s\S]*?(?:\]\]>|$)|<(/?)([A-Za-z_][\w:.-]*)((?:"[^"]*"|' "'[^']*'" r'''|[^>"'])*?)(/?)>''');
  final id = RegExp(r'''\b(id|name)\s*=\s*["']([^"']*)["']''');
  final heading = RegExp(r'^h[1-6]$', caseSensitive: false);
  final found = <_Found>[];
  var depth = 0, line = 0, counted = 0;
  for (final m in token.allMatches(text)) {
    final tag = m[2];
    if (tag == null) continue;
    if (m[1] == '/') {
      depth--;
      continue;
    }
    line += '\n'.allMatches(text.substring(counted, m.start)).length;
    counted = m.start;
    final attributes = {for (final a in id.allMatches(m[3]!)) a[1]!: a[2]!};
    if (html && heading.hasMatch(tag)) {
      final close = text.indexOf('</', m.end);
      final title = close < 0 ? '' : text.substring(m.end, close).replaceAll(RegExp(r'<[^>]*>'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
      found.add((tag.toLowerCase(), title.isEmpty ? attributes['id'] ?? tag : title, line));
    } else if (attributes['id'] case final value?) {
      found.add((tag, value, line));
    } else if (!html && depth == 1) {
      found.add(('element', attributes['name'] ?? tag, line));
    }
    // HTML leaves many elements unclosed, so depth means something only in XML.
    if (m[4] != '/') depth++;
  }
  return found;
}

/// What is on screen when unchanged code is hidden: a row number, or a fold
/// standing for the rows [start] up to [end].
class Shown {
  const Shown.row(this.start) : end = start, folded = false;
  const Shown.fold(this.start, this.end) : folded = true;
  final int start, end;
  final bool folded;
}

/// Keeps [around] lines on each side of every row for which [keep] is true.
List<Shown> fold(int count, bool Function(int row) keep, {bool hide = true, Set<int> open = const {}, int around = 3}) {
  if (!hide) return [for (var i = 0; i < count; i++) Shown.row(i)];
  final visible = List.filled(count, false);
  for (var i = 0; i < count; i++) {
    if (!keep(i)) continue;
    for (var k = max(0, i - around); k < min(count, i + around + 1); k++) {
      visible[k] = true;
    }
  }
  final result = <Shown>[];
  var i = 0;
  while (i < count) {
    if (visible[i]) {
      result.add(Shown.row(i++));
      continue;
    }
    var end = i;
    while (end < count && !visible[end]) {
      end++;
    }
    // Folding one line saves nothing.
    if (end - i < 2 || open.contains(i)) {
      for (; i < end; i++) {
        result.add(Shown.row(i));
      }
    } else {
      result.add(Shown.fold(i, end));
      i = end;
    }
  }
  return result;
}
