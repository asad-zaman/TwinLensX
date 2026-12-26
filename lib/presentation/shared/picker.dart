import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/services.dart';
import '../../domain/paths.dart';
import '../../domain/repositories.dart';
import 'dialogs.dart';
import 'theme.dart';

/// Returns the chosen file or folder, or null when cancelled. Starts next to [near].
Future<String?> pickPath(BuildContext context, WidgetRef ref, String? near) async {
  final system = ref.read(systemServicesProvider), start = near == null ? null : parentOf(near);
  if (!system.hasPicker) return showDialog<String>(context: context, builder: (_) => PathBrowser(start));
  try {
    return await system.pick(start);
  } catch (e) {
    if (context.mounted) await showMessage(context, 'Could not open the picker: $e');
    return null;
  }
}

/// Finds a file or a folder, for systems whose own dialogs take only one of the two.
class PathBrowser extends ConsumerStatefulWidget {
  const PathBrowser(this.start, {super.key});
  final String? start;
  @override
  ConsumerState<PathBrowser> createState() => _PathBrowserState();
}

class _PathBrowserState extends ConsumerState<PathBrowser> {
  late String folder;
  String? selected, problem;
  var entries = <({String path, bool isFolder})>[];
  final address = TextEditingController();
  DateTime lastTap = DateTime(0);

  @override
  void initState() {
    super.initState();
    final start = widget.start;
    open(start != null && ref.read(fileRepositoryProvider).isFolder(start) ? start : ref.read(systemServicesProvider).home);
  }

  @override
  void dispose() {
    address.dispose();
    super.dispose();
  }

  void open(String path) {
    folder = path;
    address.text = path;
    selected = problem = null;
    try {
      entries = ref.read(folderRepositoryProvider).list(path);
    } on FileProblem catch (e) {
      entries = [];
      problem = e.message;
    }
  }

  void tap(({String path, bool isFolder}) entry) {
    final again = selected == entry.path && DateTime.now().difference(lastTap).inMilliseconds < 400;
    lastTap = DateTime.now();
    if (again && !entry.isFolder) {
      Navigator.pop(context, entry.path);
    } else {
      setState(() => again ? open(entry.path) : selected = entry.path);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Choose a file or folder'),
        content: SizedBox(
          width: 640,
          height: 420,
          child: Column(children: [
            Row(children: [
              IconButton(
                  tooltip: 'Up one folder',
                  icon: const Icon(Icons.arrow_upward),
                  onPressed: () => setState(() => open(parentOf(folder)))),
              Expanded(
                  child: TextField(
                      controller: address,
                      onSubmitted: (path) => setState(() => open(path.trim())))),
            ]),
            if (problem != null) Text(problem!),
            Expanded(
              child: ListView.builder(
                itemExtent: 28,
                itemCount: entries.length,
                itemBuilder: (_, i) {
                  final entry = entries[i];
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (_) => tap(entry),
                    child: Container(
                      color: selected == entry.path ? brandBlue.withValues(alpha: 0.2) : null,
                      child: Row(children: [
                        Icon(entry.isFolder ? Icons.folder : Icons.description_outlined, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                            child: Text(baseName(entry.path),
                                overflow: TextOverflow.ellipsis)),
                      ]),
                    ),
                  );
                },
              ),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, selected ?? folder),
              child: Text(selected == null ? 'Choose This Folder' : 'Choose')),
        ],
      );
}
