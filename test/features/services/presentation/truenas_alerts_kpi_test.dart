import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/models/service_kpi.dart';
import 'package:cupola/features/home/domain/storage.dart';
import 'package:cupola/features/services/presentation/service_kpi_provider.dart';
import 'package:cupola/features/services/presentation/services_decisions.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/domain/models/alert.dart';
import 'package:cupola/features/truenas/domain/models/dashboard.dart';
import 'package:cupola/features/truenas/domain/models/system_info.dart';
import 'package:cupola/features/truenas/presentation/overview/truenas_overview_providers.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';

import '../../../test_helpers/settings_scope.dart';

TrueNasAlert _alert(String id, String level) => TrueNasAlert(
  id: id,
  level: level,
  message: '$id happened.',
  dismissed: false,
);

/// The Alerts figure of the TrueNAS hero, read from the same provider the hero
/// reads, for a NAS that reports [alerts].
Future<ServiceKpi> _alertsKpi(List<TrueNasAlert> alerts) async {
  final container = ProviderContainer(
    overrides: [
      ...await settingsScopeOverrides(configured: const [ServiceKey.truenas]),
      truenasDashboardProvider.overrideWith(
        (ref) async => TrueNasDashboard(
          system: const TrueNasSystemInfo(),
          pools: const [],
          alerts: alerts,
          services: const [],
        ),
      ),
      truenasOverviewPoolsProvider.overrideWith((ref) async => <StoragePool>[]),
    ],
  );
  addTearDown(container.dispose);
  final kpis = await container.read(
    serviceKpiProvider(ServiceKey.truenas).future,
  );
  return kpis.firstWhere((kpi) => kpi.label == 'Alerts');
}

/// How many of [alerts] Needs you lists: the decisions the Overview builds.
int _needsYouCount(List<TrueNasAlert> alerts) => [
  for (final alert in alerts)
    if (trueNasAlertDecision(
          alert,
          instanceId: 'truenas',
          connectionName: 'Home',
          route: null,
        ) !=
        null)
      alert,
].length;

void main() {
  test('one fault and one notice: Alerts reads 1, as Needs you does', () async {
    final alerts = [_alert('disk', 'WARNING'), _alert('scrub', 'INFO')];

    final kpi = await _alertsKpi(alerts);

    expect(kpi.value, '1');
    expect(kpi.tone, isNotNull, reason: 'a fault paints the count');
    expect(_needsYouCount(alerts), 1);
  });

  test('a notice alone: Alerts reads 0, with no fault tone', () async {
    final alerts = [_alert('scrub', 'INFO'), _alert('update', 'NOTICE')];

    final kpi = await _alertsKpi(alerts);

    expect(kpi.value, '0');
    expect(kpi.tone, isNull, reason: 'a notice is blue, never amber');
    expect(_needsYouCount(alerts), 0);
  });
}
