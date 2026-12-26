import 'dart:typed_data';

import 'documents.dart';
import 'folder_diff.dart';
import 'settings.dart';
import 'text_file.dart';

/// Something about a file or folder that did not work, in words for the user.
class FileProblem implements Exception {
  const FileProblem(this.message, [this.path]);
  final String message;
  final String? path;

  @override
  String toString() => path == null ? message : '$message: $path';
}

/// When a file was last written, and its size.
typedef Stamp = (DateTime changed, int size);

abstract interface class FileRepository {
  bool isFolder(String path);

  /// Null for a file that is not there.
  FileKind? kindOf(String path);

  /// Null for a file that is not there.
  Stamp? stamp(String path);

  /// A file that is not there reads as empty. Throws [FileProblem] for a binary file.
  TextFile read(String path);

  /// Null for a file that is not there.
  Uint8List? readBytes(String path);

  /// Writes in place, so that permissions and symlinks survive. Throws [FileProblem].
  void write(String path, TextFile file);

  /// Makes text of files that are not text. Throws [FileProblem].
  Future<Converted> convert(List<String> paths);

  /// Returns where the page was saved. Throws [FileProblem].
  String saveReport(String name, String html);
}

enum EntryKind { none, file, folder, link }

abstract interface class FolderRepository {
  /// Either side may be null, which lists the other folder on its own.
  Future<List<FolderNode>> compare(String? left, String? right);

  /// What lies in a folder, folders first. Throws [FileProblem].
  List<({String path, bool isFolder})> list(String folder);

  EntryKind kindAt(String path);
  void createFolder(String path);

  /// Copies a file, a link, or a folder without what [leaveOut] names. Throws [FileProblem].
  void copy(String from, String to, {bool Function(String inside, bool isFolder)? leaveOut});

  /// A place for files about to be replaced or removed.
  String newBackup();

  /// Takes something away by moving it to [to]. Throws [FileProblem].
  void moveAway(String path, String to);

  /// Leaves a folder alone that still holds something. Throws [FileProblem].
  void removeIfEmpty(String folder);
}

/// What the app remembers between two runs.
abstract interface class SettingsRepository {
  abstract AppTheme theme;
  abstract CodeView codeView;

  /// Whether the list of procedures, classes or keys is wanted.
  abstract bool outline;

  /// Names left out of folder comparisons, as typed.
  abstract String hiddenNames;

  /// Newest first, without those that are gone.
  List<RecentPair> recent();
  void addRecent(String left, String right);
}

/// What only the system around the app can do.
abstract interface class SystemServices {
  /// Whether the system has a panel that takes files and folders alike.
  bool get hasPicker;

  /// The chosen file or folder, or null when cancelled.
  Future<String?> pick(String? start);

  /// Where a picker starts that was given no place.
  String get home;

  Future<void> openFile(String path);
  void dragWindow();
  void zoomWindow();

  /// Reports files dropped on the window, [x] being 0 at its left edge and 1 at its right,
  /// and changes to and from full screen.
  void listen({required void Function(List<String> paths, double x) onDrop, required void Function(bool on) onFullScreen});
  void stopListening();

  /// Ends the app. The program that started it reads the [code].
  void quit(int code);

  /// What git calls the two sides, when a git command started the app.
  (String, String)? gitSideNames();
}
