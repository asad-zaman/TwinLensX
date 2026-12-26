import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The one place where the screens ask what system they run on.
final onMac = Platform.isMacOS;
final codeFont = Platform.isMacOS ? 'Menlo' : Platform.isWindows ? 'Consolas' : 'monospace';

/// ⌘ on a Mac, Ctrl elsewhere.
SingleActivator command(LogicalKeyboardKey key, {bool alt = false, bool shift = false}) =>
    SingleActivator(key, meta: onMac, control: !onMac, alt: alt, shift: shift);
