@Tags(['catalog'])
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/features/activity/data/storage_alert_pool.dart';
import 'package:cupola/features/home/domain/storage.dart';
import 'package:cupola/features/services/domain/service_summary.dart';
import 'package:cupola/features/services/presentation/services_probe.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/domain/models/alert.dart';
import 'package:cupola/features/truenas/domain/models/app.dart';
import 'package:cupola/features/truenas/domain/models/dashboard.dart';
import 'package:cupola/features/truenas/domain/models/pool.dart';
import 'package:cupola/features/truenas/domain/models/service_item.dart';
import 'package:cupola/features/truenas/domain/models/system_info.dart';
import 'package:cupola/features/truenas/domain/models/virt_instance.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_apps_providers.dart';
import 'package:cupola/features/truenas/presentation/overview/truenas_overview_providers.dart';
import 'package:cupola/features/truenas/presentation/overview/truenas_overview_screen.dart';
import 'package:cupola/features/truenas/presentation/reporting/truenas_metrics_provider.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';
import 'package:cupola/features/truenas/presentation/virt/truenas_virt_providers.dart';

import 'catalog.dart';
import 'truenas_world.dart';

const _tib = 1099511627776;
const _gib = 1073741824;
const _version = '25.04.1';
final _now = DateTime(2026, 12, 5, 9);

/// The lab NAS's `pool.query` answers. Each scene's rows are the pools TrueNAS
/// answers, and both readers of pools (the dashboard's list and the Overview's
/// Pools section) are built from these rows, so they agree by construction.
final _healthyRows = <Map<String, Object?>>[
  {
    'id': 1,
    'name': 'tank',
    'healthy': true,
    'status': 'ONLINE',
    'size': (10.9 * _tib).round(),
    'allocated': (10.9 * 0.72 * _tib).round(),
  },
  {
    'id': 2,
    'name': 'media',
    'healthy': true,
    'status': 'ONLINE',
    'size': (1.8 * _tib).round(),
    'allocated': (1.8 * 0.38 * _tib).round(),
  },
  {
    'id': 3,
    'name': 'other',
    'healthy': true,
    'status': 'ONLINE',
    'size': 465 * _gib,
    'allocated': (465 * 0.09 * _gib).round(),
  },
];

/// The same pools with `other` degraded by a disk with uncorrectable errors.
final _degradedRows = [
  _healthyRows[0],
  _healthyRows[1],
  {..._healthyRows[2], 'status': 'DEGRADED', 'healthy': false},
];

List<TrueNasPool> _poolsOf(List<Map<String, Object?>> rows) => [
  for (final row in rows) TrueNasPool.fromJson(row),
];

/// The Overview's Pools section, read as Home reads them: one mapping per pool.
List<StoragePool> _storagePoolsOf(List<TrueNasPool> pools) => [
  for (final pool in pools)
    storagePoolOfTrueNas(pool, instanceId: trueNasConnectionId, now: _now),
];

final _system = TrueNasSystemInfo(
  hostname: 'nas',
  version: _version,
  uptimeSeconds: 3 * 86400,
  physmemBytes: 64 * _gib,
);

/// Fourteen apps, four with an update, named the way a person names them.
final _apps = [
  for (final (index, name) in const [
    'Plex',
    'Immich',
    'Nextcloud',
    'Home Assistant',
    'Vaultwarden',
    'Jellyfin',
    'Grafana',
    'Pi-hole',
    'Uptime Kuma',
    'Syncthing',
    'Paperless-ngx',
    'Frigate',
    'Tailscale',
    'Navidrome',
  ].indexed)
    TrueNasApp(
      name: name.toLowerCase().replaceAll(' ', '-'),
      title: name,
      state: 'RUNNING',
      upgradeAvailable: index < 4,
    ),
];

const _vms = [
  TrueNasVirtInstance(
    id: 'win11',
    name: 'win11',
    type: 'VM',
    status: 'STOPPED',
  ),
  TrueNasVirtInstance(
    id: 'linux',
    name: 'linux',
    type: 'VM',
    status: 'RUNNING',
  ),
];

final _services = [
  for (final entry in const {
    'cifs': true,
    'nfs': true,
    'ssh': true,
    'iscsitarget': false,
  }.entries)
    TrueNasServiceItem(
      id: 1,
      name: entry.key,
      running: entry.value,
      enabled: entry.value,
      state: entry.value ? 'RUNNING' : 'STOPPED',
    ),
];

TrueNasAlert _alert(
  String id, {
  required String level,
  required String message,
  String klass = '',
  Map<String, dynamic> args = const {},
}) => TrueNasAlert(
  id: id,
  level: level,
  message: message,
  dismissed: false,
  klass: klass,
  args: args,
  datetimeMs: DateTime(2026, 12, 4, 9).millisecondsSinceEpoch,
);

/// The identity's summary of a NAS that answers.
const _online = ServiceSummary(
  service: ServiceKey.truenas,
  status: ServiceSummaryStatus.online,
  host: 'truenas.test',
  version: _version,
);

/// The summary the app makes when TrueNAS does not answer.
const _offline = ServiceSummary(
  service: ServiceKey.truenas,
  status: ServiceSummaryStatus.offline,
  host: 'truenas.test',
  version: null,
  failure: ClassifiedFailure(ServiceFailureReason.unreachable),
);

/// What one scene's NAS answers: the pool rows, its alerts, and which reads
/// fail. A scene is one of these; it is the whole of what the scene draws.
class _Nas {
  const _Nas({
    this.rows = const [],
    this.alerts = const [],
    this.answers = true,
    this.appsFail = false,
    this.summary = _online,
  });

