import 'dart:io';

import '../domain/git_names.dart';

/// Looks up the chain of parent processes for the git command that started this app.
/// Git passes the difftool only two temporary folders, so the names are found there.
/// Not available on Windows, which has no `ps`.
(String, String)? findGitSideNames() {
  var process = pid;
  try {
    for (var i = 0; i < 8 && process > 1; i++) {
      final line = (Process.runSync('ps', ['-ww', '-o', 'ppid=,args=', '-p', '$process']).stdout as String).trim();
      final words = line.split(RegExp(r'\s+'));
      final names = sideNames(words.sublist(1));
      if (names != null) return names;
      process = int.tryParse(words.first) ?? 0;
    }
  } on ProcessException {
    // The folders are then shown under their own names.
  }
  return null;
}
