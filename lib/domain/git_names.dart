/// What the two sides of `git difftool <words>` are called, or null if that cannot be told.
(String, String)? sideNames(List<String> command) {
  final start = command.indexOf('difftool');
  if (start < 0) return null;
  final revisions = <String>[];
  var staged = false;
  for (var i = start + 1; i < command.length; i++) {
    final word = command[i];
    if (word == '--') break;
    if (const {'-t', '--tool', '-x', '--extcmd'}.contains(word)) {
      i++; // Its value follows.
    } else if (word == '--cached' || word == '--staged') {
      staged = true;
    } else if (!word.startsWith('-')) {
      revisions.add(word);
    }
  }
  if (revisions.length == 1 && revisions.first.contains('..')) {
    final ends = revisions.first.split(RegExp(r'\.\.\.?'));
    return (ends[0].isEmpty ? 'HEAD' : ends[0], ends[1].isEmpty ? 'HEAD' : ends[1]);
  }
  if (staged) return (revisions.firstOrNull ?? 'HEAD', 'Staged');
  return switch (revisions) {
    [] => ('Staged', 'Working copy'),
    [final one] => (one, 'Working copy'),
    [final one, final two] => (one, two),
    // More words are paths without "--"; which are revisions is a guess.
    _ => null,
  };
}
