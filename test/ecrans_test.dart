import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'commun/ecrans.dart';

/// Valeurs qui doivent venir du thème (les PDF ont leurs propres styles).
final _hardCoded = RegExp(
  r'Color\(0x|\bColors\.(?!transparent)|\bIcons\.|\bfontSize:'
  r'|Radius\.circular\(\d',
);

void main() {
  test('Aucune valeur visuelle en dur dans les écrans', () {
    final found = <String>[];
    for (final dir in ['lib/app', 'lib/modules']) {
      for (final file in Directory(dir).listSync(recursive: true)) {
        if (file is! File || !file.path.endsWith('.dart')) continue;
        final source = file.readAsStringSync();
        if (source.contains('package:pdf/')) continue;
        for (final (i, line) in source.split('\n').indexed) {
          if (_hardCoded.hasMatch(line)) {
            found.add('${file.path}:${i + 1} ${line.trim()}');
          }
        }
      }
    }
    expect(found, isEmpty, reason: 'Voir DESIGN.md');
  });

  testScreens(375);
}