  final List<Map<String, Object?>> rows;
  final List<TrueNasAlert> alerts;

  /// Whether the NAS answers at all. When it does not, every read fails.
  final bool answers;

  /// Whether only the apps read fails, the rest answering.
  final bool appsFail;

  /// The identity's summary: online with the version, or offline.
  final ServiceSummary summary;
}

/// The overrides of one scene. The dashboard and the Pools section are built
/// from the same rows, so the hero and the section cannot read different pools.
List<Override> _overridesOf(_Nas nas) {
  final pools = _poolsOf(nas.rows);
  final storage = _storagePoolsOf(pools);
  const failure = 'the NAS did not answer';
  return [
    truenasDashboardProvider.overrideWith(
      nas.answers
          ? (ref) async => TrueNasDashboard(
              system: _system,
              pools: pools,
              alerts: nas.alerts,
              services: _services,
            )
          : (ref) => Future<TrueNasDashboard>.error(failure),
    ),
    truenasOverviewPoolsProvider.overrideWith(
      nas.answers
          ? (ref) async => storage
          : (ref) => Future<List<StoragePool>>.error(failure),
    ),
    truenasAppsProvider.overrideWith(
      nas.answers && !nas.appsFail
          ? (ref) async => _apps
          : (ref) => Future<List<TrueNasApp>>.error('the apps did not answer'),
    ),
    truenasVirtInstancesProvider.overrideWith(
      nas.answers
          ? (ref, type) async =>
                TrueNasVirtListing(type == 'VM' ? _vms : const [])
          : (ref, type) => Future<TrueNasVirtListing>.error(failure),
    ),
    truenasDashboardMetricsProvider.overrideWith(
      nas.answers
          ? (ref) async => const TrueNasDashboardMetrics()
          : (ref) => Future<TrueNasDashboardMetrics>.error(failure),
    ),
    // No timer in a catalog frame: the figures above are the reads it draws.
    truenasMetricsPollProvider.overrideWith((ref) {}),
    storageAlertPoolProvider.overrideWith((ref, key) async => null),
    serviceSummaryProvider.overrideWith((ref, service) async => nas.summary),
  ];
}

/// The Overview itself, as the scene draws it.
Widget _overview() => const Scaffold(
  backgroundColor: Colors.transparent,
  body: TrueNasOverviewScreen(),
);

void main() {
  final healthy = _Nas(rows: _healthyRows);
  final disk = _Nas(
    rows: _degradedRows,
    alerts: [
      _alert(
        'disk-1',
        level: 'CRITICAL',
        klass: 'SMART',
        message: '8 uncorrectable errors reported for sdd (ZL2PQR7T).',
        args: const {'ue': 8, 'name': 'sdd', 'serial': 'ZL2PQR7T'},
      ),
    ],
  );
  final certificate = _Nas(
    rows: _healthyRows,
    alerts: [
      _alert(
        'cert-1',
        level: 'WARNING',
        klass: 'CertificateExpiration',
        message: 'Certificate web expires in 3 days. Renew it.',
      ),
      // News, not a fault: it sits in Notices and never counts in the hero.
      _alert(
        'scrub-1',
        level: 'INFO',
        message: 'Scrub finished on tank. Next scrub in 7 days.',
      ),
    ],
  );
  final silent = _Nas(answers: false, summary: _offline);
  final appsFail = _Nas(rows: _healthyRows, appsFail: true);

  catalogCard(
    'TrueNasOverview',
    width: 1328,
    overrides: trueNasCatalogOverrides,
    scenes: [
      CatalogScene(
        'A healthy NAS · three pools, 14 apps with 4 updates, one VM off, SMB, '
        'NFS and SSH on',
        (_) => trueNasPhone(_overview()),
        overrides: _overridesOf(healthy),
        width: 390,
        height: 844,
      ),
      CatalogScene(
        'A disk with uncorrectable errors on pool other · the card first, the '
        'pool drawn amber',
        (_) => trueNasPhone(_overview()),
        overrides: _overridesOf(disk),
        width: 390,
        height: 844,
      ),
      CatalogScene(
        'A certificate that expires, and a scrub notice · the hero reads 1 '
        'beside 1 fault, and the scrub sits in Notices',
        (_) => trueNasPhone(_overview()),
        overrides: _overridesOf(certificate),
        width: 390,
        height: 844,
      ),
      CatalogScene(
        'TrueNAS not answering · one line says so, with Retry, and nothing else',
        (_) => trueNasPhone(_overview()),
        overrides: _overridesOf(silent),
        width: 390,
        height: 844,
      ),
      CatalogScene(
        'The apps read fails, the rest answer · only the Apps line says so',
        (_) => trueNasPhone(_overview()),
        overrides: _overridesOf(appsFail),
        width: 390,
        height: 844,
      ),
      CatalogScene(
        'Text at 200% · a healthy NAS: each line keeps its figure whole beside '
        'its words',
        (_) => trueNasPhone(_overview()),
        overrides: _overridesOf(healthy),
        width: 390,
        height: 844,
        textScale: catalogTextScale,
      ),
      CatalogScene(
        'A healthy NAS · desktop window · the Overview in two columns: needs '
        'you, pools and running on the left, notices and machine on the right',
        (_) => trueNasPhone(_overview()),
        overrides: _overridesOf(healthy),
        width: 1280,
        height: 1000,
        platform: CatalogPlatform.desktop,
      ),
    ],
  );
}
