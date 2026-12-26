import 'package:riverpod/riverpod.dart';

import '../domain/documents.dart';
import 'services.dart';

/// The two files as text, for files that are not text.
final convertedProvider = FutureProvider.autoDispose.family<Converted, (String, String)>(
    (ref, paths) => ref.watch(fileRepositoryProvider).convert([paths.$1, paths.$2]),
    // A file that cannot be read stays that way until the user asks again.
    retry: (_, _) => null);

/// What kinds of files the two are; those that are not there do not count.
Set<FileKind> kindsOf(Ref ref, String? left, String? right) {
  final files = ref.read(fileRepositoryProvider);
  return {for (final p in [left, right]) if (p != null) ?files.kindOf(p)};
}

/// How two paths can be shown.
enum ViewKind { text, picture, document, folder, mixed }

/// Works out the view that suits two paths. Read, not watched: files change.
final viewKindProvider = Provider<ViewKind Function(String? left, String? right)>((ref) => (left, right) {
      final given = [?left, ?right], files = ref.read(fileRepositoryProvider);
      final folders = given.where(files.isFolder).length;
      if (folders > 0) return folders == given.length ? ViewKind.folder : ViewKind.mixed;
      final kinds = kindsOf(ref, left, right);
      if (kinds.every((k) => k == FileKind.text)) return ViewKind.text;
      return kinds.length == 1 && kinds.first == FileKind.image ? ViewKind.picture : ViewKind.document;
    });

/// Whether both files are plain tables, which can be edited as text too.
final areTablesProvider = Provider<bool Function(String left, String right)>(
    (ref) => (left, right) => kindsOf(ref, left, right).every((k) => k == FileKind.table));
