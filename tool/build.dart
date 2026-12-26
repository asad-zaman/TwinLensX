// Builds TwinLensX for one platform and leaves a file to hand out in dist/:
//   dart tool/build.dart macos | windows | linux | android | all
import 'dart:io';

const app = 'TwinLensX', binary = 'twinlens', id = 'com.royal.tiger.app.twinlensx';

class Problem implements Exception {
  Problem(this.message);
  final String message;
}

final slash = Platform.pathSeparator;

/// The Flutter that this Dart belongs to, or else the one the system finds.
final flutter = () {
  final own = '${File(Platform.resolvedExecutable).parent.parent.parent.parent.path}${slash}flutter${Platform.isWindows ? '.bat' : ''}';
  return File(own).existsSync() ? own : 'flutter';
}();
final root = File.fromUri(Platform.script).absolute.parent.parent.path;
final dist = '$root${slash}dist';
final version = () {
  final found = RegExp(r'^version:\s*([^\s+]+)', multiLine: true).firstMatch(File('$root/pubspec.yaml').readAsStringSync());
  return found?[1] ?? (throw Problem('pubspec.yaml has no version.'));
}();

/// Each platform: the systems it can be built on, and how. A build returns the files it made.
final platforms = <String, (Set<String>, Future<List<String>> Function())>{
  'macos': ({'macos'}, macos),
  'windows': ({'windows'}, windows),
  'linux': ({'linux'}, linux),
  'android': ({'macos', 'windows', 'linux'}, android),
};

Future<void> main(List<String> arguments) async {
  final here = Platform.operatingSystem;
  final able = [for (final MapEntry(:key, value: (on, _)) in platforms.entries) if (on.contains(here)) key];
  final wanted = arguments.length == 1 ? arguments.single.toLowerCase() : '';
  if (wanted != 'all' && !platforms.containsKey(wanted)) {
    stderr.writeln('Usage: dart tool/build.dart ${platforms.keys.join('|')}|all\nThis computer can build: ${able.join(', ')}');
    exit(64);
  }
  if (wanted != 'all' && !able.contains(wanted)) {
    stderr.writeln('Flutter builds for $wanted only on ${platforms[wanted]!.$1.join(' or ')}, and this is $here.\n'
        'Copy the project there and run the same command.');
    exit(1);
  }
  Directory(dist).createSync(recursive: true);
  final made = <String>[], failed = <String>[];
  for (final platform in wanted == 'all' ? able : [wanted]) {
    stdout.writeln('== $platform');
    try {
      made.addAll(await platforms[platform]!.$2());
    } on Problem catch (e) {
      stderr.writeln('$platform: ${e.message}');
      failed.add(platform);
    }
  }
  for (final path in made) {
    stdout.writeln('Made $path (${(File(path).lengthSync() / 1048576).toStringAsFixed(1)} MB)');
  }
  if (failed.isNotEmpty) exit(1);
}

/// Runs a command with its output on screen, and stops the build when it fails.
Future<void> run(String command, List<String> arguments) async {
  final int code;
  try {
    // On Windows flutter is a script, which only the shell can start.
    final process = await Process.start(command, arguments,
        workingDirectory: root, mode: ProcessStartMode.inheritStdio, runInShell: Platform.isWindows && command == flutter);
    code = await process.exitCode;
  } on ProcessException catch (e) {
    throw Problem('Could not start $command: ${e.message}');
  }
  if (code != 0) throw Problem('$command failed with code $code.');
}

Future<bool> has(String command) async =>
    (await Process.run(Platform.isWindows ? 'where' : 'which', [command])).exitCode == 0;

/// A folder to put a package together in, gone afterwards.
Future<T> staged<T>(Future<T> Function(String folder) work) async {
  final folder = Directory.systemTemp.createTempSync('twinlensx_build_');
  try {
    return await work(folder.path);
  } finally {
    folder.deleteSync(recursive: true);
  }
}

String output(String ending) {
  final path = '$dist$slash$app-$version-$ending';
  if (File(path).existsSync()) File(path).deleteSync();
  return path;
}

/// One disk image for each kind of Mac. An app for both would carry an Intel half, which any Intel
/// program, such as an old build of git, starts even on an Apple silicon Mac. macOS then warns about it.
Future<List<String>> macos() async {
  await run(flutter, ['build', 'macos', '--release']);
  final images = <String>[];
  for (final (machine, name) in [('arm64', 'apple-silicon'), ('x86_64', 'intel')]) {
    final image = output('macos-$name.dmg');
    await staged((folder) async {
      // The folder itself becomes the disk, which everyone has to be able to open.
      await run('chmod', ['755', folder]);
      // ditto keeps the links inside the app.
      final bundle = '$folder/$app.app', inside = '$bundle/Contents';
      await run('ditto', ['$root/build/macos/Build/Products/Release/$binary.app', bundle]);
      final frameworks = Directory('$inside/Frameworks').listSync().map((f) => f.path).toList();
      for (final file in Directory(inside).listSync(recursive: true, followLinks: false).whereType<File>()) {
        final has = await Process.run('lipo', ['-archs', file.path]);
        if (has.exitCode != 0) continue; // Not a program.
        if (!'${has.stdout}'.split(RegExp(r'\s+')).contains(machine)) {
          throw Problem('${file.path} was not built for $machine.');
        }
        if ('${has.stdout}'.trim() != machine) await run('lipo', [file.path, '-thin', machine, '-output', file.path]);
      }
      // Changing the programs broke their signatures. The app's own comes last, as it covers the others.
      for (final part in [...frameworks, bundle]) {
        await run('codesign', ['--force', '--sign', '-', '--preserve-metadata=entitlements', part]);
      }
      await run('codesign', ['--verify', '--deep', '--strict', bundle]);
      Link('$folder/Applications').createSync('/Applications');
      await run('hdiutil', ['create', '-quiet', '-volname', app, '-srcfolder', folder, '-fs', 'HFS+', '-format', 'UDZO', image]);
    });
    images.add(image);
  }
  return images;
}

