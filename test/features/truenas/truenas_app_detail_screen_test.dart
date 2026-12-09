import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/domain/models/app.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_app_detail_screen.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/domain/models/app_live.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_apps_providers.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';

import '../../test_helpers/capability_overrides.dart';
import '../../test_helpers/settings_scope.dart';

/// The channel `url_launcher` dispatches on. Mocking it is how the test sees
/// whether a portal tap reached the OS at all.
const _urlLauncherChannel = MethodChannel('plugins.flutter.io/url_launcher');

/// Records every `launch` the app asked the platform to perform.
List<String> _installLauncherSpy() {
  final launched = <String>[];
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_urlLauncherChannel, (call) async {
        switch (call.method) {
          case 'launch':
            launched.add((call.arguments as Map)['url']! as String);
            return true;
          case 'canLaunch':
            return true;
        }
        return null;
      });
  addTearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_urlLauncherChannel, null),
  );
  return launched;
}

TrueNasApp _app(Map<String, String> portals) =>
    TrueNasApp(name: 'plex', title: 'Plex', state: 'RUNNING', portals: portals);

Future<void> _pump(WidgetTester tester, TrueNasApp app) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        // The page's capability banner reads which connection it looks
        // through, and asks nothing of the server here.
        ...await settingsScopeOverrides(configured: const [ServiceKey.truenas]),
        capabilityOverride(),
        truenasAppProvider.overrideWith((ref, name) async => app),
        truenasAppStatsProvider.overrideWith(
          (ref, name) => Stream<TrueNasAppStats?>.error(
            const TrueNasException('no live figures in this test'),
          ),
        ),
        truenasAppUpgradeSummaryProvider.overrideWith(
          (ref, name) async => throw StateError('no changelog in this test'),
        ),
        truenasAppRollbackVersionsProvider.overrideWith(
          (ref, name) async => const [],
        ),
        // The section chrome asks for the server version; the test has no
        // server.
        truenasVersionProvider.overrideWith((ref) async => null),
      ],
      child: const MaterialApp(home: TrueNasAppDetailScreen(name: 'plex')),
    ),
  );
  await tester.pump();
  await tester.pump();
}

/// Pumps the page with the app read and the apps list as given. [app] may
/// never complete (a page still loading), and [listed] null leaves the list
/// unanswered.
Future<void> _pumpTitled(
  WidgetTester tester, {
  required Future<TrueNasApp?> app,
  List<TrueNasApp>? listed,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...await settingsScopeOverrides(configured: const [ServiceKey.truenas]),
        capabilityOverride(),
        truenasAppProvider.overrideWith((ref, name) => app),
        truenasAppStatsProvider.overrideWith(
          (ref, name) => Stream<TrueNasAppStats?>.error(
            const TrueNasException('no live figures in this test'),
          ),
        ),
        truenasAppsProvider.overrideWith((ref) async => listed ?? const []),
        truenasAppUpgradeSummaryProvider.overrideWith(
          (ref, name) async => throw StateError('no changelog in this test'),
        ),
        truenasAppRollbackVersionsProvider.overrideWith(
          (ref, name) async => const [],
        ),
        truenasVersionProvider.overrideWith((ref) async => null),
      ],
      child: MaterialApp(
        home: Stack(
          children: [
            // The apps list screen, alive beside the page as it is when a
            // title is opened from the list.
            if (listed != null)
              Consumer(
                builder: (context, ref, _) {
                  ref.watch(truenasAppsProvider);
                  return const SizedBox.shrink();
                },
              ),
            const TrueNasAppDetailScreen(name: 'plex'),
          ],
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('opens an http portal', (tester) async {
    final launched = _installLauncherSpy();
    await _pump(tester, _app({'Web UI': 'https://nas.local:32400/web'}));

    await tester.tap(find.text('Open Plex'));
    await tester.pumpAndSettle();

    expect(launched, ['https://nas.local:32400/web']);
  });

  testWidgets('refuses a portal URL that is not a web address', (tester) async {
    // Portal strings come from the server: a compromised TrueNAS, or a
    // hostile chart in a third-party catalog, controls both the label and the
    // target, and these used to go straight to `launchUrl`.
    final launched = _installLauncherSpy();
    await _pump(tester, _app({'Web UI': 'intent://evil#Intent;end'}));

    await tester.tap(find.text('Open Plex'));
    await tester.pumpAndSettle();

    expect(launched, isEmpty);
    expect(find.text('Portal link is not a web address'), findsOneWidget);
  });

  testWidgets('refuses a scheme-less or unparseable portal URL', (
    tester,
  ) async {
    final launched = _installLauncherSpy();
    await _pump(tester, _app({'Portal': '::not a uri::'}));

    await tester.tap(find.text('Open Plex'));
    await tester.pumpAndSettle();

    expect(launched, isEmpty);
    expect(find.text('Portal link is not a web address'), findsOneWidget);
  });

  testWidgets('refuses a file:// portal URL', (tester) async {
    final launched = _installLauncherSpy();
    await _pump(tester, _app({'Config': 'file:///etc/passwd'}));

    await tester.tap(find.text('Open Plex'));
    await tester.pumpAndSettle();

    expect(launched, isEmpty);
  });

  group('title', () {
    testWidgets('is the app title once the app loads, never its id', (
      tester,
    ) async {
      await _pumpTitled(tester, app: Future.value(_app({})));
      expect(find.text('Plex'), findsWidgets);
      expect(find.text('plex'), findsNothing);
    });

    testWidgets(
      'while loading, the title comes from the apps list already in memory',
      (tester) async {
        await _pumpTitled(
          tester,
          app: Completer<TrueNasApp?>().future,
          listed: [_app({})],
        );
        expect(find.text('Plex'), findsOneWidget);
        expect(find.text('plex'), findsNothing);
      },
    );

    testWidgets(
      'while loading with no list in memory, the route name is the fallback',
      (tester) async {
        await _pumpTitled(tester, app: Completer<TrueNasApp?>().future);
        expect(find.text('plex'), findsOneWidget);
      },
    );
  });
}
