import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/providers/provider_retry.dart';
import 'package:cupola/features/home/data/storage.dart'
    show trueNasStoragePools;
import 'package:cupola/features/home/domain/storage.dart' show StoragePool;
import 'package:cupola/features/settings/data/settings_provider.dart'
    show activeInstanceProvider;
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_apps_providers.dart';
import 'package:cupola/features/truenas/presentation/reporting/truenas_metrics_provider.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';
import 'package:cupola/features/truenas/presentation/virt/truenas_virt_providers.dart';

/// The pools of the lens connection, read the way Home reads them: the same
/// [trueNasStoragePools], so the Overview and Home cannot disagree about a pool.
final truenasOverviewPoolsProvider =
    FutureProvider.autoDispose<List<StoragePool>>((ref) async {
      ref.watch(truenasClientProvider);
      final instanceId =
          ref.watch(activeInstanceProvider(ServiceKey.truenas))?.id ?? '';
      return trueNasStoragePools(
        ref.watch(truenasServiceProvider),
        instanceId: instanceId,
        now: DateTime.now(),
      );
    }, retry: noProviderRetry);

/// The Overview's reads that exist already, named here so the screen refreshes
/// them together: the dashboard snapshot (system, pools, alerts, services),
/// the apps, both kinds of virtual instance, and the live metrics.
void invalidateTrueNasOverview(WidgetRef ref) {
  ref.invalidate(truenasDashboardProvider);
  ref.invalidate(truenasOverviewPoolsProvider);
  ref.invalidate(truenasAppsProvider);
  ref.invalidate(truenasVirtInstancesProvider('VM'));
  ref.invalidate(truenasVirtInstancesProvider('CONTAINER'));
  ref.invalidate(truenasDashboardMetricsProvider);
}
