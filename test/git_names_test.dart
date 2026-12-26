import 'package:flutter_test/flutter_test.dart';
import 'package:twinlens/domain/git_names.dart';

void main() {
  test('the sides are named after what was compared', () {
    (String, String)? names(String command) => sideNames(command.split(' '));
    expect(names('git difftool --dir-diff --tool=sourcetree origin/main...origin/pay'), ('origin/main', 'origin/pay'));
    expect(names('/usr/bin/git difftool -d -t sourcetree v1..v2 -- src'), ('v1', 'v2'));
    expect(names('git difftool -d main feature'), ('main', 'feature'));
    expect(names('git difftool -d main'), ('main', 'Working copy'));
    expect(names('git difftool -d'), ('Staged', 'Working copy'));
    expect(names('git difftool -d --cached'), ('HEAD', 'Staged'));
    expect(names('git difftool -d main...'), ('main', 'HEAD'));
    expect(names('sh -c twinlens'), isNull);
  });
}
