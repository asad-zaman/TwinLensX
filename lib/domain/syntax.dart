enum Kind { keyword, string, number, comment }

typedef Token = (int start, int end, Kind kind);

/// Something that may run over several lines, such as a block comment.
typedef Block = (String open, String close, Kind kind);

/// A pattern that never matches, for the parts a language does not have.
const _none = r'(?!)';

class Language {
  Language({
    String comment = _none,
    this.blocks = const [],
    String string = _none,
    String key = _none,
    String attribute = _none,
    String number = r'\b\d+(?:\.\d+)?\b',
    String words = '',
    String word = r'[A-Za-z_]\w*',
    this.ignoreCase = false,
  })  : keywords = words.split(' ').toSet(),
        pattern = RegExp('(?<comment>$comment)'
            '|(?<block>${blocks.isEmpty ? _none : blocks.map((b) => RegExp.escape(b.$1)).join('|')})'
            // Keys come before strings, because a JSON key is both.
            '|(?<key>$key)|(?<attribute>$attribute)|(?<string>$string)|(?<number>$number)|(?<word>$word)');
  final RegExp pattern;
  final List<Block> blocks;
  final Set<String> keywords;
  final bool ignoreCase;
}

const _blockComment = ('/*', '*/', Kind.comment);
const _markupComment = ('<!--', '-->', Kind.comment);
const _double = r'"(?:\\.|[^"\\])*"?';
const _single = r"'(?:\\.|[^'\\])*'?";

final _sql = Language(
    comment: r'--.*',
    blocks: const [_blockComment],
    string: "'(?:[^']|'')*'?",
    words: 'accept alter and any as asc authid begin between binary_integer body boolean bulk by case char clob close '
        'collect column commit constant constraint continue create cursor date declare decode default delete desc '
        'distinct drop else elsif end exception execute exists exit false fetch for forall foreign from function goto '
        'grant group having if immediate in index insert integer intersect into is join key left like limit loop merge '
        'minus not nowait null number nvl of on open or order out outer others package pls_integer pragma primary '
        'procedure raise record ref replace return returning right rollback row rowcount rownum rowtype savepoint '
        'select sequence set sqlcode sqlerrm synonym sysdate systimestamp table then timestamp to trigger true type '
        'union unique update using values varchar varchar2 view when where while with',
    ignoreCase: true);

final _cLike = Language(
    comment: r'//.*',
    blocks: const [_blockComment],
    string: '$_single|$_double',
    words: 'abstract async await bool boolean break case catch char class const continue default defer do double else '
        'enum export extends extension false final finally float for from func function fun guard if implements import '
        'in int interface is let long namespace new null nil override package private protected public return static '
        'struct super switch this throw throws true try typedef typeof val var void when while with yield');

final _python = Language(
    comment: r'#.*',
    blocks: const [('"""', '"""', Kind.string), ("'''", "'''", Kind.string)],
    string: '$_single|$_double',
    words: 'False None True and as assert async await break case class continue def del elif else except finally for '
        'from global if import in is lambda match nonlocal not or pass raise return self try while with yield');

// Quotes count only after "=", so an apostrophe in ordinary text colours nothing.
final _markup = Language(
    blocks: const [_markupComment, ('<![CDATA[', ']]>', Kind.string)],
    key: r'</?[A-Za-z_!?][\w:.-]*|[/?]?>',
    attribute: r'[A-Za-z_:][\w:.-]*(?=\s*=)',
    string: r'''(?<==\s*)(?:"[^"]*"?|'[^']*'?)''',
    number: _none,
    word: _none);

final _json = Language(
    comment: r'//.*',
    blocks: const [_blockComment],
    key: '$_double(?=\\s*:)',
    string: _double,
    number: r'-?\b\d+(?:\.\d+)?(?:[eE][+-]?\d+)?\b',
    words: 'true false null');

final _yaml = Language(
    comment: r'(?<!\S)#.*',
    // A name at the start of a line, or of a list item, followed by a colon.
    key: r'''(?<=^\s*(?:-\s+)*)(?:"[^"]*"|'[^']*'|[^\s#'"\[\]{}-][^:#]*?)(?=\s*:(?:\s|$))''',
    // Quotes count only where a value can start.
    string: '(?<=(?:^|[:\\-\\[{,])\\s*)(?:$_double|$_single)',
    words: 'true false null yes no on off',
    word: r'[A-Za-z_][\w-]*',
    ignoreCase: true);

final _properties = Language(
    comment: r'^\s*[#!].*',
    key: r'^\s*(?:\\.|[^\s=:\\])+(?=\s*[=:])',
    word: _none);

final _byExtension = <String, Language>{
  for (final e in ['sql', 'pks', 'pkb', 'pls', 'plb', 'prc', 'fnc', 'trg', 'vw', 'tps', 'tpb', 'pck']) e: _sql,
  for (final e in ['dart', 'java', 'js', 'ts', 'jsx', 'tsx', 'swift', 'kt', 'c', 'h', 'cpp', 'cs', 'go']) e: _cLike,
  for (final e in ['py', 'pyw']) e: _python,
  for (final e in ['html', 'htm', 'xhtml', 'xml', 'xsd', 'xsl', 'xslt', 'wsdl', 'svg', 'plist']) e: _markup,
  'json': _json,
  for (final e in ['yaml', 'yml']) e: _yaml,
  'properties': _properties,
};

Language? languageFor(String path) => _byExtension[path.split('.').last.toLowerCase()];

/// The coloured parts of each line. Blocks carry over from line to line.
List<List<Token>> highlight(List<String> lines, Language? language) {
  if (language == null) return List.filled(lines.length, const []);
  Block? open;
  return [
    for (final line in lines)
      () {
        final tokens = <Token>[];
        var at = 0;

        /// Colours from [start] up to the end of the open block, if it closes on this line.
        void finish(int start, int from) {
          final (_, close, kind) = open!;
          final found = line.indexOf(close, from);
          at = found < 0 ? line.length : found + close.length;
          if (at > start) tokens.add((start, at, kind));
          if (found >= 0) open = null;
        }

        if (open != null) finish(0, 0);
        while (at < line.length) {
          final match = language.pattern.allMatches(line, at).firstOrNull;
          if (match == null) break;
          at = match.end;
          void add(Kind kind) => tokens.add((match.start, match.end, kind));
          if (match.namedGroup('block') case final String opening) {
            open = language.blocks.firstWhere((b) => b.$1 == opening);
            finish(match.start, match.end);
          } else if (match.namedGroup('comment') != null) {
            add(Kind.comment);
          } else if (match.namedGroup('key') != null) {
            add(Kind.keyword);
          } else if (match.namedGroup('attribute') != null || match.namedGroup('number') != null) {
            add(Kind.number);
          } else if (match.namedGroup('string') != null) {
            add(Kind.string);
          } else {
            final word = match[0]!;
            if (language.keywords.contains(language.ignoreCase ? word.toLowerCase() : word)) add(Kind.keyword);
          }
        }
        return tokens;
      }()
  ];
}
