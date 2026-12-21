import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import 'package:cupola/core/lifecycle/gated_poll.dart';
import 'package:cupola/core/providers/provider_retry.dart';
import 'package:cupola/core/status/read_clock.dart';
import 'package:cupola/features/deluge/data/deluge_client.dart';
import 'package:cupola/features/deluge/domain/models/deluge_models.dart';
import 'package:cupola/features/services/presentation/services_provider.dart';
import 'package:cupola/features/settings/data/connection_providers.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// Deluge client bound to the current settings.
///
/// Throws if Deluge is not configured; widgets must check
/// `settings.isServiceConfigured(ServiceKey.deluge)` before reading.
///
/// Deliberately **one long-lived client per configuration** rather than one per
/// call. It holds the session cookie, which costs a sign-in to replace, the
/// refused-password flag, which keeps a polling screen from sending a wrong
/// password every three seconds, and what it has seen each torrent do.
final delugeClientProvider = _deluge.lens;

final delugeClientForProvider = _deluge.forConnection;

final _deluge = ConnectionProviders<DelugeClient>.transport(
  ServiceKey.deluge,
  create: (ref, transport) => DelugeClient(
    url: transport.url,
    password: transport.secretOrNull,
    certFingerprint: transport.pin,
    accessHeaders: transport.access.headers(),
    onlyAtHome: transport.onlyAtHomeOf(ServiceKey.deluge),
  ),
  close: (client) => client.close(),
);

/// One read of the daemon: every torrent, its own figures and its labels, all
/// from the one `web.update_ui` answer. **The provider to drop** when any of
/// them should be read again; the ones below only look into it.
///
/// Noted as read (`ReadClock`) right after the answer lands, for the connection
/// this build resolved, so a page that keeps this list under a fault band can
/// say how old it is.
final delugeSnapshotProvider = FutureProvider<DelugeSnapshot>((ref) async {
  final client = ref.watch(delugeClientProvider);
  final noteRead = ref.queueReadNoter(ServiceKey.deluge);
  final snapshot = await client.snapshot();
  noteRead();
  return snapshot;
}, retry: noProviderRetry);

/// Every torrent the daemon knows about.
final delugeTorrentsProvider = FutureProvider<List<DelugeTorrent>>(
  (ref) async => (await ref.watch(delugeSnapshotProvider.future)).torrents,
  retry: noProviderRetry,
);

/// The daemon's speeds, connections and free space.
final delugeStatsProvider = FutureProvider<DelugeStats>(
  (ref) async => (await ref.watch(delugeSnapshotProvider.future)).stats,
  retry: noProviderRetry,
);

/// The daemon's settings: version, global limits, queue rules.
final delugeSessionProvider = FutureProvider<DelugeSession>(
  (ref) => ref.watch(delugeClientProvider).session(),
  retry: noProviderRetry,
);

/// What this run of the daemon has moved, read by the Overview only.
final delugeSessionTotalsProvider =
    FutureProvider.autoDispose<DelugeSessionTotals>(
      (ref) => ref.watch(delugeClientProvider).sessionTotals(),
      retry: noProviderRetry,
    );

/// How often the queue is read again while it is the page on screen: every
/// three seconds, as the other torrent clients', and never over a read still
/// in flight, which a black-holed host would otherwise keep restarting before
/// it could fail.
const delugePollInterval = Duration(seconds: 3);

/// The clock id of the Deluge queue's poll (`PollClock`).
const delugePollId = 'deluge.queue';

final delugePollingProvider = Provider.autoDispose<void>((ref) {
  ref.gatedPoll(
    id: delugePollId,
    interval: delugePollInterval,
    onTick: () {
      // Not the settings: nothing moves them but a person, and they cost
      // three requests of their own.
      ref.readAgainUnlessInFlight([
        delugeSnapshotProvider,
        delugeSessionTotalsProvider,
      ]);
      // The page's band reads the probe: asked on its own, so a list stuck
      // in flight does not hold back the word that the server went quiet.
      readProbeAgainUnlessInFlight(ref, ServiceKey.deluge);
    },
  );
});

/// The one torrent the detail page shows, out of the list the queue already
/// holds. The Files and Trackers tabs are the exception, each with its own
/// one-torrent read below.
///
/// Null when the daemon no longer holds it (removed from elsewhere), which the
/// page reads as "gone" rather than as a failure. The hash is matched without
/// regard to case, because a deep link is written by hand or copied out of
/// another client.
final delugeTorrentProvider = FutureProvider.family<DelugeTorrent?, String>((
  ref,
  hash,
) async {
  final torrents = await ref.watch(delugeTorrentsProvider.future);
  final wanted = hash.trim().toLowerCase();
  for (final torrent in torrents) {
    if (torrent.hash.toLowerCase() == wanted) return torrent;
  }
  return null;
}, retry: noProviderRetry);

/// One torrent's files, read only by its page's Files tab.
final delugeTorrentFilesProvider =
    FutureProvider.family<List<DelugeTorrentFile>, String>(
      (ref, hash) => ref.watch(delugeClientProvider).torrentFiles(hash),
      retry: noProviderRetry,
    );

/// One torrent's trackers, read only by its page's Trackers tab.
final delugeTorrentTrackersProvider =
    FutureProvider.family<List<DelugeTracker>, String>(
      (ref, hash) => ref.watch(delugeClientProvider).torrentTrackers(hash),
      retry: noProviderRetry,
    );

/// One torrent's own live refresh, while its page is the page on screen.
///
/// The list's poll is gated off under a pushed page, so without this the detail
/// would be frozen at the answer it opened with. It reads the list again, and
/// the files and trackers only this page shows, never over a request still in
/// flight, for the reason the queue's tick states.
final delugeDetailPollingProvider = Provider.autoDispose.family<void, String>((
  ref,
  hash,
) {
  ref.gatedPoll(
    id: 'deluge.detail.$hash',
    interval: delugePollInterval,
    onTick: () => ref.readAgainUnlessInFlight([
      delugeSnapshotProvider,
      delugeTorrentFilesProvider(hash),
      delugeTorrentTrackersProvider(hash),
    ]),
  );
});

/// The torrents a person has selected on the queue, by hash.
///
/// Auto-disposed with the queue page, like the other torrent clients': a
/// selection belongs to the list it was made in. Keyed by the active instance
/// id, so a selection made on one daemon never reads as a selection on another
/// when the lens moves in place.
final selectedDelugeHashesProvider = StateProvider.autoDispose
    .family<Set<String>, String>((ref, instanceId) => {});
