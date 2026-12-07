import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Holds the tests on `material_ui`'s `Tooltip` to `find.byUiTooltip`.
///
/// `flutter_test`'s `find.byTooltip` matches the SDK's `Tooltip` class, which
/// the app no longer draws, so a call to it passes or fails for the wrong
/// reason. This keeps every test on the finder that matches the class the app
/// draws (`test/test_helpers/tooltip_finders.dart`).
void main() {
  test('no test calls find.byTooltip, which matches the SDK Tooltip', () {
    final offenders = <String>[];
    final call = RegExp(r'find\.byTooltip\(');
    for (final root in ['test', 'integration_test']) {
      for (final entity in Directory(root).listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final lines = entity.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          if (call.hasMatch(lines[i])) {
            offenders.add('${entity.path}:${i + 1}');
          }
        }
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'use find.byUiTooltip (test/test_helpers/tooltip_finders.dart) '
          'instead of find.byTooltip',
    );
  });
}
