import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/documents.dart';
import '../compare/compare_screen.dart';
import '../documents/document_screen.dart';
import '../documents/image_screen.dart';
import '../folder/folder_screen.dart';
import '../shared/scaffold.dart';

const notBoth = 'Choose two files or two folders, not one of each.';

/// The screen that suits two files or folders. The choice is made once, when it opens.
class ComparisonView extends ConsumerStatefulWidget {
  const ComparisonView(this.left, this.right, {super.key, this.embedded = false, this.sides});
  final String? left, right;

  /// Shown inside another screen, which does the picking and takes the dropped files.
  final bool embedded;

  /// Shown above the panes instead of the folders, such as branch names.
  final (String, String)? sides;

  @override
  ConsumerState<ComparisonView> createState() => _ComparisonViewState();
}

class _ComparisonViewState extends ConsumerState<ComparisonView> {
  late final kind = ref.read(viewKindProvider)(widget.left, widget.right);

  @override
  Widget build(BuildContext context) {
    final ComparisonView(:left, :right, :embedded, :sides) = widget;
    // A blank pane to type in makes no sense opposite a picture or a document.
    final a = left ?? '/dev/null', b = right ?? '/dev/null';
    return switch (kind) {
      ViewKind.text => FileDiffScreen(left, right, embedded: embedded, sides: sides),
      ViewKind.picture => ImageScreen(a, b, embedded: embedded, sides: sides),
      ViewKind.document => DocumentScreen(a, b, embedded: embedded, sides: sides),
      ViewKind.folder => FolderScreen(left, right),
      ViewKind.mixed => const GlassScaffold(title: 'TwinLensX', body: Center(child: Text(notBoth))),
    };
  }
}

/// Without a page animation: the tab fills in place rather than looking like a new one.
Future<void> replaceScreen(BuildContext context, Widget screen) => Navigator.of(context).pushReplacement(PageRouteBuilder(
    pageBuilder: (_, _, _) => screen, transitionDuration: Duration.zero, reverseTransitionDuration: Duration.zero));
