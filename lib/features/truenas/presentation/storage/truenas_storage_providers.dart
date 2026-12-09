import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/providers/provider_retry.dart';
import 'package:cupola/features/truenas/data/disk_api.dart';
import 'package:cupola/features/truenas/domain/models/alert.dart';
import 'package:cupola/features/truenas/domain/models/disk.dart';
import 'package:cupola/features/truenas/domain/models/pool.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';

/// All pools (lightweight, no topology).
final truenasPoolsProvider = FutureProvider.autoDispose<List<TrueNasPool>>((
  ref,
) async {
  ref.watch(truenasClientProvider);
  return ref.watch(truenasStorageApiProvider).getPools();
}, retry: noProviderRetry);

/// A single pool including topology, by name.
final truenasPoolProvider = FutureProvider.autoDispose
    .family<TrueNasPool?, String>((ref, name) async {
      ref.watch(truenasClientProvider);
      return ref.watch(truenasStorageApiProvider).getPool(name);
    }, retry: noProviderRetry);

/// Every disk, with the pool each one is in.
final truenasDisksProvider = FutureProvider.autoDispose<List<TrueNasDisk>>((
  ref,
) async {
  ref.watch(truenasClientProvider);
  return ref.watch(truenasDiskApiProvider).getDisks();
}, retry: noProviderRetry);

/// The current temperature of every disk, keyed by device name, with the
/// critical threshold the server reports for it on 25.10 (none on 25.04, or
/// when the version is unreadable: the disk is then never drawn hot). A disk
/// the server gave no reading for has a null [TrueNasDiskTemperature.celsius].
final truenasDiskTemperaturesProvider =
    FutureProvider.autoDispose<Map<String, TrueNasDiskTemperature>>((
      ref,
    ) async {
      ref.watch(truenasClientProvider);
      final disks = await ref.watch(truenasDisksProvider.future);
      // An unreadable version is no threshold, not a failed temperature read.
      final version = await ref
          .watch(truenasVersionProvider.future)
          .catchError((Object _) => null);
      return ref.watch(truenasDiskApiProvider).getTemperatures([
        for (final disk in disks) disk.name,
      ], includeThresholds: diskThresholdsOn(version));
    }, retry: noProviderRetry);

/// One disk's lowest, highest and mean temperature over the last
/// [truenasTemperatureDays] days, or null when the server gave none.
final truenasDiskTemperatureRangeProvider = FutureProvider.autoDispose
    .family<TrueNasTemperatureRange?, String>((ref, name) async {
      ref.watch(truenasClientProvider);
      final ranges = await ref
          .watch(truenasDiskApiProvider)
          .getTemperatureRange([name]);
      return ranges[name];
    }, retry: noProviderRetry);

/// The alerts the server holds, read for a disk's reported errors.
final truenasAlertsProvider = FutureProvider.autoDispose<List<TrueNasAlert>>((
  ref,
) async {
  ref.watch(truenasClientProvider);
  return ref.watch(truenasSystemApiProvider).getAlerts();
}, retry: noProviderRetry);
