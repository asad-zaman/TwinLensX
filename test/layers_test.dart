import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// What the files of each layer may import. Everything points inwards, to the domain.
const allowed = {
  'domain': ['domain', 'dart:'],
  'application': ['application', 'domain', 'dart:', 'package:riverpod/'],
  'data': ['data', 'domain', 'dart:', 'package:flutter/services.dart'],
  'presentation': ['presentation', 'application', 'domain', 'dart:', 'package:flutter/', 'package:material_ui/', 'package:flutter_riverpod/'],
};

void main() {
  for (final MapEntry(key: layer, value: may) in allowed.entries) {
    test('the $layer layer imports only what it may', () {
      final files = Directory('lib/$layer').listSync(recursive: true).whereType<File>().toList();
      expect(files, isNotEmpty);
      for (final file in files) {
        for (final m in RegExp(r"^(?:import|export) '([^']+)'", multiLine: true).allMatches(file.readAsStringSync())) {
          final target = m[1]!;
          final path = Uri.file('/${file.path}').resolve(target).path;
          final goes = target.contains(':') ? target : path.split('/')[2];
          expect(may.any((a) => a.contains(':') ? goes.startsWith(a) : goes == a), isTrue,
              reason: '${file.path} imports $target');
          // Files, processes and channels belong to the data layer. One file asks for the system's name.
          if (layer != 'data' && !file.path.endsWith('shared/platform.dart')) {
            expect(target, isNot('dart:io'), reason: file.path);
          }
        }
      }
    });
  }
}
