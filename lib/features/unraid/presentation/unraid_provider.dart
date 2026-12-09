import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/lifecycle/gated_poll.dart';
import 'package:cupola/core/providers/provider_retry.dart';
import 'package:cupola/features/settings/data/connection_providers.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/unraid/data/unraid_client.dart';
import 'package:cupola/features/unraid/domain/models/unraid_models.dart';

/// Unraid client bound to the current settings.
///
/// Throws if Unraid is not configured; widgets must check
/// `settings.isServiceConfigured(ServiceKey.unraid)` before reading.
final unraidClientProvider = _unraid.lens;

final unraidClientForProvider = _unraid.forConnection;

final _unraid = ConnectionProviders<UnraidClient>.transport(
  ServiceKey.unraid,
  create: (ref, transport) => UnraidClient(
    url: transport.url,
    apiKey: transport.apiKey,
    certFingerprint: transport.pin,
    accessHeaders: transport.access.headers(),
    onlyAtHome: transport.onlyAtHomeOf(ServiceKey.unraid),
  ),
  close: (client) => client.close(),
);

/// Storage array status.
///
/// `retry: noProviderRetry`, like every other document this service reads.
/// Riverpod's default re-runs a throwing build ten times on a backoff climbing
/// to a 6.4s ceiling: roughly forty seconds during which this provider has not
/// settled, so nothing awaiting `.future` has either. The Overview folds this
/// into a section beside one folded from `info`, which already refused the
/// backoff: with the default here, an unreachable Unraid reported its System
/// region in one round trip while Array and Docker sat in a skeleton for the
/// rest of the minute. Three regions of one page, two failure clocks.
///
/// Nothing is lost by refusing it. Every surface that reads this one (the two
/// Overview sections, the Array and Docker tabs, and the pull-to-refresh above
/// all of them) offers a Retry that invalidates it, so recovery is a gesture
/// rather than a timer nobody can see.
final unraidArrayProvider = FutureProvider<UnraidArray>((ref) async {
  return ref.watch(unraidClientProvider).getArray();
}, retry: noProviderRetry);

/// How often a running parity check is read again while the Array tab draws it.
///
/// The Overview's five seconds (`unraidMetricsInterval`), for the same reason:
/// one figure the user is watching, asked of the server that is doing the work.
const unraidParityInterval = Duration(seconds: 5);

/// Reads [unraidArrayProvider] again every [unraidParityInterval] while a check
/// the Array tab is showing is running, and never while a read is still out.
///
/// Watched only from the parity section, and only while that check runs
/// (`watchWhileLive`), so a finished check costs no request at all.
final unraidParityPollProvider = Provider.autoDispose<void>((ref) {
  ref.gatedPoll(
    id: 'unraid.parity',
    interval: unraidParityInterval,
    onTick: () => ref.readAgainUnlessInFlight([unraidArrayProvider]),
  );
});

/// Docker containers, as `docker { containers }` answers them.
///
/// A notifier rather than the `FutureProvider` this was, for one reason: a
/// start or a stop answers **the container** it changed, and the row is redrawn
/// from that reply ([replace]) rather than the app reading the whole list
/// again. Everything else is unchanged, `noProviderRetry` included, for the
/// reason [unraidArrayProvider] states: this and the array are read side by
/// side and must fail on one clock.
final unraidDockerProvider =
    AsyncNotifierProvider<UnraidDockerNotifier, List<UnraidDockerContainer>>(
      UnraidDockerNotifier.new,
      retry: noProviderRetry,
    );

class UnraidDockerNotifier extends AsyncNotifier<List<UnraidDockerContainer>> {
  @override
  Future<List<UnraidDockerContainer>> build() {
    return ref.watch(unraidClientProvider).getDockerContainers();
  }

  /// Puts [container] where the list holds it, keeping the server's order.
  ///
  /// Called with the answer of a start or a stop. A container the list did not
  /// hold is appended rather than dropped: the mutation named it, so the server
  /// has it. Nothing happens before the first read has answered, because there
  /// is no list to place it in; the read that lands next is newer than this
  /// reply and replaces it anyway.
  void replace(UnraidDockerContainer container) {
    final current = state.value;
    if (current == null) return;
    if (!current.any((item) => item.id == container.id)) {
      state = AsyncData([...current, container]);
      return;
    }
    state = AsyncData([
      for (final item in current) item.id == container.id ? container : item,
    ]);
  }
}

final unraidVmsProvider = FutureProvider<List<UnraidVm>>((ref) async {
  return ref.watch(unraidClientProvider).getVms();
}, retry: noProviderRetry);

/// The unread notifications, which the Notifications tab draws and which
/// Unraid's alerts are judged from.
final unraidNotificationsProvider = FutureProvider<UnraidNotifications>((
  ref,
) async {
  return ref.watch(unraidClientProvider).getNotifications();
}, retry: noProviderRetry);

/// The archived ones, read only when the Notifications tab's Archived pill is
/// chosen. Its own provider rather than a family over the notification type:
/// the unread list is read by the Overview as well, and a family would make
/// every caller name a type it does not care about.
final unraidArchivedNotificationsProvider = FutureProvider<UnraidNotifications>(
  (ref) async {
    return ref
        .watch(unraidClientProvider)
        .getNotifications(type: UnraidNotificationType.archive);
  },
  retry: noProviderRetry,
);

final unraidSharesProvider = FutureProvider<List<UnraidShare>>((ref) async {
  return ref.watch(unraidClientProvider).getShares();
}, retry: noProviderRetry);

/// One disk's physical facts, by the id its array slot carries.
///
/// Its own read rather than a fold over [unraidArrayProvider]: `ArrayDisk`
/// carries no serial, no SMART verdict and no interface, and `Query.disk(id)`
/// is the only field that does. `noProviderRetry` for the reason
/// [unraidArrayProvider] gives; the slot's page is opened from a row of the
/// array it already read, so there is no loop to hurry.
final unraidDiskProvider = FutureProvider.autoDispose
    .family<UnraidPhysicalDisk, String>((ref, id) async {
      return ref.watch(unraidClientProvider).getDisk(id);
    }, retry: noProviderRetry);

/// The services Unraid runs (`Query.services`), read only.
final unraidServicesProvider = FutureProvider.autoDispose<List<UnraidService>>((
  ref,
) async {
  return ref.watch(unraidClientProvider).getServices();
}, retry: noProviderRetry);

/// The box's own settings (`vars`), read only.
final unraidVarsProvider = FutureProvider.autoDispose<UnraidVars>((ref) async {
  return ref.watch(unraidClientProvider).getVars();
}, retry: noProviderRetry);
