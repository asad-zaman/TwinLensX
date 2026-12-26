enum Status { same, different, leftOnly, rightOnly }

class FolderNode {
  FolderNode(this.name, this.path, this.isDirectory, this.status, this.children, {this.left, this.right});

  /// Size and time of a file on each side that has it.
  final (int size, DateTime changed)? left, right;

  /// Files in here that are not the same on both sides.
  late final int differing = isDirectory
      ? children.fold(0, (sum, c) => sum + c.differing)
      : status == Status.same ? 0 : 1;
  final String name, path;
  final bool isDirectory;
  final Status status;
  final List<FolderNode> children;
}

/// Every file that is not the same on both sides, wherever it sits.
List<FolderNode> changedFiles(List<FolderNode> nodes) => [
      for (final n in nodes)
        if (n.isDirectory) ...changedFiles(n.children) else if (n.status != Status.same) n
    ]..sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));

const ignoredNames = {'.git', '.DS_Store', 'node_modules', '.build', '.dart_tool'};

/// Whether a name or path is covered by patterns such as "*.log, build/, docs/*.txt".
bool Function(String path, bool isDirectory) hiddenBy(String patterns) {
  final tests = [
    for (final part in patterns.split(RegExp(r'[,;]')))
      if (part.trim().replaceAll('/', '').isNotEmpty)
        () {
          var p = part.trim();
          final folder = p.endsWith('/');
          if (folder) p = p.substring(0, p.length - 1);
          final whole = p.contains('/');
          final pattern = RegExp(
              '^${RegExp.escape(p).replaceAll(r'\*', '.*').replaceAll(r'\?', '.')}\$', caseSensitive: false);
          return (String path, bool isDirectory) =>
              (!folder || isDirectory) && pattern.hasMatch(whole ? path : path.split('/').last);
        }()
  ];
  return (path, isDirectory) => tests.any((t) => t(path, isDirectory));
}

/// The tree without its hidden items. A folder that then has nothing different counts as the same.
List<FolderNode> withoutHidden(List<FolderNode> nodes, bool Function(String path, bool isDirectory) hidden) => [
      for (final n in nodes)
        if (!hidden(n.path, n.isDirectory))
          if (!n.isDirectory || n.children.isEmpty)
            n
          else
            () {
              final children = withoutHidden(n.children, hidden);
              final status = n.status == Status.different && children.every((c) => c.status == Status.same)
                  ? Status.same
                  : n.status;
              return FolderNode(n.name, n.path, true, status, children);
            }()
    ];

/// What making one side like the other takes. Files are listed one by one, so that
/// nothing the comparison leaves out, such as .git, is touched along with its folder.
class SyncPlan {
  SyncPlan(List<FolderNode> nodes, {required bool toRight}) {
    void walk(List<FolderNode> list) {
      for (final n in list) {
        final extra = n.status == (toRight ? Status.rightOnly : Status.leftOnly);
        if (n.status == Status.same) continue;
        if (n.isDirectory) {
          if (extra) {
            extraFolders.add(n.path);
          } else if (n.status != Status.different) {
            newFolders.add(n.path);
          } else if (n.children.isEmpty) {
            clashes.add(n.path); // A folder here, a file there.
          }
          walk(n.children);
        } else {
          (extra ? extras : n.status == Status.different ? changed : added).add(n.path);
        }
      }
    }

    walk(nodes);
  }
  final added = <String>[], changed = <String>[], extras = <String>[], clashes = <String>[];
  final newFolders = <String>[], extraFolders = <String>[];

  bool get isEmpty => [added, changed, extras, newFolders, extraFolders].every((l) => l.isEmpty);
}
