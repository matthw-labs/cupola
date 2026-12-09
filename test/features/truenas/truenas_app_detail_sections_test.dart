import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/widgets/shimmer_placeholder.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/data/apps_api.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/domain/models/app.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_app_actions.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_app_detail_screen.dart';
import 'package:cupola/features/truenas/domain/models/app_live.dart';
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
TrueNasApp _jellyfin({bool stopped = false, String? version}) => TrueNasApp(
  name: 'jellyfin',
  title: 'Jellyfin',
  state: stopped ? 'STOPPED' : 'RUNNING',
  humanVersion: '10.10.6',
  version: version,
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
  humanVersion: '6.0.4_2.4.1',
  version: '2.4.1',
  upgradeAvailable: true,
  latestVersion: '2.5.0',
  containers: [
    TrueNasAppContainer(
      serviceName: 'vpn',
      image: 'qmcgaw/gluetun:v3.40',
      state: 'crashed',
    ),
  ],
);

const _changelog = TrueNasUpgradeSummary(
  upgradeHumanVersion: '6.1.0_2.5.0',
  upgradeVersion: '2.5.0',
  changelog:
      "<h2>What's new</h2><ul><li>Custom formats can match on release year.</li>"
      '<li>Faster queue refresh.</li></ul>',
);

Future<_Nas> _pump(
  WidgetTester tester,
  TrueNasApp app, {
  TrueNasUpgradeSummary? summary,
  bool summaryFails = false,
  bool summaryLoads = false,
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
        truenasAppStatsProvider.overrideWith(
          (ref, name) => Stream<TrueNasAppStats?>.error(
            const TrueNasException('no live figures in this test'),
          ),
        ),
        truenasAppUpgradeSummaryProvider.overrideWith((ref, name) async {
          // Never answers while [summaryLoads]: the card holds its placeholder.
          if (summaryLoads) return Completer<TrueNasUpgradeSummary>().future;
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
  // A placeholder that shimmers never settles: pump one frame instead.
  if (summaryLoads) {
    // Two frames: the live figures' stream answers its error on the first
    // one, so the resource line is never left as a shimmer of its own.
    await tester.pump();
    await tester.pump();
  } else {
    await tester.pumpAndSettle();
  }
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

    testWidgets('the header shows the app version, not the package', (
      tester,
    ) async {
      await _pump(
        tester,
        const TrueNasApp(
          name: 'plex',
          title: 'Plex',
          state: 'RUNNING',
          humanVersion: '1.37.5_1.6.58',
          version: '1.6.58',
        ),
      );
      expect(
        find.text('Running\u00A0· 1.37.5\u00A0· up to date'),
        findsOneWidget,
      );
      expect(find.textContaining('1.6.58'), findsNothing);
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

  group('Docker volumes Docker keeps under TrueNAS', () {
    const anon =
        '/mnt/.ix-apps/docker/volumes/'
        'f5615c76b9d722d8018c31aff93f20f2b5e29086a15d0a8f96a163b04d910706'
        '/_data';

    testWidgets('an anonymous volume reads Docker volume, kept by Docker', (
      tester,
    ) async {
      await _pump(
        tester,
        const TrueNasApp(
          name: 'vaultwarden',
          title: 'Vaultwarden',
          state: 'RUNNING',
          folders: [
            TrueNasAppFolder(
              source: anon,
              destination: '/var/lib/postgresql/data',
              keptByTrueNas: false,
              dockerVolume:
                  'f5615c76b9d722d8018c31aff93f20f2b5e29086a15d0a8f96a163b04d910706',
            ),
          ],
        ),
      );
      expect(find.text('Docker volume'), findsOneWidget);
      expect(
        find.text('as /var/lib/postgresql/data${dotSeparator}kept by Docker'),
        findsOneWidget,
      );
      expect(find.text(anon), findsNothing);
    });

    testWidgets('a named volume reads its name, read only in the same order', (
      tester,
    ) async {
      await _pump(
        tester,
        const TrueNasApp(
          name: 'db',
          title: 'Db',
          state: 'RUNNING',
          folders: [
            TrueNasAppFolder(
              source: '/mnt/.ix-apps/docker/volumes/pgdata/_data',
              destination: '/var/lib/postgresql/data',
              readOnly: true,
              dockerVolume: 'pgdata',
            ),
          ],
        ),
      );
      expect(find.text('Docker volume pgdata'), findsOneWidget);
      expect(
        find.text(
          'as /var/lib/postgresql/data'
          '${dotSeparator}read only${dotSeparator}kept by Docker',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a look-alike path stays a plain path', (tester) async {
      await _pump(
        tester,
        const TrueNasApp(
          name: 'x',
          title: 'X',
          state: 'RUNNING',
          folders: [
            TrueNasAppFolder(
              source: '/mnt/data/docker/volumes/x/_data',
              destination: '/data',
            ),
          ],
        ),
      );
      expect(find.text('/mnt/data/docker/volumes/x/_data'), findsOneWidget);
      expect(find.textContaining('kept by Docker'), findsNothing);
      expect(find.text('Docker volume'), findsNothing);
    });
  });

  group('a folder line names its container when the app has several', () {
    const pgData = '/mnt/data/AppsData/VaultWarden/PostgresData';
    const vaultwarden = TrueNasApp(
      name: 'vaultwarden',
      title: 'Vaultwarden',
      state: 'RUNNING',
      containers: [
        TrueNasAppContainer(
          serviceName: 'postgres',
          image: 'postgres:17',
          state: 'running',
        ),
        TrueNasAppContainer(
          serviceName: 'permissions',
          image: 'busybox',
          state: 'exited',
        ),
      ],
      folders: [
        TrueNasAppFolder(
          source: pgData,
          destination: '/var/lib/postgresql',
          containers: ['postgres'],
        ),
        TrueNasAppFolder(
          source: pgData,
          destination: '/mnt/permission/postgres_postgres_data',
          readOnly: true,
          containers: ['permissions'],
        ),
      ],
    );

    testWidgets('each line starts with the container that mounts it', (
      tester,
    ) async {
      await _pump(tester, vaultwarden);
      expect(
        find.text('postgres${dotSeparator}as /var/lib/postgresql'),
        findsOneWidget,
      );
      expect(
        find.text(
          'permissions${dotSeparator}as /mnt/permission/postgres_postgres_data'
          '${dotSeparator}read only',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a folder two containers share joins their names with and', (
      tester,
    ) async {
      await _pump(
        tester,
        const TrueNasApp(
          name: 'shared',
          title: 'Shared',
          state: 'RUNNING',
          containers: [
            TrueNasAppContainer(
              serviceName: 'app',
              image: 'a',
              state: 'running',
            ),
            TrueNasAppContainer(
              serviceName: 'sidecar',
              image: 'b',
              state: 'running',
            ),
          ],
          folders: [
            TrueNasAppFolder(
              source: pgData,
              destination: '/data',
              containers: ['app', 'sidecar'],
            ),
          ],
        ),
      );
      expect(
        find.text('app and sidecar${dotSeparator}as /data'),
        findsOneWidget,
      );
    });

    testWidgets('a single-container app keeps today\'s subtitle', (
      tester,
    ) async {
      await _pump(
        tester,
        const TrueNasApp(
          name: 'web',
          title: 'Web',
          state: 'RUNNING',
          containers: [
            TrueNasAppContainer(
              serviceName: 'web',
              image: 'nginx',
              state: 'running',
            ),
          ],
          folders: [
            TrueNasAppFolder(
              source: '/mnt/data/web',
              destination: '/usr/share',
              containers: ['web'],
            ),
          ],
        ),
      );
      expect(find.text('as /usr/share'), findsOneWidget);
      expect(find.textContaining('web$dotSeparator'), findsNothing);
    });

    testWidgets('no known owner falls back to today\'s subtitle', (
      tester,
    ) async {
      await _pump(
        tester,
        const TrueNasApp(
          name: 'old',
          title: 'Old',
          state: 'RUNNING',
          containers: [
            TrueNasAppContainer(
              serviceName: 'postgres',
              image: 'p',
              state: 'running',
            ),
            TrueNasAppContainer(
              serviceName: 'permissions',
              image: 'b',
              state: 'exited',
            ),
          ],
          folders: [
            TrueNasAppFolder(
              source: pgData,
              destination: '/var/lib/postgresql',
            ),
          ],
        ),
      );
      expect(find.text('as /var/lib/postgresql'), findsOneWidget);
    });
  });

  group('folders wrap, never ellipsis', () {
    // The end of a path is what tells two folders apart, so both must read
    // whole, on one screen, at the phone width the app is designed for.
    const shared = '/mnt/data/AppsData/VaultWarden/Postgres';
    const data = '$shared/Data';
    const dump = '$shared/Dump/nightly-backup-2026-12-08-archive';
    const hash =
        '/mnt/data/AppsData/0123456789abcdef0123456789abcdef'
        '0123456789abcdef0123456789abcdef';
    const hashApp = TrueNasApp(
      name: 'vaultwarden',
      title: 'Vaultwarden',
      state: 'RUNNING',
      folders: [
        TrueNasAppFolder(source: data, destination: '/data'),
        TrueNasAppFolder(source: dump, destination: '/dump'),
        // One line of the same mono face, the height a line must beat.
        TrueNasAppFolder(source: '/mnt/x', destination: '/x'),
      ],
    );

    testWidgets('two folders differing only at the end both read whole', (
      tester,
    ) async {
      await _pump(tester, hashApp);
      expect(find.text(data), findsOneWidget);
      expect(find.text(dump), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a path wraps onto more lines than a one-line label', (
      tester,
    ) async {
      await _pump(tester, hashApp, size: const Size(390, 844));
      final oneLine = tester.getSize(find.text('/mnt/x')).height;
      expect(tester.getSize(find.text(dump)).height, greaterThan(oneLine * 2));
    });

    testWidgets(
      'a 64-character unbroken segment wraps at 390 pt, no overflow',
      (tester) async {
        final app = TrueNasApp(
          name: 'vaultwarden',
          title: 'Vaultwarden',
          state: 'RUNNING',
          folders: const [
            TrueNasAppFolder(source: hash, destination: '/data'),
            TrueNasAppFolder(source: '/mnt/x', destination: '/x'),
          ],
        );
        await _pump(tester, app, size: const Size(390, 844));
        expect(tester.takeException(), isNull);
        expect(find.text(hash), findsOneWidget);
        final oneLine = tester.getSize(find.text('/mnt/x')).height;
        expect(
          tester.getSize(find.text(hash)).height,
          greaterThan(oneLine * 2),
        );
      },
    );

    testWidgets('the same segment at 200% text wraps, no overflow', (
      tester,
    ) async {
      final app = TrueNasApp(
        name: 'vaultwarden',
        title: 'Vaultwarden',
        state: 'RUNNING',
        folders: const [
          TrueNasAppFolder(source: hash, destination: '/data'),
          TrueNasAppFolder(source: '/mnt/x', destination: '/x'),
        ],
      );
      await _pump(tester, app, size: const Size(390, 844), textScale: 2);
      expect(tester.takeException(), isNull);
      expect(find.text(hash), findsOneWidget);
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

    testWidgets(
      'a package-only update names the package and says the app stays',
      (tester) async {
        const plex = TrueNasApp(
          name: 'plex',
          title: 'Plex',
          state: 'RUNNING',
          humanVersion: '1.37.5_1.6.58',
          version: '1.6.58',
          upgradeAvailable: true,
          latestVersion: '1.6.59',
        );
        await _pump(
          tester,
          plex,
          summary: TrueNasUpgradeSummary.fromJson(const {
            'upgrade_human_version': '1.37.5_1.6.59',
            'upgrade_version': '1.6.59',
          }),
        );
        expect(find.text('Package 1.6.58 to 1.6.59'), findsOneWidget);
        expect(find.text('Plex itself stays at 1.37.5.'), findsOneWidget);
        expect(find.text('Update package to 1.6.59'), findsOneWidget);
        expect(find.textContaining('1.37.5 to'), findsNothing);
      },
    );

    testWidgets('while the summary loads, a placeholder and the plain Update', (
      tester,
    ) async {
      await _pump(tester, _radarr, summaryLoads: true);
      expect(find.byType(ShimmerPlaceholder), findsOneWidget);
      expect(find.text('Update'), findsOneWidget);
      expect(find.textContaining('to 6'), findsNothing);
      expect(find.textContaining('Package'), findsNothing);
    });

    testWidgets('without a changelog it still offers the update', (
      tester,
    ) async {
      await _pump(tester, _radarr, summaryFails: true);
      expect(find.text('Update available'), findsOneWidget);
      expect(find.text('Package 2.4.1 to 2.5.0'), findsOneWidget);
      expect(find.text('From the changelog'), findsNothing);
      expect(find.text('Update package to 2.5.0'), findsOneWidget);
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
      expect(find.text('Go back to package 10.9.7'), findsOneWidget);
      expect(find.text("The app's data stays as it is"), findsOneWidget);

      await tester.tap(find.text('Go back to package 10.9.7'));
      await tester.pumpAndSettle();
      expect(find.text('Go back to package 10.9.7?'), findsOneWidget);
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
      await tester.tap(find.text('Go back to package 10.9.7'));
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
      await tester.tap(find.text('Go back to package 10.9.7'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Go back'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Could not go back to package 10.9.7'),
        findsOneWidget,
      );
    });

    testWidgets('the subtitle names the version the app runs now', (
      tester,
    ) async {
      await _pump(
        tester,
        _jellyfin(version: '1.6.58'),
        rollback: const ['1.6.52', '1.6.53'],
      );
      expect(find.text('Go back to package 1.6.53'), findsOneWidget);
      expect(
        find.text("Now 1.6.58${dotSeparator}the app's data stays as it is"),
        findsOneWidget,
      );
      expect(find.text("The app's data stays as it is"), findsNothing);
    });

    testWidgets('without a known version, the subtitle is the plain one', (
      tester,
    ) async {
      await _pump(tester, _jellyfin(), rollback: const ['10.9.7']);
      expect(find.text("The app's data stays as it is"), findsOneWidget);
      expect(find.textContaining('Now '), findsNothing);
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
        expect(find.text('Go back to package 10.9.7'), findsOneWidget);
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
        expect(find.text('Go back to package 10.9.7'), findsOneWidget);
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
