import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart'; // ignore: implementation_imports

import 'package:cupola/core/lifecycle/gated_poll.dart';

import 'package:cupola/core/providers/provider_retry.dart';
import 'package:cupola/core/status/read_clock.dart';
import 'package:cupola/features/nzbget/data/nzbget_client.dart';
import 'package:cupola/features/nzbget/domain/models/nzbget_models.dart';
import 'package:cupola/features/services/presentation/services_provider.dart';
import 'package:cupola/features/settings/data/connection_providers.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// NZBGet client bound to the current settings.
///
/// Throws if NZBGet is not configured; widgets must check
/// `settings.isServiceConfigured(ServiceKey.nzbget)` before reading.
final nzbgetClientProvider = _nzbget.lens;

final nzbgetClientForProvider = _nzbget.forConnection;

final _nzbget = ConnectionProviders<NzbgetClient>.transport(
  ServiceKey.nzbget,
  create: (ref, transport) => NzbgetClient(
    url: transport.url,
    username: transport.usernameOrNull,
    password: transport.secretOrNull,
    certFingerprint: transport.pin,
    accessHeaders: transport.access.headers(),
    onlyAtHome: transport.onlyAtHomeOf(ServiceKey.nzbget),
  ),
  close: (client) => client.close(),
);

/// Global download status.
///
/// The three reads below carry `retry: noProviderRetry`, and the reason is the
/// derivation rule rather than a screen: Riverpod's default re-runs a failed
/// build ten times behind an exponential backoff and **holds the future until
/// it has**, so a dark NZBGet spends forty seconds as a spinner before any
/// surface can draw its unreachable band or offer its own Retry. (The "not
/// configured" throw never needed the flag: it arrives as a `ProviderException`,
/// which `defaultRetry` declines on its own.)
final nzbgetStatusProvider = FutureProvider<NzbgetStatus>((ref) async {
  return ref.watch(nzbgetClientProvider).status();
}, retry: noProviderRetry);

/// The active download queue.
///
/// Noted as read (`ReadClock`) right after the answer lands, for the connection
/// this build resolved, so a page that keeps this queue under a fault band can
/// say how old it is.
final nzbgetQueueProvider = FutureProvider<List<NzbgetGroup>>((ref) async {
  final client = ref.watch(nzbgetClientProvider);
  final noteRead = ref.queueReadNoter(ServiceKey.nzbget);
  final groups = await client.listGroups();
  noteRead();
  return groups;
}, retry: noProviderRetry);

/// Recent completed/failed downloads.
final nzbgetHistoryProvider = FutureProvider<List<NzbgetHistoryItem>>((
  ref,
) async {
  return ref.watch(nzbgetClientProvider).history();
}, retry: noProviderRetry);

final nzbgetFeedsProvider = FutureProvider<List<NzbgetFeed>>((ref) async {
  return ref.watch(nzbgetClientProvider).feeds();
}, retry: noProviderRetry);

final nzbgetMessagesProvider = FutureProvider<List<NzbgetMessage>>((ref) async {
  return ref.watch(nzbgetClientProvider).messages();
}, retry: noProviderRetry);

/// The configured categories, for the add form's picker.
final nzbgetCategoriesProvider = FutureProvider<List<NzbgetCategory>>((
  ref,
) async {
  return ref.watch(nzbgetClientProvider).categories();
}, retry: noProviderRetry);

/// The configured news servers, for the Servers tab.
final nzbgetServersProvider = FutureProvider<List<NzbgetServer>>((ref) async {
  return ref.watch(nzbgetClientProvider).servers();
}, retry: noProviderRetry);

/// The queue rows a long press selected, by NZBID.
///
/// The same shape qBittorrent's `selectedTorrentHashesProvider` has, because
/// the selection bar is the same bar: a plain set, cleared when the connection
/// changes (`NzbgetScreen` keys its browser on the active instance).
final selectedNzbgetIdsProvider = StateProvider.autoDispose<Set<int>>(
  (ref) => const {},
);

/// The queue's live refresh, for as long as the queue is the page on screen
/// (`watchWhileLive`): every three seconds, as qBittorrent's, and never over a
/// read still in flight, which a black-holed host would otherwise keep
/// restarting before it could fail. Without it the queue stayed as it was
/// opened, a stopped container's downloads still `Downloading`.
/// The NZBGet queue's poll: read by the desktop chrome's stand-aside window
/// (`desktop_downloads_poll.dart`).
const nzbgetPollInterval = Duration(seconds: 3);

/// The clock id of the NZBGet queue's poll (`PollClock`), public for the
/// desktop chrome's stand-aside list.
const nzbgetPollId = 'nzbget.queue';

final nzbgetPollingProvider = Provider.autoDispose<void>((ref) {
  ref.gatedPoll(
    id: nzbgetPollId,
    interval: nzbgetPollInterval,
    onTick: () {
      ref.readAgainUnlessInFlight([nzbgetStatusProvider, nzbgetQueueProvider]);
      // The page's band reads the probe: asked on its own, so a list stuck
      // in flight does not hold back the word that the server went quiet.
      readProbeAgainUnlessInFlight(ref, ServiceKey.nzbget);
    },
  );
});
