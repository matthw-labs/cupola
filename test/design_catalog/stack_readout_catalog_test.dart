@Tags(['catalog'])
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/status/media_status.dart';
import 'package:cupola/features/qbittorrent/domain/models/parse_utils.dart';
import 'package:cupola/features/onboarding/data/onboarding_provider.dart';
import 'package:cupola/features/services/domain/dashboard_decision.dart';
import 'package:cupola/features/services/domain/service_signal.dart';
import 'package:cupola/features/services/domain/service_summary.dart';
import 'package:cupola/features/services/domain/source_coverage.dart';
import 'package:cupola/features/services/presentation/service_matrix.dart';
import 'package:cupola/features/services/presentation/services_decisions.dart';
import 'package:cupola/features/services/presentation/services_probe.dart';
import 'package:cupola/features/services/presentation/services_signals.dart';
import 'package:cupola/features/services/presentation/stack_screen.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';

import '../test_helpers/fake_secure_settings_store.dart';
import 'catalog.dart';

/// One household: the connections it has, the figures each set-up service
/// shows, which services do not answer, and what Needs you holds.
class _Household {
  const _Household({
    required this.instances,
    required this.figures,
    required this.silent,
    required this.decisions,
    this.timedOut = const {},
  });

  final List<ServiceInstance> instances;
  final Map<ServiceKey, ServiceSignalPair?> figures;
  final Set<ServiceKey> silent;

  /// Reached, and silent until the wait ran out.
  final Set<ServiceKey> timedOut;
  final List<DashboardDecision> decisions;
}

ServiceInstance _instance(ServiceKey service) => ServiceInstance(
  id: service.routeParam,
  service: service,
  url: 'https://${service.routeParam}.lan',
  credential: 'k',
);

ServiceSignal _signal(
  String label,
  String value, {
  IconData icon = Symbols.circle_rounded,
}) => ServiceSignal(
  label: label,
  value: value,
  icon: icon,
  tone: StatusTone.neutral,
);

/// Radarr, Sonarr with an import blocked on 18 files, Lidarr, a download
/// client answering, and Bazarr dark. Every other service has no connection.
final _mixed = _Household(
  instances: [
    _instance(ServiceKey.radarr),
    _instance(ServiceKey.sonarr),
    _instance(ServiceKey.lidarr),
    _instance(ServiceKey.qbittorrent),
    _instance(ServiceKey.bazarr),
  ],
  figures: {
    ServiceKey.radarr: ServiceSignalPair(
      primary: _signal('movies', '3,412', icon: Symbols.movie_rounded),
      secondary: _signal(
        'missing',
        '2,546',
        icon: Symbols.report_gmailerrorred_rounded,
      ),
    ),
    ServiceKey.sonarr: ServiceSignalPair(
      primary: _signal('series', '33', icon: Symbols.tv_rounded),
      secondary: _signal(
        'missing episodes',
        '2,546',
        icon: Symbols.report_gmailerrorred_rounded,
      ),
    ),
    ServiceKey.lidarr: ServiceSignalPair(
      primary: _signal('artists', '48', icon: Symbols.person_rounded),
      secondary: _signal(
        'missing track',
        '1',
        icon: Symbols.report_gmailerrorred_rounded,
      ),
    ),
    ServiceKey.qbittorrent: ServiceSignalPair(
      primary: _signal(
        'incoming',
        formatSpeed(13002342),
        icon: Symbols.download_rounded,
      ),
    ),
  },
  silent: {ServiceKey.bazarr},
  decisions: [
    DashboardDecision(
      kind: DecisionKind.importBlocked,
      id: 'blocked-sonarr',
      service: ServiceKey.sonarr,
      title: 'Episodes',
      detail: 'Import blocked\u00A0· Sonarr',
      occurredAt: null,
      count: 18,
    ),
  ],
);

/// The same household with Lidarr reached and never replying.
final _oneTimedOut = _Household(
  instances: _mixed.instances,
  figures: _mixed.figures,
  silent: _mixed.silent,
  timedOut: const {ServiceKey.lidarr},
  decisions: _mixed.decisions,
);

/// Every service set up and answering: no foot row, no fault.
final _everyService = _Household(
  instances: [for (final service in ServiceKey.values) _instance(service)],
  figures: {
    for (final service in ServiceKey.values)
      service: ServiceSignalPair(
        primary: _signal('items', '1,204', icon: Symbols.circle_rounded),
      ),
  },
  silent: const {},
  decisions: const [],
);

