@Tags(['e2e'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:cupola/core/router.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/main.dart' as cupola;

import 'testlab_journey_harness.dart';
import '../../test/test_helpers/testlab_host.dart';

/// The app's interactive release search, with the real Prowlarr-synced
/// indexer: the sheet shows the catalogue and the reason a row is rejected.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'the movie page searches through Prowlarr and shows the rejection reasons',
    (tester) async {
      binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
      final id = await _movieId();
      final lab = Lab.load();
      final container = ProviderContainer(
        overrides: await labAppOverrides(
          (settings) => settings
              .copyWithService(
                ServiceKey.radarr,
                url: LabEndpoints.appUrlOf(ServiceKey.radarr),
                apiKey: lab.arrKeys[ServiceKey.radarr] ?? '',
              )
              .copyWithCredentials(
                ServiceKey.qbittorrent,
                url: LabEndpoints.appUrlOf(ServiceKey.qbittorrent),
                username: lab.credentials.require(
                  'CUPOLA_TESTLAB_QBITTORRENT_USERNAME',
                ),
                password: lab.credentials.require(
                  'CUPOLA_TESTLAB_QBITTORRENT_PASSWORD',
                ),
              ),
        ),
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const cupola.CupolaApp(),
        ),
      );
      await _pumpFor(tester, const Duration(seconds: 2));
      container.read(routerProvider).go(ServiceRoutes.radarrMovie(id));
      await _pumpFor(tester, const Duration(seconds: 2));

      await _waitFor(
        tester,
        find.textContaining('Big Buck Bunny'),
        timeout: const Duration(seconds: 90),
      );
      final search = find.text('Choose a release');
      await tester.scrollUntilVisible(
        search,
        320,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 30,
      );
      await _waitFor(tester, search);
      // In the middle of the page: at its edge the row sits under the app's
      // bottom bar, which would take the tap.
      await Scrollable.ensureVisible(tester.element(search), alignment: 0.5);
      await _pumpFor(tester, const Duration(milliseconds: 500));
      await tester.tap(search);
      await _waitFor(tester, find.text('Releases'));

      await _waitFor(
        tester,
        find.textContaining('24 releases'),
        timeout: const Duration(minutes: 2),
      );

      // A refused row draws Radarr's reason itself. The sentence the row
      // speaks holds both the verdict and the reason, so it is what proves
      // that the two arrived together.
      final semantics = tester.ensureSemantics();
      await _pumpFor(tester, const Duration(milliseconds: 500));
      expect(find.bySemanticsLabel(RegExp(r'Rejected: \S')), findsWidgets);
      semantics.dispose();
    },
    timeout: const Timeout(Duration(minutes: 10)),
  );
}

Future<int> _movieId() async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(
      Uri.parse('http://$labHost:7878/api/v3/movie?tmdbId=10378'),
    );
    request.headers.set(
      'X-Api-Key',
      Lab.load().arrKeys[ServiceKey.radarr] ?? '',
    );
    final response = await request.close();
    final body = await response.transform(utf8.decoder).join();
    final value = jsonDecode(body) as List;
    return (value.first as Map)['id'] as int;
  } finally {
    client.close(force: true);
  }
}

Future<void> _pumpFor(WidgetTester tester, Duration duration) async {
  final end = DateTime.now().add(duration);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 100));
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

Future<void> _waitFor(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 60),
}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    if (finder.evaluate().isNotEmpty) return;
    await tester.pump(const Duration(milliseconds: 200));
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
  fail('Timed out waiting for $finder');
}
