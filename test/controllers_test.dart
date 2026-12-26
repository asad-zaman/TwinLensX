import 'dart:typed_data';

import 'package:riverpod/misc.dart' show Override;
import 'package:riverpod/riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:twinlens/application/compare_controller.dart';
import 'package:twinlens/application/compare_state.dart';
import 'package:twinlens/application/folder_controller.dart';
import 'package:twinlens/application/merge_controller.dart';
import 'package:twinlens/application/services.dart';
import 'package:twinlens/application/workspace.dart';
import 'package:twinlens/domain/comparison.dart';
import 'package:twinlens/domain/documents.dart';
import 'package:twinlens/domain/folder_diff.dart';
import 'package:twinlens/domain/merge.dart';
import 'package:twinlens/domain/repositories.dart';
import 'package:twinlens/domain/settings.dart';
import 'package:twinlens/domain/text_file.dart';

/// Files that exist only here.
class MemoryFiles implements FileRepository {
  MemoryFiles(this.texts);
  final Map<String, String> texts;
  var clock = 0;
  final _times = <String, int>{};

  /// As another program would.
  void put(String path, String text) {
    texts[path] = text;
    _times[path] = ++clock;
  }

  @override
  Stamp? stamp(String path) =>
      texts.containsKey(path) ? (DateTime.fromMillisecondsSinceEpoch(_times[path] ?? 0), texts[path]!.length) : null;
  @override
  TextFile read(String path) => TextFile(texts[path] ?? '');
  @override
  void write(String path, TextFile file) =>
      path == '/locked' ? throw const FileProblem('Permission denied', '/locked') : put(path, file.text);
  @override
  bool isFolder(String path) => false;
  @override
  FileKind? kindOf(String path) => texts.containsKey(path) ? FileKind.text : null;
  @override
  Uint8List? readBytes(String path) => null;
  @override
  Future<Converted> convert(List<String> paths) => throw UnimplementedError();
  @override
  String saveReport(String name, String html) => name;
}

class MemorySettings implements SettingsRepository {
  @override
  AppTheme theme = AppTheme.system;
  @override
  CodeView codeView = const CodeView();
  @override
  bool outline = true;
  @override
  String hiddenNames = '';
  final pairs = <RecentPair>[];
  @override
  void addRecent(String left, String right) => pairs.insert(0, (left: left, right: right, folders: false));
  @override
  List<RecentPair> recent() => [...pairs];
}

/// Remembers what it was asked to do.
class LoggedFolders implements FolderRepository {
  LoggedFolders(this.nodes);
  final List<FolderNode> nodes;
  final log = <String>[];
  @override
  Future<List<FolderNode>> compare(String? left, String? right) async => nodes;
  @override
  EntryKind kindAt(String path) => path.contains('missing') ? EntryKind.none : EntryKind.file;
  @override
  void copy(String from, String to, {bool Function(String, bool)? leaveOut}) => log.add('copy $from $to');
  @override
  void moveAway(String path, String to) => log.add('away $path $to');
  @override
  String newBackup() => '/backup';
  @override
  void createFolder(String path) => log.add('folder $path');
  @override
  void removeIfEmpty(String folder) => log.add('tidy $folder');
  @override
  List<({String path, bool isFolder})> list(String folder) => const [];
}

