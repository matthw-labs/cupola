import 'package:cupola/core/status/arr_queue_snapshot.dart';
import 'package:cupola/features/readarr/domain/models/readarr_models.dart';

/// Resolves the badge status for a Readarr author.
///
/// The author is Readarr's library entity, as the artist is Lidarr's, so this
/// is the same shape as `lidarrArtistStatus`: the availability is the author's
/// own book counts, and a queue entry, when there is one, says what is in
/// flight over them.
///
/// [queueUnknown] as in `lidarrArtistStatus`: `!snapshot.isWhole`, so an author
/// with nothing on disk is not read `Missing` while the queue could not be
/// read.
MediaStatusInfo readarrAuthorStatus(
  ReadarrAuthor author, {
  ArrQueueEntry? queueEntry,
  bool queueUnknown = false,
}) {
  return mediaStatusFromQueue(
    availability: readarrAuthorAvailability(author),
    monitored: author.monitored,
    queueEntry: queueEntry,
    queueUnknown: queueUnknown,
  );
}

/// What an author's own counts say is on disk.
///
/// A record Readarr sent without its `statistics` is [MediaAvailability.unknown]
/// and not empty: the count is missing, not zero. An author with no tracked
/// book is [MediaAvailability.unavailable] rather than missing, as an artist
/// with no album is on Lidarr's wall: nothing is expected, so nothing is short.
MediaAvailability readarrAuthorAvailability(ReadarrAuthor author) {
  if (!author.hasStatistics) return MediaAvailability.unknown;

  if (author.bookCount <= 0) {
    return author.bookFileCount > 0
        ? MediaAvailability.available
        : MediaAvailability.unavailable;
  }

  return availabilityFromCounts(
    fileCount: author.bookFileCount,
    totalCount: author.bookCount,
  );
}
