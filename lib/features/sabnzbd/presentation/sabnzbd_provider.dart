import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart'; // ignore: implementation_imports

import 'package:cupola/core/lifecycle/gated_poll.dart';

import 'package:cupola/core/providers/provider_retry.dart';
import 'package:cupola/core/status/read_clock.dart';
import 'package:cupola/features/sabnzbd/data/sabnzbd_client.dart';
import 'package:cupola/features/sabnzbd/domain/models/sabnzbd_models.dart';
import 'package:cupola/features/services/presentation/services_provider.dart';
import 'package:cupola/features/settings/data/connection_providers.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// SABnzbd client bound to the current settings.
///
/// Throws if SABnzbd is not configured; widgets must check
/// `settings.isServiceConfigured(ServiceKey.sabnzbd)` before reading.
final sabnzbdClientProvider = _sabnzbd.lens;

final sabnzbdClientForProvider = _sabnzbd.forConnection;

final _sabnzbd = ConnectionProviders<SabnzbdClient>.transport(
  ServiceKey.sabnzbd,
  create: (ref, transport) => SabnzbdClient(
    url: transport.url,
    apiKey: transport.apiKey,
    certFingerprint: transport.pin,
    accessHeaders: transport.access.headers(),
    onlyAtHome: transport.onlyAtHomeOf(ServiceKey.sabnzbd),
  ),
  close: (client) => client.close(),
);

/// The current download queue.
///
/// All four reads below carry `retry: noProviderRetry`, for the reason
/// [nzbgetStatusProvider] states: the default retry holds the future through
/// ten backing-off attempts, so a dark SABnzbd is a spinner for forty seconds
/// instead of an unreachable band with a Retry on it.
///
/// **The whole queue**, not the client's default page. The Queue tab draws
/// every job, and the Overview, the readout band and the dashboard card count
/// from this same answer, so one request serves all of them and none can
/// disagree with another about how deep the queue is.
///
/// Noted as read (`ReadClock`) right after the answer lands, for the connection
/// this build resolved, so a page that keeps this queue under a fault band can
/// say how old it is.
final sabnzbdQueueProvider = FutureProvider<SabnzbdQueue>((ref) async {
  final client = ref.watch(sabnzbdClientProvider);
  final noteRead = ref.queueReadNoter(ServiceKey.sabnzbd);
  final queue = await client.getQueue(limit: SabnzbdClient.wholeQueue);
  noteRead();
  return queue;
}, retry: noProviderRetry);

/// Recent completed/failed downloads.
/// How many jobs the History tab asks for: SABnzbd's most recent, and the tab
/// says so when the page comes back full, rather than reading as the whole
/// history.
const sabnzbdHistoryTabLimit = 20;

final sabnzbdHistoryProvider = FutureProvider<List<SabnzbdHistorySlot>>((
  ref,
) async {
  return ref
      .watch(sabnzbdClientProvider)
      .getHistory(limit: sabnzbdHistoryTabLimit);
}, retry: noProviderRetry);

/// Aggregate transfer statistics (total downloaded, etc.).
final sabnzbdServerStatsProvider = FutureProvider<SabnzbdServerStats>((
  ref,
) async {
  return ref.watch(sabnzbdClientProvider).getServerStats();
}, retry: noProviderRetry);

final sabnzbdServersProvider = FutureProvider<List<SabnzbdServerConfig>>((
  ref,
) async {
  return ref.watch(sabnzbdClientProvider).getServers();
}, retry: noProviderRetry);

/// The configured RSS feeds, for the Feeds tab.
final sabnzbdFeedsProvider = FutureProvider<List<SabnzbdFeed>>((ref) async {
  return ref.watch(sabnzbdClientProvider).getFeeds();
}, retry: noProviderRetry);

/// The configured categories, for the add-NZB dialog.
final sabnzbdCategoriesProvider = FutureProvider<List<String>>((ref) async {
  return ref.watch(sabnzbdClientProvider).getCategories();
}, retry: noProviderRetry);

/// The queue rows a long press selected, by NZO id.
///
/// The same shape NZBGet's `selectedNzbgetIdsProvider` has, because the
/// selection bar is the same bar. Keyed by the active instance id, so a
/// selection made on one connection never reads as a selection on another
/// when the lens moves in place.
final selectedSabnzbdIdsProvider = StateProvider.autoDispose
    .family<Set<String>, String>((ref, instanceId) => const {});

/// The queue's live refresh, for as long as the queue is the page on screen
/// (`watchWhileLive`): every three seconds, as qBittorrent's, and never over a
/// read still in flight, which a black-holed host would otherwise keep
/// restarting before it could fail. Without it the queue stayed as it was
/// opened, a stopped container's downloads still `Downloading`.
/// The SABnzbd queue's poll: read by the desktop chrome's stand-aside window
/// (`desktop_downloads_poll.dart`).
const sabnzbdPollInterval = Duration(seconds: 3);

/// The clock id of the SABnzbd queue's poll (`PollClock`), public for the
/// desktop chrome's stand-aside list.
const sabnzbdPollId = 'sabnzbd.queue';

final sabnzbdPollingProvider = Provider.autoDispose<void>((ref) {
  ref.gatedPoll(
    id: sabnzbdPollId,
    interval: sabnzbdPollInterval,
    onTick: () {
      ref.readAgainUnlessInFlight([sabnzbdQueueProvider]);
      // The page's band reads the probe: asked on its own, so a list stuck
      // in flight does not hold back the word that the server went quiet.
      readProbeAgainUnlessInFlight(ref, ServiceKey.sabnzbd);
    },
  );
});
