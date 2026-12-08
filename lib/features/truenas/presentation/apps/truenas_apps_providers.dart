import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/providers/provider_retry.dart';
import 'package:cupola/features/truenas/domain/models/app.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';

final truenasAppsProvider = FutureProvider.autoDispose<List<TrueNasApp>>((
  ref,
) async {
  ref.watch(truenasClientProvider);
  return ref.watch(truenasAppsApiProvider).getApps();
}, retry: noProviderRetry);

final truenasAppProvider = FutureProvider.autoDispose
    .family<TrueNasApp?, String>((ref, name) async {
      ref.watch(truenasClientProvider);
      return ref.watch(truenasAppsApiProvider).getApp(name);
    }, retry: noProviderRetry);

/// The next version's changelog, read only for an app with an update. A
/// failure is the card's business: it still offers the update, without text.
final truenasAppUpgradeSummaryProvider = FutureProvider.autoDispose
    .family<TrueNasUpgradeSummary, String>((ref, name) async {
      ref.watch(truenasClientProvider);
      return ref.watch(truenasAppsApiProvider).upgradeSummary(name);
    }, retry: noProviderRetry);

/// Versions the app can go back to. A failure hides the earlier-versions row
/// rather than promising a rollback the app cannot do.
final truenasAppRollbackVersionsProvider = FutureProvider.autoDispose
    .family<List<String>, String>((ref, name) async {
      ref.watch(truenasClientProvider);
      return ref.watch(truenasAppsApiProvider).rollbackVersions(name);
    }, retry: noProviderRetry);
