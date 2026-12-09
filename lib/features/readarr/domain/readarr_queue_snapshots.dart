import 'package:cupola/core/status/arr_queue_snapshot.dart';

/// Readarr's queue indexed two ways.
///
/// A queue record names a book, while the Authors wall and the Overview badge
/// authors, so the same fetch is indexed by both. Readarr makes this cheap:
/// every queue record already embeds its `book` and its `author` (which is why
/// `ReadarrService.getQueuePage` is overridden to ask for them), so unlike
/// Lidarr's album-to-artist fold there is no second request here.
class ReadarrQueueSnapshots {
  final ArrQueueSnapshot byBook;
  final ArrQueueSnapshot byAuthor;

  const ReadarrQueueSnapshots({required this.byBook, required this.byAuthor});

  /// A queue that answered with nothing in it.
  static const ReadarrQueueSnapshots empty = ReadarrQueueSnapshots(
    byBook: ArrQueueSnapshot.empty,
    byAuthor: ArrQueueSnapshot.empty,
  );

  /// A queue nobody could read, both ways: see [ArrQueueSnapshot.unknown].
  static const ReadarrQueueSnapshots unknown = ReadarrQueueSnapshots(
    byBook: ArrQueueSnapshot.unknown,
    byAuthor: ArrQueueSnapshot.unknown,
  );

  /// A queue read that failed with [error], both ways.
  factory ReadarrQueueSnapshots.failed(Object? error) => ReadarrQueueSnapshots(
    byBook: ArrQueueSnapshot.failed(error),
    byAuthor: ArrQueueSnapshot.failed(error),
  );

  /// This reading kept, both ways, after a later read failed with [error]:
  /// see [ArrQueueSnapshot.staleAfter].
  ReadarrQueueSnapshots staleAfter(Object? error) => ReadarrQueueSnapshots(
    byBook: byBook.staleAfter(error),
    byAuthor: byAuthor.staleAfter(error),
  );
}
