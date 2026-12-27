import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A widget's tap is taken by `MainActivity`, never left to Flutter.
///
/// The tap opens `cupola://open?to=…`, which no filter of the manifest declares
/// so that nothing else on the phone can open it. Since 3.50 Flutter drops such
/// a link in a release build, unless the app itself is what first started the
/// activity: opened from its icon, a tap brought the app forward and nothing
/// more (1.4.0). Debug and profile builds skip the check, so no journey and no
/// run from an IDE can see it come back.
/// `test/e2e/testlab/android_release.py` drives the real thing.
void main() {
  const folder = 'android/app/src/main/kotlin/com/matthwlabs/cupola';
  final activity = File('$folder/MainActivity.kt')
      .readAsStringSync()
      .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
      .replaceAll(RegExp(r'//.*'), '');

  String body(String signature) {
    final start = activity.indexOf(signature);
    expect(start, isNot(-1), reason: '$signature is gone from MainActivity');
    final next = activity.indexOf('override fun', start + signature.length);
    return activity.substring(start, next == -1 ? null : next);
  }

  test('a tap that starts the app names its first page', () {
    expect(
      body('override fun getInitialRoute()'),
      contains('OutsideLink.isTap(intent.data)'),
    );
  });

  test('a tap with the app open is pushed, and only once', () {
    final onNewIntent = body('override fun onNewIntent(intent: Intent)');
    expect(onNewIntent, contains('OutsideLink.isTap(intent.data)'));
    expect(onNewIntent, contains('pushRouteInformation'));
    // Flutter is handed the intent without the link, or a debug build would
    // open the page twice.
    expect(onNewIntent, contains('setData(null)'));
  });

  test('no filter opens the link to the rest of the phone', () {
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    expect(manifest, isNot(contains('android:host="open"')));
  });
}
