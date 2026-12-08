import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/data/apps_api.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/domain/models/app.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_app_actions.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_app_detail_screen.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_apps_providers.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';
import 'package:cupola/core/capability/capability_scope.dart';

import '../../test_helpers/capability_overrides.dart';
import '../../test_helpers/settings_scope.dart';

/// Records every call with its params, and can refuse a rollback.
class _Nas extends TrueNasWsClient {
  _Nas({this.refuseRollback = false})
    : super(baseUrl: 'https://nas.local', apiKey: 'key');

  final bool refuseRollback;
  final List<(String, List<dynamic>)> calls = [];

  @override
  Future<dynamic> call(
    String method, [
    List<dynamic> params = const [],
    Duration? timeout,
  ]) async {
    calls.add((method, params));
    return null;
  }

  @override
  Future<dynamic> callJob(
    String method, [
    List<dynamic> params = const [],
    TrueNasJobProgress? onProgress,
    Duration timeout = const Duration(minutes: 5),
    Duration pollInterval = const Duration(seconds: 1),
  ]) async {
    calls.add((method, params));
    if (refuseRollback && method == 'app.rollback') {
      throw TrueNasException('refused');
    }
    return null;
  }
}

/// Jellyfin: running, with a container, a port, two folders and notes.
TrueNasApp _jellyfin({bool stopped = false}) => TrueNasApp(
  name: 'jellyfin',
  title: 'Jellyfin',
  state: stopped ? 'STOPPED' : 'RUNNING',
  humanVersion: '10.10.6',
  portals: const {'Web UI': 'https://nas.home.arpa:8096'},
  notes: '# Hardware\nHardware transcoding uses the GPU.\n\nSecond paragraph.',
  containers: const [
    TrueNasAppContainer(
      serviceName: 'jellyfin',
      image: 'jellyfin/jellyfin:10.10.6',
      state: 'running',
    ),
  ],
  ports: const [
    TrueNasAppPort(hostPort: 30013, containerPort: 8096, protocol: 'TCP'),
  ],
  folders: const [
    TrueNasAppFolder(
      source: '/mnt/data/media',
      destination: '/media',
      readOnly: true,
    ),
    TrueNasAppFolder(
      source: '/mnt/.ix-apps/app_mounts/jellyfin/config',
      destination: '/config',
      keptByTrueNas: true,
    ),
  ],
);

/// Radarr: an update waiting, and a container that crashed.
const _radarr = TrueNasApp(
  name: 'radarr',
  title: 'Radarr',
  state: 'RUNNING',
  humanVersion: '6.0.4',
  upgradeAvailable: true,
  latestVersion: '6.1.0',
  containers: [
    TrueNasAppContainer(
      serviceName: 'vpn',
      image: 'qmcgaw/gluetun:v3.40',
      state: 'crashed',
    ),
  ],
);

const _changelog = TrueNasUpgradeSummary(
  upgradeHumanVersion: '6.1.0',
  changelog:
      "<h2>What's new</h2><ul><li>Custom formats can match on release year.</li>"
      '<li>Faster queue refresh.</li></ul>',
);

Future<_Nas> _pump(
  WidgetTester tester,
  TrueNasApp app, {
  TrueNasUpgradeSummary? summary,
  bool summaryFails = false,
  List<String> rollback = const [],
  bool refuseRollback = false,
  Size size = const Size(1000, 3200),
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final client = _Nas(refuseRollback: refuseRollback);
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        ...await settingsScopeOverrides(configured: const [ServiceKey.truenas]),
        capabilityOverride({'truenas': const CapabilityGrant.readWrite()}),
        truenasAppsApiProvider.overrideWithValue(TrueNasAppsApi(client)),
        truenasAppProvider.overrideWith((ref, name) async => app),
        truenasAppUpgradeSummaryProvider.overrideWith((ref, name) async {
          if (summaryFails) throw StateError('the changelog did not answer');
          return summary!;
        }),
        truenasAppRollbackVersionsProvider.overrideWith(
          (ref, name) async => rollback,
        ),
        truenasVersionProvider.overrideWith((ref) async => null),
      ],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: TrueNasAppDetailScreen(name: app.name),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return client;
}

