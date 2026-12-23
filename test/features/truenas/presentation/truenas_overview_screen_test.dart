import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/services/domain/service_summary.dart';
import 'package:cupola/features/services/presentation/services_probe.dart';
import 'package:cupola/core/capability/capability_scope.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/features/activity/data/storage_alert_pool.dart';
import 'package:cupola/features/home/domain/storage.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/domain/models/alert.dart';
import 'package:cupola/features/truenas/domain/models/app.dart';
import 'package:cupola/features/truenas/domain/models/dashboard.dart';
import 'package:cupola/features/truenas/domain/models/service_item.dart';
import 'package:cupola/features/truenas/domain/models/system_info.dart';
import 'package:cupola/features/truenas/domain/models/reporting.dart';
import 'package:cupola/features/truenas/domain/models/virt_instance.dart';
import 'package:cupola/features/truenas/presentation/overview/truenas_overview_screen.dart';
import 'package:cupola/features/truenas/presentation/overview/truenas_overview_providers.dart';
import 'package:cupola/features/truenas/presentation/reporting/truenas_metrics_provider.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_apps_providers.dart';
import 'package:cupola/features/truenas/presentation/virt/truenas_virt_providers.dart';

import '../../../test_helpers/capability_overrides.dart';
import '../../../test_helpers/semantics_tree.dart';
import '../../../test_helpers/settings_scope.dart';

const _system = TrueNasSystemInfo(
  hostname: 'nas',
  version: '25.04.1',
  uptimeSeconds: 3 * 86400,
  physmemBytes: 1000,
);

StoragePool _pool(String name, {required bool healthy}) => StoragePool(
  service: ServiceKey.truenas,
  instanceId: 'truenas',
  name: name,
  healthy: healthy,
  state: healthy ? 'ONLINE' : 'DEGRADED',
);

TrueNasDashboard _dashboard({List<TrueNasAlert> alerts = const []}) =>
    TrueNasDashboard(
      system: _system,
      pools: const [],
      alerts: alerts,
      services: const [
        TrueNasServiceItem(
          id: 1,
          name: 'cifs',
          running: true,
          enabled: true,
          state: 'RUNNING',
        ),
        TrueNasServiceItem(
          id: 2,
          name: 'nfs',
          running: true,
          enabled: true,
          state: 'RUNNING',
        ),
        TrueNasServiceItem(
          id: 3,
          name: 'ssh',
          running: false,
          enabled: false,
          state: 'STOPPED',
        ),
      ],
    );

final _apps = [
  for (var i = 0; i < 14; i++)
    TrueNasApp(
      name: 'app$i',
      title: 'App $i',
      state: 'RUNNING',
      upgradeAvailable: i < 4,
    ),
];

final _vms = [
  const TrueNasVirtInstance(
    id: 'win11',
    name: 'win11',
    type: 'VM',
    status: 'STOPPED',
  ),
  const TrueNasVirtInstance(
    id: 'linux',
    name: 'linux',
    type: 'VM',
    status: 'RUNNING',
  ),
];

/// How many times each of the five reads was built, so a pull can be checked.
class _Reads {
  int dashboard = 0;
  int pools = 0;
  int apps = 0;
  int virt = 0;
  int metrics = 0;
}

