import 'package:cupola/core/providers/provider_retry.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/music/domain/lidarr_wanted.dart';
import 'package:cupola/features/music/domain/models/lidarr_album.dart';
import 'package:cupola/features/music/domain/models/lidarr_artist.dart';
import 'package:cupola/features/music/data/lidarr_service.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The Lidarr library wall, with a failed fetch allowed to reach the wall.
///
/// See `moviesProvider`: off the swallowing `getArtists` a dark Lidarr read
/// "No items found".
///
/// The one read of the lens's library, as `moviesProvider` is Radarr's:
/// `lidarrKpiLibraryProvider` and `lidarrOverviewArtistsProvider` are names
/// for it.
final musicProvider = FutureProvider<List<LidarrArtist>>((ref) async {
  final service = ref.watch(lidarrServiceProvider);
  return service.getArtistsOrThrow();
}, retry: noProviderRetry);

/// [musicProvider] for one named connection, whatever the lens is on: the library
/// a second Lidarr holds. The lens's own id, and the empty one, read [musicProvider],
/// so a connection's library is downloaded once a session whichever surface
/// asks first. What Home's fold reads for a connection that is not the lens;
/// it used to download that library again every time Home was rebuilt.
final musicForProvider = FutureProvider.family<List<LidarrArtist>, String>((
  ref,
  instanceId,
) {
  final lens = ref.watch(activeInstanceProvider(ServiceKey.lidarr))?.id;
  if (instanceId.isEmpty || instanceId == lens) {
    return ref.watch(musicProvider.future);
  }
  return ref.watch(lidarrServiceForProvider(instanceId)).getArtistsOrThrow();
}, retry: noProviderRetry);

/// Every album the lens's Lidarr holds, for the wall's search to find in.
///
/// Read only while a search is open (nothing on the wall itself shows an
/// album), and let go when it closes, so an album that finished downloading
/// since is read again the next time. A failed read reaches the search, which
/// says so and still finds artists: [musicProvider] is what the wall is. Not
/// retried on its own, as every Lidarr read.
final musicAlbumsProvider = FutureProvider.autoDispose<List<LidarrAlbum>>((
  ref,
) async {
  final service = ref.watch(lidarrServiceProvider);
  return service.getAllAlbumsOrThrow();
}, retry: noProviderRetry);

/// The artist ids Lidarr reports under `wanted/cutoff`.
///
/// Lidarr answers that route with *albums*, so the fold is over `artistId`: an
/// artist with four albums below cutoff is one id, which is the grain this
/// library browses at.
///
/// `getAllCutoff()` answers `[]` on its own failures rather than throwing, so
/// an empty set is "Lidarr had nothing to say" as much as "nothing is below
/// cutoff". A Lidarr that is not answering at all never gets here: the library
/// provider fails first and the wall goes under a fault band.
///
/// Only the ids are read, so the walk does not ask Lidarr to embed the artist
/// in every album.
final lidarrCutoffUnmetArtistIdsProvider = FutureProvider.autoDispose<Set<int>>(
  (ref) async {
    final records = await ref
        .watch(lidarrServiceProvider)
        .getAllCutoff(queryParameters: const {'includeArtist': false});
    return {
      for (final record in records.whereType<Map>())
        if (record['artistId'] case final int id) id,
    };
  },
);

/// The artists Lidarr reports under `wanted/missing`, each with how many of
/// its albums are wanted: released, monitored, nothing on disk.
///
/// The question the Wanted chip asks, and the reason it replaces Missing here:
/// Missing finds the artists with *no* track on disk, so an artist short of 30
/// of its 31 albums sits under Available. Lidarr answers with *albums*, so the
/// fold is over `artistId` (see [lidarrWantedFrom]); the album count is kept
/// because the chip's tiles say it (`3 albums wanted`).
///
/// Unlike its cutoff sibling this one **throws** when Lidarr does not answer:
/// an empty set would say that no artist has a wanted album, which nobody
/// found out. The wall reads the throw as the chip's own failure line. The
/// walk is capped; when it stops short the set is a floor
/// (`MediaBrowseWantedSet.isFloor`), and the figures drawn from it read `50+`.
///
/// Only the ids are read, so the walk does not ask Lidarr to embed the artist
/// in every album. Not retried on its own, as every Lidarr read.
final lidarrWantedArtistIdsProvider =
    FutureProvider.autoDispose<MediaBrowseWantedSet>((ref) async {
      final page = await ref
          .watch(lidarrServiceProvider)
          .getAllMissingPage(queryParameters: const {'includeArtist': false});
      return lidarrWantedFrom(page);
    }, retry: noProviderRetry);