void main() {
  group('header', () {
    testWidgets('running, up to date: the word, the version, up to date', (
      tester,
    ) async {
      await _pump(tester, _jellyfin());
      expect(
        find.text('Running\u00A0· 10.10.6\u00A0· up to date'),
        findsOneWidget,
      );
    });

    testWidgets('an update waiting: no up to date, the version stays', (
      tester,
    ) async {
      await _pump(tester, _radarr, summary: _changelog);
      expect(find.text('Running\u00A0· 6.0.4'), findsOneWidget);
      expect(find.textContaining('up to date'), findsNothing);
    });

    testWidgets('a stopped app reads Stopped, neutral, with its version', (
      tester,
    ) async {
      await _pump(tester, _jellyfin(stopped: true));
      expect(
        find.text('Stopped\u00A0· 10.10.6\u00A0· up to date'),
        findsOneWidget,
      );
      expect(find.text('Stop'), findsNothing);
      expect(find.text('Start'), findsOneWidget);
    });
  });

  group('sections appear only with something to show', () {
    testWidgets('a full app shows containers, ports, folders and notes', (
      tester,
    ) async {
      await _pump(tester, _jellyfin());
      expect(find.text('Containers'), findsOneWidget);
      expect(find.text('Ports'), findsOneWidget);
      expect(find.text('Folders'), findsOneWidget);
      expect(find.text('Notes'), findsOneWidget);
      expect(find.text('Update available'), findsNothing);
      expect(find.text('Earlier versions'), findsNothing);
    });

    testWidgets('an empty app shows none of them', (tester) async {
      await _pump(
        tester,
        const TrueNasApp(name: 'bare', title: 'Bare', state: 'STOPPED'),
      );
      expect(find.text('Containers'), findsNothing);
      expect(find.text('Ports'), findsNothing);
      expect(find.text('Folders'), findsNothing);
      expect(find.text('Notes'), findsNothing);
      expect(find.text('Portals'), findsNothing);
    });

    testWidgets('a port reads host to container, protocol after', (
      tester,
    ) async {
      await _pump(tester, _jellyfin());
      expect(find.text('30013'), findsOneWidget);
      expect(find.text('8096\u00A0· TCP'), findsOneWidget);
    });

    testWidgets(
      'a folder reads its host path, the container path and read only',
      (tester) async {
        await _pump(tester, _jellyfin());
        expect(find.text('/mnt/data/media'), findsOneWidget);
        expect(find.text('as /media\u00A0· read only'), findsOneWidget);
      },
    );

    testWidgets('TrueNAS-kept app data reads App data, kept by TrueNAS', (
      tester,
    ) async {
      await _pump(tester, _jellyfin());
      expect(find.text('App data'), findsOneWidget);
      expect(find.text('as /config\u00A0· kept by TrueNAS'), findsOneWidget);
    });

    testWidgets('a container reads its service, its state and its image', (
      tester,
    ) async {
      await _pump(tester, _jellyfin());
      expect(find.text('jellyfin'), findsWidgets);
      expect(find.textContaining('jellyfin/jellyfin:10.10.6'), findsOneWidget);
    });
  });

  group('notes', () {
    testWidgets('the first line shows, markup stripped, and a tap expands', (
      tester,
    ) async {
      await _pump(tester, _jellyfin());
      expect(find.text('Hardware'), findsOneWidget);
      expect(find.textContaining('# Hardware'), findsNothing);
      expect(find.textContaining('Second paragraph.'), findsNothing);

      await tester.tap(find.text('Hardware'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Second paragraph.'), findsOneWidget);
    });
  });

  group('portals', () {
    testWidgets('one portal is one button, named for the app', (tester) async {
      await _pump(tester, _jellyfin());
      expect(find.text('Open Jellyfin'), findsOneWidget);
    });
  });

  group('update card', () {
    testWidgets('names the versions, the changelog and the stop sentence', (
      tester,
    ) async {
      await _pump(tester, _radarr, summary: _changelog);
      expect(find.text('Update available'), findsOneWidget);
      expect(find.text('6.0.4 to 6.1.0'), findsOneWidget);
      expect(find.text('From the changelog'), findsOneWidget);
      expect(
        find.textContaining('Custom formats can match on release year.'),
        findsOneWidget,
      );
      expect(
        find.text('Radarr stops while it updates, usually under a minute.'),
        findsOneWidget,
      );
      expect(find.text('Update to 6.1.0'), findsOneWidget);
    });

    testWidgets('without a changelog it still offers the update', (
      tester,
    ) async {
      await _pump(tester, _radarr, summaryFails: true);
      expect(find.text('Update available'), findsOneWidget);
      expect(find.text('6.0.4 to 6.1.0'), findsOneWidget);
      expect(find.text('From the changelog'), findsNothing);
      expect(find.text('Update to 6.1.0'), findsOneWidget);
    });

    testWidgets('a long changelog folds to four lines, with Show more', (
      tester,
    ) async {
      final long = TrueNasUpgradeSummary(
        upgradeHumanVersion: '6.1.0',
        changelog: [
          for (var i = 1; i <= 14; i++) '<li>Change number $i.</li>',
        ].join(),
      );
      await _pump(tester, _radarr, summary: long);
      expect(find.text('Show more'), findsOneWidget);
      await tester.tap(find.text('Show more'));
      await tester.pumpAndSettle();
      expect(find.text('Show less'), findsOneWidget);
    });

    testWidgets('Update to runs the existing upgrade after its question', (
      tester,
    ) async {
      final client = await _pump(tester, _radarr, summary: _changelog);
      await tester.tap(find.text('Update to 6.1.0'));
      await tester.pumpAndSettle();
      expect(find.text('Upgrade Radarr?'), findsOneWidget);
      expect(client.calls, isEmpty);

      await tester.tap(find.text('Upgrade app'));
      await tester.pumpAndSettle();
      expect(client.calls.single.$1, 'app.upgrade');
      expect(client.calls.single.$2, ['radarr']);
    });
  });

  group('earlier versions', () {
    testWidgets('goes back to the newest earlier version, data kept', (
      tester,
    ) async {
      final client = await _pump(
        tester,
        _jellyfin(),
        rollback: const ['10.9.0', '10.9.7'],
      );
      expect(find.text('Earlier versions'), findsOneWidget);
      expect(find.text('Go back to 10.9.7'), findsOneWidget);
      expect(find.text("The app's data stays as it is"), findsOneWidget);

      await tester.tap(find.text('Go back to 10.9.7'));
      await tester.pumpAndSettle();
      expect(find.text('Go back to 10.9.7?'), findsOneWidget);
      expect(client.calls, isEmpty);

      await tester.tap(find.text('Go back'));
      await tester.pumpAndSettle();
      expect(client.calls.single.$1, 'app.rollback');
      expect(client.calls.single.$2, [
        'jellyfin',
        {'app_version': '10.9.7', 'rollback_snapshot': false},
      ]);
    });

    testWidgets('a cancelled question calls nothing', (tester) async {
      final client = await _pump(
        tester,
        _jellyfin(),
        rollback: const ['10.9.7'],
      );
      await tester.tap(find.text('Go back to 10.9.7'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(client.calls, isEmpty);
    });

    testWidgets('a refused rollback says so, naming the version', (
      tester,
    ) async {
      await _pump(
        tester,
        _jellyfin(),
        rollback: const ['10.9.7'],
        refuseRollback: true,
      );
      await tester.tap(find.text('Go back to 10.9.7'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Go back'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Could not go back to 10.9.7'),
        findsOneWidget,
      );
    });

    testWidgets('a stopped app offers no rollback: the middleware refuses it', (
      tester,
    ) async {
      await _pump(tester, _jellyfin(stopped: true), rollback: const ['10.9.7']);
      expect(find.text('Earlier versions'), findsNothing);
    });

    testWidgets(
      'a crashed app keeps Go back: an update that broke it is the case',
      (tester) async {
        await _pump(
          tester,
          TrueNasApp(
            name: 'jellyfin',
            title: 'Jellyfin',
            state: 'CRASHED',
            humanVersion: '10.10.6',
            portals: const {},
          ),
          rollback: const ['10.9.7'],
        );
        expect(find.text('Go back to 10.9.7'), findsOneWidget);
      },
    );

    testWidgets(
      'a deploying app keeps Go back: the middleware refuses only STOPPED',
      (tester) async {
        await _pump(
          tester,
          TrueNasApp(
            name: 'jellyfin',
            title: 'Jellyfin',
            state: 'DEPLOYING',
            humanVersion: '10.10.6',
            portals: const {},
          ),
          rollback: const ['10.9.7'],
        );
        expect(find.text('Go back to 10.9.7'), findsOneWidget);
      },
    );

    testWidgets('no earlier version, no row', (tester) async {
      await _pump(tester, _jellyfin());
      expect(find.textContaining('Go back to'), findsNothing);
    });
  });

  group('at 200% on a 390 pt phone', () {
    testWidgets('no overflow, the whole Open label, and More reachable', (
      tester,
    ) async {
      await _pump(
        tester,
        _jellyfin(),
        size: const Size(390, 844),
        textScale: 2,
      );

      expect(tester.takeException(), isNull);
      expect(find.text('Open Jellyfin'), findsOneWidget);

      final more = find.byType(PopupMenuButton<AppAction>);
      expect(tester.getSize(more).width, greaterThanOrEqualTo(44));
      expect(tester.getSize(more).height, greaterThanOrEqualTo(44));
      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(find.text('Delete app'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('lifecycle', () {
    testWidgets('Stop asks first, and calls app.stop once confirmed', (
      tester,
    ) async {
      final client = await _pump(tester, _jellyfin());
      await tester.tap(find.text('Stop'));
      await tester.pumpAndSettle();
      expect(find.text('Stop Jellyfin?'), findsOneWidget);
      expect(client.calls, isEmpty);

      await tester.tap(find.text('Stop app'));
      await tester.pumpAndSettle();
      expect(client.calls.single.$1, 'app.stop');
      expect(client.calls.single.$2, ['jellyfin']);
    });
  });
}
