import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The app draws with `package:material_ui` and `package:cupertino_ui`, never
/// with the SDK's deprecated `material.dart` and `cupertino.dart`. They are
/// separate copies with a `Theme` of their own: one widget built from the old
/// library would not see the app's theme, and would draw in the defaults.
void main() {
  test('no Dart file imports the SDK material or cupertino library', () {
    final old = RegExp(
      r"^import 'package:flutter/(material|cupertino)\.dart'",
      multiLine: true,
    );
    final offenders = <String>[
      for (final root in const ['lib', 'test', 'integration_test', 'tool'])
        if (Directory(root).existsSync())
          for (final file in Directory(root).listSync(recursive: true))
            if (file is File &&
                file.path.endsWith('.dart') &&
                old.hasMatch(file.readAsStringSync()))
              file.path,
    ];
    expect(
      offenders,
      isEmpty,
      reason:
          'Import package:material_ui/material_ui.dart or '
          'package:cupertino_ui/cupertino_ui.dart instead.',
    );
  });
}
