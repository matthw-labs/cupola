import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import 'package:cupola/core/lifecycle/gated_poll.dart';

import 'package:cupola/core/providers/provider_retry.dart';
import 'package:cupola/core/status/read_clock.dart';

import 'package:cupola/features/services/presentation/services_provider.dart';
import 'package:cupola/features/settings/data/connection_providers.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/transmission/data/transmission_client.dart';
import 'package:cupola/features/transmission/domain/models/transmission_models.dart';

/// Transmission client bound to the current settings.
///
/// Throws if Transmission is not configured; widgets must check
/// `settings.isServiceConfigured(ServiceKey.transmission)` before reading.
///
/// Deliberately **one long-lived client per configuration** rather than one per
/// call. Two pieces of state make that load-bearing: the CSRF session id, which
/// costs an extra round trip to relearn, and the sticky credentials-rejected
/// flag, which is what stops a polling screen from spending the daemon's
/// hundred allowed login failures and locking the user out until they restart
/// it. A fresh client per request would throw both away every tick.
final transmissionClientProvider = _transmission.lens;

final transmissionClientForProvider = _transmission.forConnection;

final _transmission = ConnectionProviders<TransmissionClient>.transport(
  ServiceKey.transmission,
  create: (ref, transport) => TransmissionClient(
    url: transport.url,
    username: transport.usernameOrNull,
    password: transport.secretOrNull,
    certFingerprint: transport.pin,
    accessHeaders: transport.access.headers(),
    onlyAtHome: transport.onlyAtHomeOf(ServiceKey.transmission),
  ),
  close: (client) => client.close(),
);

/// Every torrent the daemon knows about.
///
/// Noted as read (`ReadClock`) right after the answer lands, for the connection
/// this build resolved, so a page that keeps this list under a fault band can
/// say how old it is.
final transmissionTorrentsProvider = FutureProvider<List<TransmissionTorrent>>((
  ref,
) async {
  final client = ref.watch(transmissionClientProvider);
  final noteRead = ref.queueReadNoter(ServiceKey.transmission);
  // Only the queue's poll reads a delta; every other read is the whole list.
  final torrents = await client.torrentsSynced();
  noteRead();
  return torrents;
}, retry: noProviderRetry);

/// Aggregate counters: speeds and torrent counts.
final transmissionStatsProvider = FutureProvider<TransmissionStats>((
  ref,
) async {
  return ref.watch(transmissionClientProvider).stats();
}, retry: noProviderRetry);

/// Daemon settings: version, global limits, turtle mode.
final transmissionSessionProvider = FutureProvider<TransmissionSession>((
  ref,
) async {
  return ref.watch(transmissionClientProvider).session();
}, retry: noProviderRetry);

/// The queue's live refresh, for as long as the queue is the page on screen
/// (`watchWhileLive`): every three seconds, as qBittorrent's, and never over a
/// read still in flight, which a black-holed host would otherwise keep
/// restarting before it could fail. Without it the queue stayed as it was
/// opened, a stopped container's downloads still `Downloading`.
/// The Transmission queue's poll: read by the desktop chrome's stand-aside
/// window (`desktop_downloads_poll.dart`).
const transmissionPollInterval = Duration(seconds: 3);

/// The clock id of the Transmission queue's poll (`PollClock`), public for the
/// desktop chrome's stand-aside list.
const transmissionPollId = 'transmission.queue';

final transmissionPollingProvider = Provider.autoDispose<void>((ref) {
  ref.gatedPoll(
    id: transmissionPollId,
    interval: transmissionPollInterval,
    onTick: () {
      // This read may be a delta: the list's own three-second read, asked for
      // with only what moved, and in full every half minute.
      ref.read(transmissionClientProvider).allowDeltaRead();
      ref.readAgainUnlessInFlight([
        transmissionTorrentsProvider,
        transmissionStatsProvider,
        transmissionSessionProvider,
      ]);
      // The page's band reads the probe: asked on its own, so a list stuck
      // in flight does not hold back the word that the server went quiet.
      readProbeAgainUnlessInFlight(ref, ServiceKey.transmission);
    },
  );
});

/// The one torrent the detail page shows, out of the list the queue already
/// holds: the page's own summary takes no per-torrent read of its own, and
/// the daemon's `torrent-get` answers the whole list in one round trip. The
/// Files and Trackers tabs are the exception, each with its own one-id read
/// above.
///
/// Null when the daemon no longer holds it (removed from elsewhere), which the
/// page reads as "gone" rather than as a failure. Keyed by `rpcId`: a hash, or
/// the session id for a torrent that has none yet.
///
/// The hash is matched without regard to case, because a deep link is written
/// by hand or copied out of another client, and Transmission reports hashes
/// lower case.
final transmissionTorrentProvider =
    FutureProvider.family<TransmissionTorrent?, String>((ref, id) async {
      final torrents = await ref.watch(transmissionTorrentsProvider.future);
      final wanted = id.trim().toLowerCase();
      for (final torrent in torrents) {
        if (torrent.rpcId.toLowerCase() == wanted) return torrent;
      }
      return null;
    }, retry: noProviderRetry);

/// One torrent's files, read only by its page's Files tab.
///
/// A per-torrent `torrent-get` for this one id, never part of the list poll:
/// the queue's three-second tick reads the queue, and this answers only
/// while the torrent page is the page on screen and its Files tab is the tab
/// read. `retry: noProviderRetry`, as every provider derived from the list's
/// read carries it.
final transmissionTorrentFilesProvider =
    FutureProvider.family<List<TransmissionTorrentFile>, String>((
      ref,
      id,
    ) async {
      return ref.watch(transmissionClientProvider).torrentFiles(id);
    }, retry: noProviderRetry);

/// One torrent's tracker statistics, read only by its page's Trackers tab.
///
/// The same per-torrent read shape as [transmissionTorrentFilesProvider]:
/// one id, the `trackerStats` field, and no part in the list poll.
final transmissionTorrentTrackersProvider =
    FutureProvider.family<List<TransmissionTrackerStat>, String>((
      ref,
      id,
    ) async {
      return ref.watch(transmissionClientProvider).torrentTrackers(id);
    }, retry: noProviderRetry);

/// One torrent's own live refresh, while its page is the page on screen.
///
/// The list's poll is gated off under a pushed page, so without this the detail
/// would be frozen at the answer it opened with. It reads the list again, and
/// the files and trackers only this page shows, never over a request still in
/// flight, for the reason the queue's tick states.
final transmissionDetailPollingProvider = Provider.autoDispose
    .family<void, String>((ref, id) {
      ref.gatedPoll(
        id: 'transmission.detail.$id',
        interval: transmissionPollInterval,
        onTick: () => ref.readAgainUnlessInFlight([
          transmissionTorrentsProvider,
          transmissionTorrentFilesProvider(id),
          transmissionTorrentTrackersProvider(id),
        ]),
      );
    });

/// The torrents a person has selected on the queue, by [rpcId].
///
/// Auto-disposed with the queue page, like qBittorrent's: a selection belongs to
/// the list it was made in, and coming back to the tab starts from nothing
/// selected rather than from a set whose rows may be gone.
/// Keyed by the active instance id, so a selection made on one daemon never
/// reads as a selection on another when the lens moves in place.
final selectedTransmissionIdsProvider = StateProvider.autoDispose
    .family<Set<String>, String>((ref, instanceId) => {});
