import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/providers/provider_retry.dart';
import 'package:cupola/features/truenas/domain/models/virt_instance.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';

/// Incus's setup, or null on a release without Incus.
final truenasVirtGlobalProvider =
    FutureProvider.autoDispose<TrueNasVirtGlobalConfig?>((ref) async {
      ref.watch(truenasClientProvider);
      return ref.watch(truenasVirtApiProvider).getGlobalConfig();
    }, retry: noProviderRetry);

/// The instances of a type (`CONTAINER` or `VM`), from every subsystem the
/// server has.
final truenasVirtInstancesProvider = FutureProvider.autoDispose
    .family<TrueNasVirtListing, String>((ref, type) async {
      ref.watch(truenasClientProvider);
      return ref.watch(truenasVirtApiProvider).getInstances(type);
    }, retry: noProviderRetry);

final truenasVirtInstanceProvider = FutureProvider.autoDispose
    .family<TrueNasVirtInstance?, String>((ref, id) async {
      ref.watch(truenasClientProvider);
      return ref.watch(truenasVirtApiProvider).getInstance(id);
    }, retry: noProviderRetry);

final truenasVirtDevicesProvider = FutureProvider.autoDispose
    .family<List<TrueNasVirtDevice>, String>((ref, id) async {
      ref.watch(truenasClientProvider);
      return ref.watch(truenasVirtApiProvider).getDevices(id);
    }, retry: noProviderRetry);

/// The memory a running classic VM holds, by its app id.
final truenasVirtMemoryUsageProvider = FutureProvider.autoDispose
    .family<int?, String>((ref, id) async {
      ref.watch(truenasClientProvider);
      return ref.watch(truenasVirtApiProvider).getMemoryUsage(id);
    }, retry: noProviderRetry);

/// What is being asked of an instance right now.
enum TrueNasVirtDoing {
  starting('Starting'),
  stopping('Stopping'),
  restarting('Restarting');

  const TrueNasVirtDoing(this.label);

  final String label;
}

/// The instances with a command under way, keyed by connection and app id.
///
/// A guest outside Incus is given up to five minutes to shut down, and the
/// list and the page draw the same instance: held here, neither offers a
/// second Stop while the first one waits, and the word outlives the page that
/// asked. Two servers both have a `vm.1`, hence the connection in the key.
class TrueNasVirtDoingNotifier
    extends Notifier<Map<(String, String), TrueNasVirtDoing>> {
  @override
  Map<(String, String), TrueNasVirtDoing> build() => const {};

  void begin(String connectionId, String id, TrueNasVirtDoing doing) =>
      state = {...state, (connectionId, id): doing};

  void end(String connectionId, String id) =>
      state = {...state}..remove((connectionId, id));
}

final truenasVirtDoingProvider =
    NotifierProvider<
      TrueNasVirtDoingNotifier,
      Map<(String, String), TrueNasVirtDoing>
    >(TrueNasVirtDoingNotifier.new);
