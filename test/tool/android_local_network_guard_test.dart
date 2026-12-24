import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Android 17 puts the local network behind a permission, and **an app that
/// declares it has to ask for it, whatever it targets.**
///
/// An app that targets less than 37 is given `ACCESS_LOCAL_NETWORK` along with
/// `INTERNET`, but only while its manifest does not declare it. 1.4.0 declared
/// it "for later" and asked only from target 37 up: on Android 17 it started
/// denied, never asked, and every server at home read `Nothing answered at this
/// address` (issue 21). So the declaration and the question go together, and
/// the question never depends on the target.
void main() {
  final manifest = File(
    'android/app/src/main/AndroidManifest.xml',
  ).readAsStringSync();
  final activity = File(
    'android/app/src/main/kotlin/com/matthwlabs/cupola/MainActivity.kt',
  ).readAsStringSync();

  // What the compiler reads: the reasons in the comments may name anything.
  final code = activity
      .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
      .replaceAll(RegExp(r'//.*'), '');

  test('the manifest declares the permission', () {
    expect(
      manifest,
      contains(
        '<uses-permission android:name="android.permission.ACCESS_LOCAL_NETWORK"/>',
      ),
      reason:
          'Without it Android 17 lets a target 36 build through on its own, '
          'and shuts a target 37 one out for good: a permission that is not '
          'declared cannot be asked for.',
    );
  });

  test('the app asks for what it declares', () {
    expect(
      code,
      matches(
        RegExp(r'requestPermissions\(\s*arrayOf\(ACCESS_LOCAL_NETWORK\)'),
      ),
    );
  });

  test('whether to ask never depends on the target', () {
    expect(
      code,
      isNot(contains('targetSdkVersion')),
      reason:
          'A declared permission starts denied at any target. Read the '
          'permission (checkSelfPermission), not the target.',
    );
  });
}
