import 'dart:io';

import 'package:flutter/services.dart';

import '../domain/repositories.dart';
import 'git_process.dart';

/// Leads to the Swift side of the Mac app.
const platformChannel = MethodChannel('twinlens/picker');

class PlatformServices implements SystemServices {
  PlatformServices({required this.home, bool? hasPicker}) : hasPicker = hasPicker ?? Platform.isMacOS;

  @override
  final String home;

  /// The Windows and Linux dialogs take either files or folders, not both.
  @override
  final bool hasPicker;

  @override
  Future<String?> pick(String? start) => platformChannel.invokeMethod<String>('pick', start);

  @override
  Future<void> openFile(String path) async {
    if (Platform.isAndroid) return; // It has no command for that.
    await Process.run(Platform.isMacOS ? 'open' : Platform.isWindows ? 'explorer' : 'xdg-open', [path]);
  }

  @override
  void dragWindow() => platformChannel.invokeMethod('drag');

  @override
  void zoomWindow() => platformChannel.invokeMethod('zoom');

  @override
  void listen({required void Function(List<String> paths, double x) onDrop, required void Function(bool on) onFullScreen}) =>
      platformChannel.setMethodCallHandler((call) async {
        if (call.method == 'fullScreen') onFullScreen(call.arguments as bool);
        if (call.method != 'drop') return;
        final data = call.arguments as Map;
        final paths = (data['paths'] as List).cast<String>();
        if (paths.isNotEmpty) onDrop(paths, (data['x'] as num).toDouble());
      });

  @override
  void stopListening() => platformChannel.setMethodCallHandler(null);

  @override
  void quit(int code) => exit(code);

  @override
  (String, String)? gitSideNames() => findGitSideNames();
}
