/// The first day, with the real services: Radarr, Sonarr and Seerr as their
/// images leave them, and an app nobody has opened yet.
///
/// Rows G-01, G-02 and G-06 of the flows' catalogue, and what every other
/// journey takes for granted: a library with nothing in it, a Radarr with no
/// folder to put a movie in, a Seerr whose setup nobody has walked through.
///
/// The house is `first-day`, which no other lab can stand in for:
///
/// ~~~bash
/// python3 test/e2e/testlab/testlab.py --house first-day journeys
/// ~~~
///
/// Nothing here may configure the house. Each journey reads that back from the
/// services at its end.
@Tags(['e2e'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/router.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/features/onboarding/data/onboarding_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/data/whats_new_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';
import 'package:cupola/main.dart' as cupola;

import '../../test/test_helpers/reel_finders.dart';
import '../../test/test_helpers/settings_scope.dart';
import '../../test/test_helpers/testlab_host.dart';
import 'testlab_journey_harness.dart';

/// What the guide says after the server's address.
const _radarr = '$labHost:7878';
const _seerr = '$labHost:5055';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('G-01, G-02, G-06: Radarr is connected and the first run ends on '
      'a Home with nothing in it', (tester) async {
    final day = await _FirstDay.open(tester);
    await day.surface.see('Set up a service');
    await day.surface.see('I have a Seerr account');
    await day.surface.see('Copy from another device');

    await day.press('Set up a service');
    await day.press('Start with another service');
    await day.press('Set up Radarr');

    // The address as the router's page gives it, with no scheme.
    await day.fill(_radarr, day.radarrKey);
    await day.press('Test connection');
    await day.surface.seePart('This port serves plain http, not https.');
    expect(findLine('Continue'), findsNothing);

    // One tap: the address goes over http, and is asked again by itself.
    await day.press('Use http');
    await day.surface.see('Radarr answered.');
    // Nothing is kept until the person goes on.
    expect(day.settings.instances, isEmpty);

    await day.press('Continue');
    await day.surface.seePart('Radarr is answering.');
    await day.press('Enter Cupola');
    await day.waitForPlace(ServiceRoutes.home);
    expect(day.settings.urlFor(ServiceKey.radarr), 'http://$_radarr');
    expect(day.container.read(onboardingCompletedProvider), isTrue);
    await day.surface.see('Nothing is downloading');
    await day.surface.see('Set up Seerr');

    await day.nothingWasConfigured();
  });

  testWidgets('an empty Radarr reads as empty, never as broken', (
    tester,
  ) async {
    final day = await _FirstDay.open(tester, connected: true);

    await day.go('/stack/radarr/overview');
    await day.surface.see('Nothing added yet');
    await day.surface.see('No root folder configured');
    await day.surface.seePart('Answering');
    // What Home says needs a hand, Radarr's own page says too.
    await day.surface.see('No indexer is watching for new releases');
    expect(findLine('Nothing needs you'), findsNothing);

    await day.go('/stack/radarr/library');
    await day.surface.see('Your Radarr library is empty');
    expect(findLine('Retry'), findsNothing);

    await day.nothingWasConfigured();
  });

  testWidgets('a movie is not added while Radarr has no folder for it, and the '
      'sheet says so', (tester) async {
    final day = await _FirstDay.open(tester, connected: true);

    await day.go(ServiceRoutes.discover);
    await tester.enterText(find.byType(TextField).first, 'The Matrix');
    await day.surface.see('The Matrix Reloaded');
    await day.press('The Matrix');
    await day.surface.see('Not added yet');
    await day.press('Add to Radarr');
    await day.surface.see('Radarr has no root folder yet.');
    await day.surface.see('Open in Radarr');
    await day.press('Add and search');
    await settle(tester, const Duration(seconds: 3));

    await day.surface.see('Radarr has no root folder yet.');
    await day.nothingWasConfigured();
  });

  testWidgets('a Seerr nobody has set up is never connected, nor set up by '
      'being asked', (tester) async {
    final day = await _FirstDay.open(tester);

    // Whoever runs it: even the right key opens nothing yet.
    await day.press('Set up a service');
    await day.fill('http://$_seerr', day.seerrKey);
    await day.press('Test connection');
    await day.surface.seePart("its first setup isn't finished");
    await day.surface.see('Open Seerr');
    expect(findLine('Continue'), findsNothing);

    // Whoever asks for movies.
    await day.press('Back');
    await day.press('I have a Seerr account');
    await day.surface.see('Where is your Seerr?');
    await tester.enterText(find.byType(TextField).first, 'http://$_seerr');
    await day.press('Continue');
    await day.surface.see("This Seerr isn't set up yet");

    expect(day.settings.instances, isEmpty);
    await day.nothingWasConfigured();
  });
}

/// The app on its first day, and what the house holds behind it.
class _FirstDay {
  _FirstDay._(this.tester, this.container, this._keys)
    : surface = LabSurface(tester);

  /// Opens the app as it is installed, or with Radarr already [connected].
  static Future<_FirstDay> open(
    WidgetTester tester, {
    bool connected = false,
  }) async {
    if (!connected) {
      // Reduce Motion for the first run: the ring gives way to the keyboard at
      // once. Animated, it takes 300ms, and squeezes the form for those frames.
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
    }
    final keys = LabCredentials.load();
    final scope = await settingsScope();
    var settings = const SettingsModel();
    if (connected) {
      settings = settings.copyWithService(
        ServiceKey.radarr,
        url: 'http://$_radarr',
        apiKey: keys.require('CUPOLA_TESTLAB_RADARR_API_KEY'),
      );
    }
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWith((ref) => scope.prefs),
        secureSettingsStoreProvider.overrideWith((ref) => scope.secureStore),
        initialSettingsProvider.overrideWith((ref) => settings),
        initialOnboardingCompletedProvider.overrideWith((ref) => connected),
        whatsNewNotesProvider.overrideWith((ref) async => const <String>[]),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const cupola.CupolaApp(),
      ),
    );
    // Off the screen before the container goes, or its timers outlive it.
    addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
    await settle(tester, const Duration(seconds: 2));
    return _FirstDay._(tester, container, keys);
  }

  final WidgetTester tester;
  final ProviderContainer container;
  final LabSurface surface;
  final LabCredentials _keys;

  String get radarrKey => _keys.require('CUPOLA_TESTLAB_RADARR_API_KEY');
  String get seerrKey => _keys.require('CUPOLA_TESTLAB_SEERR_API_KEY');

  SettingsModel get settings => container.read(settingsProvider);

  /// Taps the control that reads [label], once it is there.
  Future<void> press(String label) async {
    await surface.waitFor(
      findLine(label),
      reason:
          'there is no "$label" to press; the surface drew: '
          '${surface.texts().join(' | ')}',
    );
    await tester.ensureVisible(findLine(label).first);
    await settle(tester, const Duration(milliseconds: 300));
    await tester.tap(findLine(label).first);
    await settle(tester, const Duration(seconds: 1));
  }

  /// Types into Connect's two fields.
  Future<void> fill(String address, String key) async {
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), address);
    await tester.enterText(fields.at(1), key);
    await settle(tester, const Duration(milliseconds: 500));
  }

  Future<void> go(String location) async {
    container.read(routerProvider).go(location);
    await settle(tester, const Duration(seconds: 1));
  }

  Future<void> waitForPlace(String path) async {
    final router = container.read(routerProvider);
    for (var i = 0; i < 40 && router.state.uri.path != path; i++) {
      await settle(tester, const Duration(milliseconds: 250));
    }
    expect(router.state.uri.path, path);
  }

  /// The house is still the first day's: no title, no folder, no setup.
  Future<void> nothingWasConfigured() async {
    final radarr = LabRadarr(radarrKey);
    expect(await radarr.movie(603), isNull);
    expect(await radarr.rootFolders(), isEmpty);
    final client = HttpClient();
    try {
      final request = await client.getUrl(
        Uri.parse('http://$_seerr/api/v1/settings/public'),
      );
      final body = await utf8.decodeStream(await request.close());
      expect((jsonDecode(body) as Map)['initialized'], isFalse);
    } finally {
      client.close(force: true);
    }
  }
}
