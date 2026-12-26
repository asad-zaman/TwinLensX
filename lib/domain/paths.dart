/// Git's names for "no file": how added and deleted files arrive.
bool isNoFile(String path) => path == '/dev/null' || path.toLowerCase() == 'nul';

String baseName(String path) =>
    path.split(RegExp(r'[/\\]')).lastWhere((s) => s.isNotEmpty, orElse: () => path);

/// The folder a file or folder lies in.
String parentOf(String path) {
  final end = path.replaceFirst(RegExp(r'[/\\]+$'), '');
  final cut = end.lastIndexOf(RegExp(r'[/\\]'));
  return cut < 0 ? '.' : cut == 0 ? path[0] : end.substring(0, cut);
}
