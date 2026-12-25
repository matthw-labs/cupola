/// A library nobody ever cleaned, on a phone: five thousand movies, eight
/// hundred series and a queue without end, as the app draws them.
///
/// The house is `hoard` (`test/e2e/testlab/hoard.py`):
///
/// ~~~bash
/// python3 test/e2e/testlab/testlab.py --house hoard journeys
/// ~~~
///
/// The e2e test of the house holds what each client reads. These hold what a
/// person sees: that every tab draws the house and not an error, that a title is
/// found by a part of it in its own script, that a list of thousands opens, and
/// that what needs a hand is said once and with one number everywhere. A name
/// that does not fit fails them too: a surface that overflows throws.
@Tags(['e2e'])
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/router.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/features/movies/data/radarr_service.dart';
import 'package:cupola/features/series/data/sonarr_service.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';
import 'package:cupola/main.dart' as cupola;

import '../../test/test_helpers/testlab_host.dart';
import 'testlab_journey_harness.dart';

/// What each tab must draw, by a line only its answer can have put there.
const _drawn = <ServiceKey, Map<ServiceTab, String>>{
  ServiceKey.radarr: {
    ServiceTab.overview: '12 imports failed',
    ServiceTab.library: '1917.2',
    ServiceTab.calendar: 'Nothing until',
    ServiceTab.queue: 'x265-HOARD',
    ServiceTab.wanted: 'Missing',
    ServiceTab.history: 'Today',
  },
  ServiceKey.sonarr: {
    ServiceTab.overview: '12 imports failed',
    ServiceTab.library: '1917.2',
    ServiceTab.calendar: 'Tonight with Somebody',
    ServiceTab.queue: 'x265-HOARD',
    ServiceTab.wanted: ' episodes',
    ServiceTab.history: 'Today',
  },
  ServiceKey.qbittorrent: {
    ServiceTab.overview: '454 torrents',
    ServiceTab.queue: 'Waiting',
    ServiceTab.rss: 'No RSS feeds',
    ServiceTab.session: 'Torrent queueing',
  },
};

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  for (final MapEntry(key: service, value: tabs) in _drawn.entries) {
    testWidgets('${service.title}: every tab draws the house', (tester) async {
      final app = await _Hoard.open(tester);
      expect(tabs.keys, unorderedEquals(tabsFor(service)!));
      for (final MapEntry(key: tab, value: line) in tabs.entries) {
        await app.timed('${service.name} ${tab.segment}', () async {
          await app.go('${ServiceRoutes.forService(service)}/${tab.segment}');
          await app.surface.seePart(line);
        });
        for (final wrong in ['Could not', "didn't answer", 'with an error']) {
          expect(
            app.surface.drawsPart(wrong),
            isFalse,
            reason: '${tab.segment}: ${app.surface.texts().join(' | ')}',
          );
        }
      }
    });
  }

  testWidgets('a title is found by a part of it, in its own script', (
    tester,
  ) async {
    final app = await _Hoard.open(tester);
    await app.go('${ServiceRoutes.forService(ServiceKey.radarr)}/library');
    await app.surface.see('1917.2');
    for (final (part, title) in const [
      ('図書館', '名もなき図書館'),
      ('donaudampf', 'Donaudampf'),
      ('الليمون', 'الليمون'),
      ('family night', 'Family Night'),
    ]) {
      await tester.enterText(find.byType(TextField).first, part);
      await app.surface.seePart(title);
      await app.surface.unsee('1917.2');
    }
  });

  testWidgets('a season of 1,150 episodes opens', (tester) async {
    final app = await _Hoard.open(tester);
    final endless =
        (await app.container.read(sonarrServiceProvider).getSeries())
            .singleWhere((one) => one.title == '終わらない航海');
    await app.timed('the endless series', () async {
      await app.go(ServiceRoutes.sonarrSeries(endless.id));
      await app.surface.seePart('終わらない航海');
    });
    await app.reach('Part 1');
  });

  testWidgets('what needs a hand is the same number everywhere', (
    tester,
  ) async {
    final app = await _Hoard.open(tester);
    await app.go('/activity');
    await app.surface.see('Review 12');
    expect(find.text('Review 12'), findsNWidgets(2));
    expect(app.surface.drawsPart('delay'), isFalse);
  });
}

class _Hoard {
  _Hoard._(this.tester, this.container) : surface = LabSurface(tester);

  static Future<_Hoard> open(WidgetTester tester) async {
    final lab = LabCredentials.load();
    var settings = const SettingsModel();
    for (final service in _drawn.keys) {
      final name = 'CUPOLA_TESTLAB_${service.name.toUpperCase()}';
      settings = settings.copyWithInstance(
        ServiceInstance(
          id: ServiceInstance.primaryIdFor(service),
          service: service,
          url: 'http://$labHost:${service.defaultPort}',
          username: lab.optional('${name}_USERNAME') ?? '',
          credential:
              lab.optional('${name}_API_KEY') ??
              lab.require('${name}_PASSWORD'),
        ),
      );
    }
    final container = ProviderContainer(
      overrides: await labAppOverrides((_) => settings),
    );
    addTearDown(container.dispose);
    // Just started, an arr knows only what it held back: it asks its client for
    // the rest in the first minute.
    for (final read in [
      container.read(radarrServiceProvider).getQueuePage,
      container.read(sonarrServiceProvider).getQueuePage,
    ]) {
      final end = DateTime.now().add(const Duration(minutes: 2));
      while ((await read()).recordMaps
              .where((row) => row['status'] == 'completed')
              .length <
          12) {
        if (DateTime.now().isAfter(end)) fail('a queue was never read');
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    }
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const cupola.CupolaApp(),
      ),
    );
    addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
    await settle(tester, const Duration(seconds: 2));
    return _Hoard._(tester, container);
  }

  final WidgetTester tester;
  final ProviderContainer container;
  final LabSurface surface;

  /// Goes down the page until it draws [line].
  Future<void> reach(String line) async {
    for (var i = 0; i < 12; i++) {
      if (surface.drawsPart(line)) return;
      await tester.drag(
        find.byType(Scrollable).last,
        const Offset(0, -350),
        warnIfMissed: false,
      );
      await settle(tester, const Duration(milliseconds: 700));
    }
    fail('no "$line"; the surface drew: ${surface.texts().join(' | ')}');
  }

  Future<void> go(String location) async {
    container.read(routerProvider).go(location);
    await settle(tester, const Duration(milliseconds: 500));
  }

  /// Runs [visit] and prints how long it took: a number to compare between two
  /// runs, never a limit, since a test build on a simulator is nobody's phone.
  Future<void> timed(String what, Future<void> Function() visit) async {
    final clock = Stopwatch()..start();
    await visit();
    // ignore: avoid_print
    print('$what: ${clock.elapsedMilliseconds} ms');
  }
}