Future<void> _pump(
  WidgetTester tester, {
  required TrueNasDashboard dashboard,
  List<StoragePool> pools = const [],
  bool appsFail = false,
  _Reads? reads,
  TrueNasDashboardMetrics metrics = const TrueNasDashboardMetrics(),
  Completer<TrueNasDashboardMetrics>? holdLaterMetrics,
}) async {
  tester.view.physicalSize = const Size(1000, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final counts = reads ?? _Reads();
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        ...await settingsScopeOverrides(configured: const [ServiceKey.truenas]),
        // The identity probes the NAS on its own: held pending, so only the sections are drawn.
        // A disk's pool is read on its own card: none here, so the plain card.
        storageAlertPoolProvider.overrideWith((ref, key) async => null),
        serviceSummaryProvider.overrideWith(
          (ref, service) => Completer<ServiceSummary>().future,
        ),
        capabilityOverride({'truenas': const CapabilityGrant.readWrite()}),
        truenasDashboardProvider.overrideWith((ref) async {
          counts.dashboard++;
          return dashboard;
        }),
        truenasOverviewPoolsProvider.overrideWith((ref) async {
          counts.pools++;
          return pools;
        }),
        truenasAppsProvider.overrideWith((ref) async {
          counts.apps++;
          if (appsFail) throw Exception('the apps did not answer');
          return _apps;
        }),
        truenasVirtInstancesProvider.overrideWith((ref, type) async {
          counts.virt++;
          return TrueNasVirtListing(_vms.where((v) => v.type == type).toList());
        }),
        truenasDashboardMetricsProvider.overrideWith((ref) async {
          counts.metrics++;
          if (counts.metrics > 1 && holdLaterMetrics != null) {
            return holdLaterMetrics.future;
          }
          return metrics;
        }),
      ],
      child: const MaterialApp(
        home: Scaffold(body: TrueNasOverviewScreen(topPadding: 0)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'a healthy NAS draws its pools, what runs and the machine, and no Needs you',
    (tester) async {
      await _pump(
        tester,
        dashboard: _dashboard(),
        pools: [
          _pool('tank', healthy: true),
          _pool('media', healthy: true),
          _pool('other', healthy: true),
        ],
      );

      expect(find.text('Needs you'), findsNothing);
      expect(find.text('Pools'), findsOneWidget);
      expect(find.text('3 healthy'), findsOneWidget);
      expect(find.text('Running'), findsOneWidget);
      expect(find.text('Machine'), findsOneWidget);
      expect(find.text('Graphs'), findsOneWidget);
      expect(find.text('14 of 14 apps'), findsOneWidget);
      expect(find.text('Updates for 4 apps'), findsOneWidget);
      expect(find.text('1 of 2 virtual machines'), findsOneWidget);
      expect(find.text('win11 is off'), findsOneWidget);
      expect(find.text('SMB and NFS'), findsOneWidget);
      expect(find.text('2 on${dotSeparator}1 off'), findsOneWidget);

      expect(find.text('3 days'), findsOneWidget);
      expect(unnamedTappables(tester), isEmpty);
    },
  );

  testWidgets(
    'a disk alert with no route draws its card first, with Dismiss and no Open alert',
    (tester) async {
      await _pump(
        tester,
        dashboard: _dashboard(
          alerts: const [
            TrueNasAlert(
              id: 'd1',
              level: 'CRITICAL',
              message: '8 uncorrectable errors reported for sdd (ZL2PQR7T).',
              dismissed: false,
              args: {'ue': 8, 'name': 'sdd'},
            ),
          ],
        ),
      );

      expect(find.text('Needs you'), findsOneWidget);
      expect(find.text('1 fault'), findsOneWidget);
      expect(find.text('Dismiss'), findsOneWidget);
      expect(find.text('Open alert'), findsNothing);
    },
  );

  testWidgets('a non-disk alert draws its headline, Why? and no primary', (
    tester,
  ) async {
    await _pump(
      tester,
      dashboard: _dashboard(
        alerts: const [
          TrueNasAlert(
            id: 'c1',
            level: 'WARNING',
            message: 'Certificate web expires in 3 days. Renew it.',
            dismissed: false,
          ),
        ],
      ),
    );

    expect(find.text('Certificate web expires in 3 days'), findsOneWidget);
    expect(find.text('Why?'), findsOneWidget);
    expect(find.text('Dismiss'), findsOneWidget);
    expect(find.text('Open alert'), findsNothing);
  });

  testWidgets('apps failing still draws the pools and the services', (
    tester,
  ) async {
    await _pump(
      tester,
      dashboard: _dashboard(),
      pools: [_pool('tank', healthy: true)],
      appsFail: true,
    );

    expect(find.text('1 healthy'), findsOneWidget);
    expect(find.text('SMB and NFS'), findsOneWidget);
    expect(find.text('Machine'), findsOneWidget);
  });

  testWidgets('a pull invalidates the five reads', (tester) async {
    final reads = _Reads();
    await _pump(
      tester,
      dashboard: _dashboard(),
      pools: [_pool('tank', healthy: true)],
      reads: reads,
    );
    final before = (
      reads.dashboard,
      reads.pools,
      reads.apps,
      reads.virt,
      reads.metrics,
    );

    await tester.drag(find.byType(Scrollable).first, const Offset(0, 400));
    await tester.pumpAndSettle();

    expect(reads.dashboard, greaterThan(before.$1));
    expect(reads.pools, greaterThan(before.$2));
    expect(reads.apps, greaterThan(before.$3));
    expect(reads.virt, greaterThan(before.$4));
    expect(reads.metrics, greaterThan(before.$5));
  });

  testWidgets(
    'the Machine rows keep the last figures while a poll reload is in flight',
    (tester) async {
      final held = Completer<TrueNasDashboardMetrics>();
      await _pump(
        tester,
        dashboard: _dashboard(),
        pools: [_pool('tank', healthy: true)],
        metrics: TrueNasDashboardMetrics(
          cpu: TrueNasReportingGraph(
            name: 'cpu',
            legend: const ['time', 'user', 'idle'],
            data: const [
              [0, 25, 75],
            ],
          ),
        ),
        holdLaterMetrics: held,
      );
      expect(find.text('25%'), findsOneWidget);
      expect(find.text('CPU'), findsOneWidget);

      // The poll tick reloads the metrics provider: until the new answer
      // arrives the rows must not vanish for that instant.
      await tester.pump(truenasMetricsInterval);
      await tester.pump();
      expect(find.text('25%'), findsOneWidget);
      expect(find.text('CPU'), findsOneWidget);

      held.complete(const TrueNasDashboardMetrics());
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'the Machine figures are read again on the 5 s tick while the Overview is on screen',
    (tester) async {
      final reads = _Reads();
      await _pump(
        tester,
        dashboard: _dashboard(),
        pools: [_pool('tank', healthy: true)],
        reads: reads,
      );
      final afterOpen = reads.metrics;

      await tester.pump(truenasMetricsInterval - const Duration(seconds: 1));
      expect(reads.metrics, afterOpen, reason: 'not yet due');

      await tester.pump(const Duration(seconds: 1));
      expect(reads.metrics, afterOpen + 1);

      await tester.pump(truenasMetricsInterval);
      expect(reads.metrics, afterOpen + 2);
    },
  );
}
