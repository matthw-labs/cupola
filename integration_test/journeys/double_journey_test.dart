/// Two Radarr and two Sonarr on a phone, by the hand of somebody who must never
/// take one for the other.
///
/// The house is `double` (`test/e2e/testlab/double.py`):
///
/// ~~~bash
/// python3 test/e2e/testlab/testlab.py --house double journeys
/// ~~~
///
/// The e2e test of the house holds what each client reads and writes. These
/// hold what a person sees and taps: that every row says which server it is of,
/// that the pill in a service's header moves its pages to the other one, and
/// that what is added to or removed from one is on that one alone. Each reads
/// the two servers afterwards, straight.
@Tags(['e2e'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/router.dart';
import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';
import 'package:cupola/main.dart' as cupola;

import '../../test/test_helpers/testlab_host.dart';
import 'testlab_journey_harness.dart';

const _connections = [
  ('radarr', ServiceKey.radarr, '', 7878, 'RADARR'),
  ('radarr-4k00001', ServiceKey.radarr, '4K', 7879, 'RADARR_4K'),
  ('sonarr', ServiceKey.sonarr, '', 8989, 'SONARR'),
  ('sonarr-anime01', ServiceKey.sonarr, 'Anime', 8990, 'SONARR_ANIME'),
  ('sabnzbd', ServiceKey.sabnzbd, '', 8080, 'SABNZBD'),
  ('plex', ServiceKey.plex, '', 32400, 'PLEX'),
];

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('what needs a hand says which server it is on', (tester) async {
    final app = await _Double.open(tester);
    await app.go('/activity');
    await app.surface.seePart('Pulp Fiction needs a manual import');
    await app.surface.see('Radarr 1');
    await app.reach('Sonarr Anime');
    // One SABnzbd and four arrs: a download is one row.
    await app.go('/activity/downloads');
    for (final title in ['Dune', 'Firefly', 'Samurai Champloo']) {
      await app.reach(title);
    }
    expect(find.textContaining('Dune'), findsAtLeast(1));
    expect(app.surface.draws('SABnzbd'), isFalse);
  });

  testWidgets('the pill moves the library to the other server', (tester) async {
    final app = await _Double.open(tester);
    await app.go('/stack/radarr/library');
    await app.surface.see('Fight Club');
    expect(app.surface.draws('Blade Runner 2049'), isFalse);
    await app.tap(find.text('Radarr 1'));
    await app.tap(find.textContaining('4K'), last: true);
    await app.surface.see('Blade Runner 2049');
    await app.surface.unsee('Fight Club');
    // Number 1 here is Dune, and there it was Fight Club.
    await app.tap(find.text('Dune'));
    await app.surface.seePart('On your server');
    expect(app.surface.drawsPart('Fight Club'), isFalse);
  });

  testWidgets('a movie goes in the projector\'s collection alone', (
    tester,
  ) async {
    final app = await _Double.open(tester);
    await app.go('/media/movie/329865');
    await app.surface.seePart('In Radarr 1');
    await app.reach('Add to Radarr');
    await app.tap(find.textContaining('Add to Radarr'), last: true);
    await app.surface.see('2160p for the projector');
    await app.surface.see('/media/movies-4k');
    expect(app.surface.draws('1080p for the television'), isFalse);
    await app.tap(find.text('Add and search'));
    final added = await app.until(
      () async => (await app.movies(7879)).where((one) => one.$1 == 329865),
      (found) => found.isNotEmpty,
    );
    expect(added.single.$2, isTrue, reason: 'followed there');
    expect(
      (await app.movies(7878)).singleWhere((one) => one.$1 == 329865).$2,
      isFalse,
      reason: 'and here still not',
    );
  });

  testWidgets('a movie leaves one server, and its file with it', (
    tester,
  ) async {
    final app = await _Double.open(tester);
    await app.go('/media/movie/603');
    await app.surface.seePart('Play on Plex');
    // Plex has it in both of its libraries.
    await app.surface.seePart('1080p and 2160p');
    await app.tap(find.text('Manage'));
    await app.reach('Remove');
    await app.tap(find.textContaining('Remove'), last: true);
    await app.tap(find.textContaining('4K'), last: true);
    await app.surface.seePart('Radarr 1 keeps its copy');
    await app.tap(find.textContaining('Also delete'));
    await app.tap(find.textContaining('Remove and delete'));
    await app.until(
      () async => (await app.movies(7879)).any((one) => one.$1 == 603),
      (there) => !there,
    );
    final here = (await app.movies(7878)).singleWhere((one) => one.$1 == 603);
    expect(here.$3, isTrue, reason: 'the other copy has its file');
  });
}

class _Double {
  _Double._(this.tester, this.container, this.keys)
    : surface = LabSurface(tester);

  static Future<_Double> open(WidgetTester tester) async {
    final lab = LabCredentials.load();
    var settings = const SettingsModel();
    final keys = <int, String>{};
    for (final (id, service, label, port, name) in _connections) {
      keys[port] = lab.require('CUPOLA_TESTLAB_${name}_API_KEY');
      settings = settings.copyWithInstance(
        ServiceInstance(
          id: id,
          service: service,
          label: label,
          url: 'http://$labHost:$port',
          credential: keys[port]!,
        ),
      );
    }
    final container = ProviderContainer(
      overrides: await labAppOverrides((_) => settings),
    );
    addTearDown(container.dispose);
    final app = _Double._(tester, container, keys);
    // Just started, an arr knows nothing of its queue for up to a minute.
    for (final (port, rows) in [(7878, 2), (7879, 1), (8989, 1), (8990, 2)]) {
      await app.until(
        () async => ((await app.ask(port, 'queue')) as Map)['totalRecords'],
        (total) => (total as int) >= rows,
      );
    }
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const cupola.CupolaApp(),
      ),
    );
    addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
    await settle(tester, const Duration(seconds: 2));
    return app;
  }

  final WidgetTester tester;
  final ProviderContainer container;
  final LabSurface surface;

  /// The keys of the lab, by port.
  final Map<int, String> keys;

  Future<void> go(String location) async {
    container.read(routerProvider).go(location);
    await settle(tester, const Duration(milliseconds: 700));
  }

  /// Taps the first of [all], or the [last], once one is drawn, bringing it on
  /// screen first.
  Future<void> tap(Finder all, {bool last = false}) async {
    await surface.waitFor(
      all,
      reason:
          'nothing to tap for ${all.describeMatch(Plurality.zero)}; '
          'the surface drew: ${surface.texts().join(' | ')}',
    );
    final what = last ? all.last : all.first;
    await tester.ensureVisible(what);
    await settle(tester, const Duration(milliseconds: 400));
    await tester.tap(what, warnIfMissed: false);
    await settle(tester, const Duration(milliseconds: 900));
  }

  /// Goes down the page until it draws a line that holds [line].
  Future<void> reach(String line) async {
    for (var i = 0; i < 12; i++) {
      if (surface.drawsPart(line)) return;
      await tester.drag(
        find.byType(Scrollable).last,
        const Offset(0, -300),
        warnIfMissed: false,
      );
      await settle(tester, const Duration(milliseconds: 600));
    }
    fail('no "$line"; the surface drew: ${surface.texts().join(' | ')}');
  }

  Future<T> until<T>(
    Future<T> Function() read,
    bool Function(T value) ready,
  ) async {
    final end = DateTime.now().add(const Duration(minutes: 2));
    while (true) {
      final value = await read();
      if (ready(value)) return value;
      if (DateTime.now().isAfter(end)) {
        fail(
          'never ready: $value; the surface drew: '
          '${surface.texts().join(' | ')}',
        );
      }
      await settle(tester, const Duration(seconds: 1));
    }
  }

  /// The movies of the Radarr at [port]: TMDB id, followed, with a file.
  Future<List<(int, bool, bool)>> movies(int port) async => [
    for (final movie in (await ask(port, 'movie')) as List)
      (
        movie['tmdbId'] as int,
        movie['monitored'] as bool,
        movie['hasFile'] as bool,
      ),
  ];

  /// What the arr at [port] answers, asked past the app.
  Future<dynamic> ask(int port, String path) async {
    final client = HttpClient();
    try {
      final request = await client.getUrl(
        Uri.parse('http://$labHost:$port/api/v3/$path'),
      );
      request.headers.set('X-Api-Key', keys[port]!);
      final response = await request.close();
      return jsonDecode(await utf8.decodeStream(response));
    } finally {
      client.close(force: true);
    }
  }
}