/// The readout in its page: the scene's overrides come from the card's
/// container, so nothing here wraps a scope of its own (a nested scope would
/// replace only the providers it names).
class _ReadoutPage extends StatelessWidget {
  const _ReadoutPage();

  @override
  Widget build(BuildContext context) => const Scaffold(
    body: SingleChildScrollView(
      padding: EdgeInsets.symmetric(vertical: AppSpacing.m),
      child: ServiceMatrix(),
    ),
  );
}

/// The providers one household reads: its connections, its figures, its
/// silences and its Needs you. Each scene gets its own container, so the
/// settings every provider derives from see these overrides.
List<Override> _overridesFor(_Household household) {
  final settings = SettingsModel(instances: household.instances);
  return [
    initialSettingsProvider.overrideWithValue(settings),
    initialActiveInstancesProvider.overrideWithValue(const {}),
    dashboardDecisionsProvider.overrideWithValue((
      decisions: household.decisions,
      coverage: SourceCoverage.none,
    )),
    serviceSummaryProvider.overrideWith(
      (ref, service) async => _summary(service, household),
    ),
    for (final instance in household.instances)
      instanceSummaryProvider((
        service: instance.service,
        instanceId: instance.id,
      )).overrideWith((ref) async => _summary(instance.service, household)),
    serviceSignalPairProvider.overrideWith(
      (ref, service) async => household.figures[service],
    ),
  ];
}

ServiceSummary _summary(ServiceKey service, _Household household) =>
    ServiceSummary(
      service: service,
      status: household.silent.contains(service)
          ? ServiceSummaryStatus.offline
          : household.timedOut.contains(service)
          ? ServiceSummaryStatus.fault
          : ServiceSummaryStatus.online,
      failure: household.timedOut.contains(service)
          ? const ClassifiedFailure(ServiceFailureReason.timeout)
          : null,
      host: 'lan',
      version: '1.0',
    );

void main() {
  const phone = Size(390, 844);
  const desktop = Size(1024, 768);

  catalogCard(
    'StackReadout',
    // What every scene shares: preferences, the secure store, and onboarding
    // done. Built here so the preferences exist before any scene is built.
    overrides: () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      return [
        sharedPreferencesProvider.overrideWithValue(prefs),
        secureSettingsStoreProvider.overrideWithValue(
          FakeSecureSettingsStore(),
        ),
        initialOnboardingCompletedProvider.overrideWithValue(true),
      ];
    },
    scenes: [
      CatalogScene(
        'Readout · a household: Radarr 2,546 missing, Sonarr with 18 imports '
        'blocked (the amber clause), Lidarr 1 missing track, qBittorrent '
        'answering, Bazarr dark, and the foot row naming what is not set up',
        (_) => const _ReadoutPage(),
        width: phone.width,
        height: phone.height,
        overrides: _overridesFor(_mixed),
      ),
      CatalogScene(
        'Readout · the same household on a desktop width',
        (_) => const _ReadoutPage(),
        width: desktop.width,
        height: desktop.height,
        overrides: _overridesFor(_mixed),
      ),
      CatalogScene(
        'Readout · every service set up: no foot row, every band whole',
        (_) => const _ReadoutPage(),
        width: phone.width,
        height: phone.height,
        overrides: _overridesFor(_everyService),
      ),
      CatalogScene(
        'Readout · every service set up, on a desktop width',
        (_) => const _ReadoutPage(),
        width: desktop.width,
        height: desktop.height,
        overrides: _overridesFor(_everyService),
      ),
      CatalogScene(
        'Text at 200% · the household readout at the phone width, tall enough '
        'for the foot row',
        (_) => const _ReadoutPage(),
        width: phone.width,
        height: 1800,
        textScale: catalogTextScale,
        overrides: _overridesFor(_mixed),
      ),
      CatalogScene(
        'The page · Lidarr timed out: the header and its band say so once, and '
        'only Sonarr needs you; Bazarr did not answer',
        (_) => const StackScreen(),
        width: phone.width,
        height: phone.height,
        overrides: _overridesFor(_oneTimedOut),
      ),
    ],
  );
}
