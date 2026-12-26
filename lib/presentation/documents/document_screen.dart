import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/documents.dart';
import '../../domain/paths.dart';
import '../compare/compare_screen.dart';
import '../shared/editors.dart';
import '../shared/scaffold.dart';

/// Tables, Word and PDF documents and binary files, compared as text.
class DocumentScreen extends ConsumerStatefulWidget {
  const DocumentScreen(this.left, this.right, {super.key, this.embedded = false, this.sides});
  final String left, right;
  final bool embedded;
  final (String, String)? sides;
  @override
  ConsumerState<DocumentScreen> createState() => _DocumentState();
}

class _DocumentState extends ConsumerState<DocumentScreen> {
  late final reading = convertedProvider((widget.left, widget.right));
  // A CSV file is text as well, and can be edited that way.
  late final csv = ref.read(areTablesProvider)(widget.left, widget.right);
  var asText = false;

  @override
  Widget build(BuildContext context) {
    if (asText) {
      return FileDiffScreen(widget.left, widget.right,
          key: const ValueKey('text'),
          embedded: widget.embedded,
          sides: widget.sides,
          switchView: ('As table', leaveText));
    }
    final result = ref.watch(reading);
    if (result.value case final converted? when !result.isLoading && !result.hasError) {
      return FileDiffScreen(widget.left, widget.right,
          key: ObjectKey(converted),
          embedded: widget.embedded,
          sides: widget.sides,
          converted: converted,
          reread: () => ref.invalidate(reading),
          switchView: csv ? ('As text', () => setState(() => asText = true)) : null);
    }
    final message = Center(
        child: Padding(
            padding: const EdgeInsets.all(20),
            child: Text(result.hasError && !result.isLoading ? '${result.error}' : 'Reading…')));
    return widget.embedded ? message : GlassScaffold(title: baseName(widget.right), body: message);
  }

  Future<void> leaveText() async {
    if (!await ref.read(editorsProvider).mayLeave(context) || !mounted) return;
    ref.invalidate(reading); // It may have been edited.
    setState(() => asText = false);
  }
}
