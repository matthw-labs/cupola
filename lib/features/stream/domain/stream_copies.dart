/// One title in more than one library of a media server: the film in the HD
/// library and in the 4K one, the series split between two.
///
/// Every library is right about what it holds, so the page says all of it and
/// Play has one to open. Pure and top-level, like the matcher it follows
/// (`stream_external_match.dart`).
library;

import 'package:flutter/foundation.dart';

import 'package:cupola/features/stream/domain/models/stream_item.dart';

/// [copies] of one title in the order Play prefers them: the one the viewer is
/// partway in, since a better picture that starts over is not a resume, then
/// the better picture, then as the server listed them.
List<StreamItem> streamCopiesInPlayOrder(Iterable<StreamItem> copies) {
  final ordered = copies.toList();
  // Stable, so equals keep the server's order.
  mergeSort(
    ordered,
    compare: (a, b) {
      if (a.isInProgress != b.isInProgress) return a.isInProgress ? -1 : 1;
      return StreamVideo.compare(b.video, a.video);
    },
  );
  // Watched in one library is watched: two libraries on different metadata
  // agents keep a viewer's history apart. Not so a series, whose libraries may
  // hold different seasons: its episodes say.
  final first = ordered.firstOrNull;
  if (first != null &&
      first.kind != StreamItemKind.series &&
      !first.isInProgress &&
      !first.isPlayed &&
      ordered.any((copy) => copy.isPlayed)) {
    ordered.first = first.copyWith(isPlayed: true);
  }
  return ordered;
}

/// The episodes of a series whose seasons are in several [libraries]: each one
/// once, as the copy Play would open. An episode the server has not numbered
/// cannot be told from another library's and stays as it is.
List<StreamItem> mergeStreamEpisodes(List<List<StreamItem>> libraries) {
  if (libraries.length == 1) return libraries.single;
  final numbered = <(int, int), List<StreamItem>>{};
  final rest = <StreamItem>[];
  for (final episode in libraries.expand((episodes) => episodes)) {
    if ((episode.seasonNumber, episode.episodeNumber) case (
      final int season,
      final int number,
    )) {
      numbered.putIfAbsent((season, number), () => []).add(episode);
    } else {
      rest.add(episode);
    }
  }
  return [
    for (final copies in numbered.values) streamCopiesInPlayOrder(copies).first,
    ...rest,
  ];
}
