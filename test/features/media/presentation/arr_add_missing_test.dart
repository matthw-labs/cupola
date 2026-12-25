/// The sheet of an \*arr with nothing to file under: what is true, the way to
/// the \*arr's own page that fixes it, and a fresh read on the way back.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/platform/browser_opener.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/features/media/presentation/arr_add_missing.dart';

import '../../../test_helpers/profiles/profiles.dart';

class _Browser implements BrowserOpener {
  _Browser({this.opens = true});

  final bool opens;
  final opened = <Uri>[];

  @override
  Future<bool> open(Uri url) async {
    opened.add(url);
    return opens;
  }

  @override
  Future<void> close() async {}
}

Future<ProfileHarness> _pump(
  WidgetTester tester,
  _Browser browser, {
  String missing = 'root folder',
  VoidCallback? onReturn,
}) async {
  final harness = await ProfileHarness.start(
    Profiles.p1,
    overrides: [browserOpenerProvider.overrideWithValue(browser)],
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: harness.container(),
      child: MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(
          body: ArrAddMissing(
            missing: missing,
            name: 'Radarr',
            connectionId: WorldIds.radarr,
            onReturn: onReturn ?? () {},
          ),
        ),
      ),
    ),
  );
  await harness.settle(tester);
  return harness;
}

void main() {
  testWidgets('says what is missing and opens the page that adds it', (
    tester,
  ) async {
    final browser = _Browser();
    final harness = await _pump(tester, browser);

    expect(find.text('Radarr has no root folder yet.'), findsOneWidget);
    expect(find.text('Add one in Radarr, then come back.'), findsOneWidget);
    await tester.tap(find.text('Open in Radarr'));
    await harness.settle(tester);

    expect(browser.opened.single.path, endsWith('/settings/mediamanagement'));
    await harness.unmount(tester);
  });

  testWidgets('a missing profile opens the profiles', (tester) async {
    final browser = _Browser();
    final harness = await _pump(tester, browser, missing: 'quality profile');

    await tester.tap(find.text('Open in Radarr'));
    await harness.settle(tester);

    expect(browser.opened.single.path, endsWith('/settings/profiles'));
    await harness.unmount(tester);
  });

  testWidgets('a browser that did not open is said', (tester) async {
    final harness = await _pump(tester, _Browser(opens: false));

    await tester.tap(find.text('Open in Radarr'));
    await tester.pump();

    expect(find.text('Could not open Radarr'), findsOneWidget);
    await harness.unmount(tester);
  });

  testWidgets('back in front, the arr is asked again', (tester) async {
    var asked = 0;
    final harness = await _pump(tester, _Browser(), onReturn: () => asked++);
    final binding = tester.binding;
    for (final state in const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
    ]) {
      binding.handleAppLifecycleStateChanged(state);
    }
    expect(asked, 0);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(asked, 1);
    await harness.unmount(tester);
  });
}