void main() {
  ProviderContainer container(List<Override> overrides) {
    final made = ProviderContainer(
        overrides: [settingsRepositoryProvider.overrideWithValue(MemorySettings()), ...overrides]);
    addTearDown(made.dispose);
    return made;
  }

  (CompareController, CompareState Function()) comparing(MemoryFiles files, [String? left = '/a', String? right = '/b']) {
    final app = container([fileRepositoryProvider.overrideWithValue(files)]);
    final provider = compareProvider(CompareRequest(left, right));
    app.listen(provider, (_, _) {});
    return (app.read(provider.notifier), () => app.read(provider));
  }

  test('typing on a line is one undo step, and saving writes only what changed', () {
    final files = MemoryFiles({'/a': 'x\ny\n', '/b': 'x\nz\n'});
    final (controller, state) = comparing(files);
    expect(state().comparison.hunks, hasLength(1));
    expect(controller.startEdit(1, 0), 'y');
    for (final text in ['', 'q', 'z']) {
      controller.type(text);
      controller.applyTyping();
    }
    controller.commit();
    expect(state().comparison.hunks, isEmpty);
    expect(state().history, hasLength(1));
    expect(controller.dirty, isTrue);
    controller.save();
    expect(files.texts, {'/a': 'x\nz\n', '/b': 'x\nz\n'});
    expect(files.clock, 1);
    expect(controller.dirty, isFalse);
    controller.undo();
    expect(state().files[0].text, 'x\ny\n');
    expect(controller.dirty, isTrue);
  });

  test('an earlier state stays as it was after an edit', () {
    final (controller, state) = comparing(MemoryFiles({'/a': 'x\ny\n', '/b': 'x\nz\n'}));
    final before = state();
    controller.press(1, 0, extend: false);
    controller.moveSelection(0);
    expect(state().files[1].text, 'x\ny\n');
    expect(before.files[1].text, 'x\nz\n');
    expect(before.comparison.hunks, hasLength(1));
  });

  test('Enter splits a line, Backspace joins it again, and the cursor follows', () {
    final (controller, state) = comparing(MemoryFiles({'/a': 'one two\n', '/b': 'one two\n'}));
    controller.startEdit(0, 1);
    expect(controller.insert('\n', 4, 4), (row: 1, side: 1, column: 0));
    expect(state().files[1].text, 'one \ntwo\n');
    controller.startEdit(1, 1);
    expect(controller.join(-1), (row: 0, side: 1, column: 4));
    expect(state().files[1].text, 'one two\n');
  });

  test('a file that cannot be written says so and stays unsaved', () {
    final (controller, _) = comparing(MemoryFiles({'/a': 'x\n', '/locked': 'y\n'}), '/a', '/locked');
    controller.press(0, 0, extend: false);
    controller.moveSelection(0);
    expect(controller.save, throwsA(isA<FileProblem>().having((e) => '$e', 'text', 'Permission denied: /locked')));
    expect(controller.dirty, isTrue);
  });

  testWidgets('a change from outside is taken over, unless there are edits here', (tester) async {
    final files = MemoryFiles({'/a': 'x\n', '/b': 'y\n'});
    final app = ProviderContainer(overrides: [
      settingsRepositoryProvider.overrideWithValue(MemorySettings()),
      fileRepositoryProvider.overrideWithValue(files),
    ]);
    final provider = compareProvider(CompareRequest('/a', '/b'));
    app.listen(provider, (_, _) {});
    files.put('/b', 'x\n');
    await tester.pump(const Duration(seconds: 3));
    expect(app.read(provider).comparison.hunks, isEmpty);
    app.read(provider.notifier).startEdit(0, 0);
    app.read(provider.notifier).type('mine');
    app.read(provider.notifier).commit();
    files.put('/b', 'other\n');
    await tester.pump(const Duration(seconds: 3));
    expect(app.read(provider).stale, isTrue);
    expect(app.read(provider).files[0].text, 'mine\n');
    // Its timer has to be gone before the test ends.
    app.dispose();
  });

  test('ignoring case and swapping keep the comparison right', () {
    final (controller, state) = comparing(MemoryFiles({'/a.sql': 'BEGIN\n1\n', '/b.sql': 'begin\n2\n'}), '/a.sql', '/b.sql');
    expect(state().comparison.tally, (changed: 1, added: 0, removed: 0));
    controller.ignore(const IgnoreOptions(letterCase: true));
    expect(state().comparison.hunks.single.leftStart, 1);
    controller.swap();
    expect(state().paths, ['/b.sql', '/a.sql']);
    expect(state().comparison.ignore.letterCase, isTrue);
    expect(state().comparison.hunks.single.leftStart, 1);
  });

  test('a merge succeeds only once every conflict is settled and saved', () {
    final files = MemoryFiles({'/l': 'a\nL\nc\n', '/r': 'a\nR\nc\n', '/base': 'a\nb\nc\n'});
    final app = container([fileRepositoryProvider.overrideWithValue(files)]);
    final provider = mergeProvider(MergeRequest('/l', '/r', '/base', '/out'));
    app.listen(provider, (_, _) {});
    final merge = app.read(provider.notifier);
    merge.save();
    expect(app.read(mergeSucceededProvider), isFalse);
    merge.resolve(0, Choice.remote);
    expect(app.read(provider).conflicts, isEmpty);
    merge.save();
    expect(files.texts['/out'], 'a\nR\nc\n');
    expect(app.read(mergeSucceededProvider), isTrue);
    expect(app.read(provider).dirty, isFalse);
  });

  test('a copy keeps the file it replaces, and a missing source is refused', () async {
    final folders = LoggedFolders([
      FolderNode('f', 'f', false, Status.different, const []),
      FolderNode('missing', 'missing', false, Status.rightOnly, const []),
    ]);
    final app = container([folderRepositoryProvider.overrideWithValue(folders)]);
    final provider = folderProvider(FolderRequest('/l', '/r'));
    app.listen(provider, (_, _) {});
    final controller = app.read(provider.notifier);
    expect(app.read(provider).nodes, isNull);
    await pumpEventQueue();
    final nodes = app.read(provider).nodes!;
    controller.select(nodes[0]);
    final job = controller.planCopy(toRight: true)!;
    expect(folders.log, isEmpty);
    controller.copy(job);
    expect(folders.log, ['copy /r/f /backup/f', 'copy /l/f /r/f']);
    await pumpEventQueue();
    controller.select(nodes[1]);
    expect(() => controller.planCopy(toRight: true), throwsA(isA<FileProblem>()));
  });

  test('tabs return to what is already open, and the last one leaves a blank', () {
    final app = container([]);
    final tabs = app.read(workspaceProvider.notifier);
    WorkspaceState now() => app.read(workspaceProvider);
    tabs.open('/a', '/b');
    tabs.add();
    expect((now().tabs.length, now().current), (3, 2));
    tabs.open('/a', '/b');
    expect((now().tabs.length, now().current), (3, 1));
    for (final tab in [...now().tabs]) {
      tabs.close(tab.id);
    }
    expect(now().tabs.single.target.left, isNull);
    expect(now().current, 0);
  });
}
