import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// **Dates and clock times are written in one file.**
///
/// The phone's clock and day order reach the screens through
/// `lib/core/utils/date_format.dart` alone (`AppFormats`). A screen that built
/// its own `DateFormat`, or a clock pattern such as `HH:mm`, would ignore the
/// phone's settings and print a second convention beside the first. This test
/// fails on any such literal outside that file, and on any `intl` import
/// outside it.
void main() {
  final lib = Directory('lib');
  final ownFile = File('lib/core/utils/date_format.dart').absolute.path;

  final clockOrIntl = RegExp(
    r"DateFormat\b|package:intl/|'HH:mm'|'H:mm'|'hh:mm'|'h:mm'|'jm'|'Hm'|'jms'"
    r'|"HH:mm"|"H:mm"|"hh:mm"|"h:mm"|"jm"|"Hm"',
  );

  test('only date_format.dart formats a date or a clock with intl', () {
    final offenders = <String>[];
    for (final entity in lib.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (entity.absolute.path == ownFile) continue;
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (clockOrIntl.hasMatch(lines[i])) {
          offenders.add('${entity.path}:${i + 1}: ${lines[i].trim()}');
        }
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'Format dates and clock times through date_format.dart, which '
          'follows the phone (AppFormats). Found outside it:\n'
          '${offenders.join('\n')}',
    );
  });

  test('the guard finds what it names (it is not vacuous)', () {
    expect(clockOrIntl.hasMatch("DateFormat('MMMd', 'en_US')"), isTrue);
    expect(clockOrIntl.hasMatch("import 'package:intl/intl.dart';"), isTrue);
    expect(clockOrIntl.hasMatch("'HH:mm'"), isTrue);
    expect(clockOrIntl.hasMatch("'21:00'"), isFalse);
  });
}
