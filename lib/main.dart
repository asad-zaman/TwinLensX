import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

import 'application/merge_controller.dart';
import 'application/services.dart';
import 'application/workspace.dart';
import 'data/disk_files.dart';
import 'data/disk_folders.dart';
import 'data/file_settings.dart';
import 'data/platform_services.dart';
import 'presentation/shell/app.dart';

const usage = '''
Usage:
  twinlens                               choose two files or folders
  twinlens LEFT RIGHT                    compare two files or folders
  twinlens --merge LOCAL REMOTE BASE OUT three-way merge''';

/// Null when the arguments make no sense.
Launch? readArguments(List<String> arguments) =>
    switch (arguments.where((a) => !a.startsWith('-psn_')).toList()) {
      [] => const Launch(),
      ['--merge', final local, final remote, final base, final output] =>
        Launch(merge: MergeRequest(local, remote, base, output)),
      ['--merge', ...] => null,
      [final left, final right] => Launch(target: Target(left, right)),
      _ => null,
    };

/// Joins the layers: which real thing stands behind each interface the app uses.
/// Settings are kept in [home]; choosing files starts in [files], or there as well.
List<Override> realServices(Launch launch, {required String home, String? files, String? reports, String? backups, bool? hasPicker}) => [
      launchProvider.overrideWithValue(launch),
      fileRepositoryProvider.overrideWithValue(DiskFiles(reports: reports ?? DiskFiles.usualReportFolder(home))),
      folderRepositoryProvider.overrideWithValue(DiskFolders(backups: backups ?? '$home/.twinlens_backup')),
      settingsRepositoryProvider.overrideWithValue(FileSettings(home)),
      systemServicesProvider.overrideWithValue(PlatformServices(home: files ?? home, hasPicker: hasPicker)),
    ];

void main(List<String> arguments) {
  final launch = readArguments(arguments);
  if (launch == null) {
    stderr.writeln(usage);
    exit(2);
  }
  // Android has no home folder: settings go to the app's own folder, files are in shared storage.
  const shared = '/storage/emulated/0';
  final android = Platform.isAndroid;
  final home = android
      ? Directory.systemTemp.parent.path
      : Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? '.';
  runApp(ProviderScope(
      // What failed once is reported, not quietly tried again.
      retry: (_, _) => null,
      overrides: realServices(launch,
          home: home,
          files: android ? shared : null,
          reports: android ? '$shared/Download' : null,
          backups: android ? '$shared/.twinlens_backup' : null),
      child: const TwinlensApp()));
}