Future<List<String>> android() async {
  await run(flutter, ['build', 'apk', '--release']);
  final package = output('android.apk');
  File('$root/build/app/outputs/flutter-apk/app-release.apk').copySync(package);
  return [package];
}

Future<List<String>> windows() async {
  await run(flutter, ['build', 'windows', '--release']);
  final release = ['x64', 'arm64']
      .map((a) => '$root\\build\\windows\\$a\\runner\\Release')
      .firstWhere((p) => File('$p\\$binary.exe').existsSync(), orElse: () => throw Problem('The built app was not found.'));
  // Computers without the Visual C++ runtime need these beside the program.
  final system = '${Platform.environment['SystemRoot'] ?? r'C:\Windows'}\\System32';
  for (final name in ['msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll']) {
    if (File('$system\\$name').existsSync()) File('$system\\$name').copySync('$release\\$name');
  }
  final compiler = [
    if (await has('iscc')) 'iscc',
    for (final v in ['ProgramFiles(x86)', 'ProgramFiles', 'LOCALAPPDATA'])
      if (Platform.environment[v] case final base?)
        for (final inside in ['Inno Setup 6', r'Programs\Inno Setup 6'])
          if (File('$base\\$inside\\ISCC.exe').existsSync()) '$base\\$inside\\ISCC.exe',
  ].firstOrNull;
  if (compiler == null) {
    stdout.writeln('Inno Setup 6 is not installed, so this makes a zip instead of a setup program.');
    final archive = output('windows.zip');
    // Named in full: git brings another tar, which cannot make a zip.
    await run('$system\\tar.exe', ['-a', '-c', '-f', archive, '-C', release, '.']);
    return [archive];
  }
  final setup = output('windows-setup.exe');
  await staged((folder) async {
    final script = File('$folder\\setup.iss')..writeAsStringSync(innoScript(release, setup));
    await run(compiler, ['/Qp', script.path]);
  });
  return [setup];
}

String innoScript(String release, String setup) {
  final name = setup.split(slash).last;
  return '''
[Setup]
AppId=$id
AppName=$app
AppVersion=$version
DefaultDirName={autopf}\\$app
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesInstallIn64BitMode=x64 arm64
SetupIconFile=$root\\windows\\runner\\resources\\app_icon.ico
UninstallDisplayIcon={app}\\$binary.exe
OutputDir=$dist
OutputBaseFilename=${name.substring(0, name.length - 4)}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern

[Tasks]
Name: desktopicon; Description: "Create a desktop shortcut"; Flags: unchecked

[Files]
Source: "$release\\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{autoprograms}\\$app"; Filename: "{app}\\$binary.exe"
Name: "{autodesktop}\\$app"; Filename: "{app}\\$binary.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\\$binary.exe"; Description: "Open $app"; Flags: nowait postinstall skipifsilent
''';
}

Future<List<String>> linux() async {
  await run(flutter, ['build', 'linux', '--release']);
  final (machine, bundle) = [for (final a in ['x64', 'arm64']) (a, '$root/build/linux/$a/release/bundle')]
      .firstWhere((e) => File('${e.$2}/$binary').existsSync(), orElse: () => throw Problem('The built app was not found.'));
  final archive = output('linux-$machine.tar.gz');
  await run('tar', ['-czf', archive, '-C', bundle, '--transform', 's,^\\.,$app,', '.']);
  if (!await has('dpkg-deb')) return [archive];

  final package = output('linux-$machine.deb'), lower = app.toLowerCase();
  await staged((folder) async {
    // The folder itself becomes "/", which everyone has to be able to read.
    await run('chmod', ['755', folder]);
    for (final inside in ['DEBIAN', 'opt', 'usr/bin', 'usr/share/applications', 'usr/share/icons/hicolor/256x256/apps']) {
      Directory('$folder/$inside').createSync(recursive: true);
    }
    await run('cp', ['-R', bundle, '$folder/opt/$lower']);
    Link('$folder/usr/bin/$lower').createSync('/opt/$lower/$binary');
    File('$root/macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_256.png')
        .copySync('$folder/usr/share/icons/hicolor/256x256/apps/$lower.png');
    File('$folder/usr/share/applications/$id.desktop').writeAsStringSync('''
[Desktop Entry]
Type=Application
Name=$app
Comment=Compare and merge files and folders
Exec=/opt/$lower/$binary
Icon=$lower
Categories=Development;
''');
    File('$folder/DEBIAN/control').writeAsStringSync('''
Package: $lower
Version: $version
Architecture: ${machine == 'x64' ? 'amd64' : 'arm64'}
Maintainer: $app
Depends: libgtk-3-0 | libgtk-3-0t64
Section: devel
Priority: optional
Description: Compare and merge files and folders
''');
    await run('dpkg-deb', ['--root-owner-group', '--build', folder, package]);
  });
  return [package, archive];
}
