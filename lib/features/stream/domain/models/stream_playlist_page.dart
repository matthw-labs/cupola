/// One page of a playlist's entries, in the playlist's own order, with the
/// server's accounting kept beside the rows.
///
/// The playlist page is the one surface where order is the fact being read:
/// a library page may be sorted any way the reader picks, but entry 7 of a
/// playlist is entry 7 whoever asks. So a page here carries what a bare list
/// cannot say:
///
///  * whether the read failed ([outcome]), because an empty list from a
///    server that did not answer must never read as an empty playlist;
///  * how many entries the playlist holds in total ([totalCount]), when the
///    server said, because a paged first page is a floor (`50+`), not a
///    total, and a count nobody could read is unknown, never zero;
///  * where the next page starts ([nextStartIndex]), counted from the rows
///    the server sent, for the reason `StreamLibraryPage` gives.
///
/// The failure carries the error that caused it ([failure]), so the page can
/// hand the classification the words it already has (a refused key, a gateway
/// in front of the server) rather than a generic one.
library;

import 'package:flutter/foundation.dart';

import 'package:cupola/features/stream/domain/models/stream_item.dart';
import 'package:cupola/features/stream/domain/models/stream_library_page.dart'
    show StreamPageOutcome;

@immutable
class StreamPlaylistPage {
  final List<StreamItem> items;

  /// Where the next request must start, by the server's row count.
  final int nextStartIndex;

  /// Whether another request would return anything.
  final bool hasMore;

  /// How many entries the playlist holds, as the server counted it, or null
  /// when it did not say. Null is unknown: the header reads an em dash, or a
  /// floor from the rows already fetched while more are coming, never 0.
  final int? totalCount;

  final StreamPageOutcome outcome;

  /// The failure behind a [StreamPageOutcome.failed] page, kept so the
  /// surface can classify it. Null on every other outcome.
  final Object? failure;

  const StreamPlaylistPage({
    required this.items,
    required this.nextStartIndex,
    required this.hasMore,
    this.totalCount,
    this.outcome = StreamPageOutcome.ok,
  }) : failure = null;

  const StreamPlaylistPage.failed({
    required int startIndex,
    required Object error,
  }) : items = const [],
       nextStartIndex = startIndex,
       hasMore = false,
       totalCount = null,
       outcome = StreamPageOutcome.failed,
       failure = error;

  const StreamPlaylistPage.empty({int startIndex = 0})
    : items = const [],
      nextStartIndex = startIndex,
      hasMore = false,
      totalCount = 0,
      outcome = StreamPageOutcome.ok,
      failure = null;

  bool get failed => outcome == StreamPageOutcome.failed;
}
