import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/home/domain/continue_watching.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/stream/domain/models/stream_item.dart';

/// The words of the Home's Continue watching.
void main() {
  StreamItem item({
    required String title,
    String? subtitle,
    StreamItemKind kind = StreamItemKind.episode,
    int? year,
    int? runtimeMs,
    int? resumeOffsetMs,
  }) => StreamItem(
    id: title,
    title: title,
    subtitle: subtitle,
    kind: kind,
    posterPath: null,
    year: year,
    runtimeMs: runtimeMs,
    isPlayed: false,
    resumeOffsetMs: resumeOffsetMs,
    unplayedChildCount: null,
    seasonNumber: kind == StreamItemKind.episode ? 2 : null,
    episodeNumber: kind == StreamItemKind.episode ? 3 : null,
  );

  // Jellyfin's episode: the series and its code in the subtitle.
  final jellyfinEpisode = item(
    title: 'The Second Cycle',
    subtitle: 'Cosmos Laundromat\u00A0· S2\u00A0E3',
    runtimeMs: 1500000,
    resumeOffsetMs: 1200000,
  );
  // Plex's: the series alone.
  final plexEpisode = item(
    title: 'The Second Cycle',
    subtitle: 'Cosmos Laundromat',
  );
  final movie = item(
    title: 'Sintel',
    kind: StreamItemKind.movie,
    year: 2010,
    runtimeMs: 900000,
    resumeOffsetMs: 300000,
  );

  test('an episode is called by its series, and says its code and name', () {
    for (final item in [jellyfinEpisode, plexEpisode]) {
      expect(resumeTitle(item), 'Cosmos Laundromat');
      expect(resumeDetail(item), 'S2\u00A0E3\u00A0· The Second Cycle');
    }
  });

  test('a movie by its title, then its year', () {
    expect(resumeTitle(movie), 'Sintel');
    expect(resumeDetail(movie), '2010');
  });

  test('how long is left, only when both halves are known', () {
    expect(resumeLeft(jellyfinEpisode), '5\u00A0min left');
    expect(resumeLeft(movie), '10\u00A0min left');
    expect(resumeLeft(plexEpisode), isNull);
  });

  group('sameResumeTitle', () {
    StreamItem episode({
      required String series,
      int season = 2,
      int number = 3,
    }) => StreamItem(
      id: '$series-$season-$number',
      title: 'The Second Cycle',
      subtitle: series,
      kind: StreamItemKind.episode,
      posterPath: null,
      year: null,
      runtimeMs: 1500000,
      isPlayed: false,
      resumeOffsetMs: 1200000,
      unplayedChildCount: null,
      seasonNumber: season,
      episodeNumber: number,
    );

    StreamItem movie({
      String title = 'Sintel',
      int? year = 2010,
      StreamExternalIds ids = StreamExternalIds.none,
    }) => StreamItem(
      id: title,
      title: title,
      subtitle: null,
      kind: StreamItemKind.movie,
      posterPath: null,
      year: year,
      runtimeMs: 900000,
      isPlayed: false,
      resumeOffsetMs: 300000,
      unplayedChildCount: null,
      externalIds: ids,
    );

    test('a shared id that agrees is the same title, whatever the names', () {
      expect(
        sameResumeTitle(
          movie(ids: const StreamExternalIds(tmdb: '45745')),
          movie(
            title: 'Sintel (Director Cut)',
            year: null,
            ids: const StreamExternalIds(tmdb: ' 45745 '),
          ),
        ),
        isTrue,
      );
      expect(
        sameResumeTitle(
          movie(ids: const StreamExternalIds(imdb: 'tt1449996')),
          movie(
            title: 'Other',
            year: 1999,
            ids: const StreamExternalIds(imdb: 'TT1449996'),
          ),
        ),
        isTrue,
      );
    });

    test('one disagreeing id is a different title, whatever else agrees', () {
      expect(
        sameResumeTitle(
          movie(
            ids: const StreamExternalIds(tmdb: '45745', imdb: 'tt1'),
          ),
          movie(
            ids: const StreamExternalIds(tmdb: '45745', imdb: 'tt2'),
          ),
        ),
        isFalse,
      );
    });

    test('an episode without a shared id: same series, number and season', () {
      expect(
        sameResumeTitle(
          episode(series: 'Cosmos  Laundromat'),
          episode(series: ' cosmos laundromat '),
        ),
        isTrue,
      );
      expect(
        sameResumeTitle(
          episode(series: 'Cosmos Laundromat'),
          episode(series: 'Cosmos Laundromat', number: 4),
        ),
        isFalse,
      );
      expect(
        sameResumeTitle(
          episode(series: 'Cosmos Laundromat'),
          episode(series: 'Spring'),
        ),
        isFalse,
      );
    });

    test('a curly and a straight apostrophe are the same movie, same year', () {
      expect(
        sameResumeTitle(
          movie(title: 'Ocean\u2019s Eleven', year: 2001),
          movie(title: "Ocean's Eleven", year: 2001),
        ),
        isTrue,
      );
    });

    test('the same title with different years is not the same movie', () {
      expect(
        sameResumeTitle(
          movie(title: 'Ocean\u2019s Eleven', year: 2001),
          movie(title: "Ocean's Eleven", year: 1960),
        ),
        isFalse,
      );
    });

    test('a movie without a shared id: same title and the same year', () {
      expect(sameResumeTitle(movie(), movie()), isTrue);
      expect(sameResumeTitle(movie(), movie(year: null)), isFalse);
      expect(sameResumeTitle(movie(), movie(title: 'Sintel 2')), isFalse);
    });

    test('different kinds are never the same', () {
      expect(sameResumeTitle(movie(), episode(series: 'Sintel')), isFalse);
    });
  });

  group('mergeResumeRows', () {
    ResumeRow rowOf(ServiceKey service, String instanceId, StreamItem item) => (
      service: service,
      instanceId: instanceId,
      connectionName: null,
      item: item,
      also: const <ResumeCopy>[],
    );

    StreamItem episode({required String id, DateTime? played, int? offset}) =>
        StreamItem(
          id: id,
          title: 'The Second Cycle',
          subtitle: 'Cosmos Laundromat',
          kind: StreamItemKind.episode,
          posterPath: null,
          year: null,
          runtimeMs: 1500000,
          isPlayed: false,
          resumeOffsetMs: offset ?? 1200000,
          unplayedChildCount: null,
          seasonNumber: 2,
          episodeNumber: 3,
          lastPlayedAt: played,
        );

    StreamItem movie({
      required String id,
      required String title,
      DateTime? played,
    }) => StreamItem(
      id: id,
      title: title,
      subtitle: null,
      kind: StreamItemKind.movie,
      posterPath: null,
      year: 2001,
      runtimeMs: 900000,
      isPlayed: false,
      resumeOffsetMs: 300000,
      unplayedChildCount: null,
      lastPlayedAt: played,
    );

    final jellyfinAt = DateTime.utc(2026, 12, 3, 20);
    final embyAt = DateTime.utc(2026, 12, 4, 9);
    final plexAt = DateTime.utc(2026, 12, 1);

    test(
      'the same episode on three servers is one row, showing the most recent, '
      'with the other two as its copies',
      () {
        final merged = mergeResumeRows([
          rowOf(
            ServiceKey.jellyfin,
            'jf',
            episode(id: 'j', played: jellyfinAt),
          ),
          rowOf(ServiceKey.emby, 'emby', episode(id: 'e', played: embyAt)),
          rowOf(ServiceKey.plex, 'plex', episode(id: 'p', played: plexAt)),
        ]);

        expect(merged, hasLength(1));
        expect(merged.single.instanceId, 'emby');
        expect(merged.single.item.id, 'e');
        expect(merged.single.also.map((c) => c.instanceId), ['jf', 'plex']);
      },
    );

    test('two rows of one connection never merge', () {
      final merged = mergeResumeRows([
        rowOf(ServiceKey.jellyfin, 'jf', episode(id: 'a', played: jellyfinAt)),
        rowOf(ServiceKey.jellyfin, 'jf', episode(id: 'b', played: embyAt)),
      ]);

      expect(merged.map((row) => row.item.id), ['b', 'a']);
      expect(merged.every((row) => row.also.isEmpty), isTrue);
    });

    test('a copy that disagrees with a member joins no group, even when it '
        'matches the first member by title', () {
      StreamItem titled(String id, String? tmdb, DateTime? played) =>
          StreamItem(
            id: id,
            title: 'Sintel',
            subtitle: null,
            kind: StreamItemKind.movie,
            posterPath: null,
            year: 2010,
            runtimeMs: 900000,
            isPlayed: false,
            resumeOffsetMs: 300000,
            unplayedChildCount: null,
            lastPlayedAt: played,
            externalIds: StreamExternalIds(tmdb: tmdb),
          );
      // A has no provider id, so B (TMDB 1) joins A by title and year.
      // C (TMDB 2) matches A the same way, but B and C disagree on TMDB:
      // they are different titles, and C must not hide behind A's group.
      final merged = mergeResumeRows([
        rowOf(ServiceKey.jellyfin, 'jf', titled('a', null, jellyfinAt)),
        rowOf(ServiceKey.emby, 'emby', titled('b', '1', embyAt)),
        rowOf(ServiceKey.plex, 'plex', titled('c', '2', plexAt)),
      ]);

      expect(merged, hasLength(2));
      expect(merged.first.item.id, 'b');
      expect(merged.first.also.map((copy) => copy.instanceId), ['jf']);
      expect(merged.last.item.id, 'c');
      expect(merged.last.also, isEmpty);
    });

    test(
      'groups are ordered by their shown copy, newest first, across servers',
      () {
        final merged = mergeResumeRows([
          rowOf(
            ServiceKey.plex,
            'plex',
            movie(id: 'old', title: 'Old', played: plexAt),
          ),
          rowOf(
            ServiceKey.jellyfin,
            'jf',
            movie(id: 'new', title: 'New', played: embyAt),
          ),
          rowOf(
            ServiceKey.emby,
            'emby',
            movie(id: 'mid', title: 'Mid', played: jellyfinAt),
          ),
        ]);

        expect(merged.map((row) => row.item.id), ['new', 'mid', 'old']);
      },
    );

    test('a group with an undated copy shows the copy furthest in', () {
      final merged = mergeResumeRows([
        rowOf(
          ServiceKey.jellyfin,
          'jf',
          episode(id: 'j', played: jellyfinAt, offset: 300000),
        ),
        rowOf(ServiceKey.emby, 'emby', episode(id: 'e', offset: 900000)),
      ]);

      expect(merged.single.item.id, 'e');
      expect(merged.single.also.single.instanceId, 'jf');
    });

    test('undated groups keep their input order after the dated ones', () {
      final merged = mergeResumeRows([
        rowOf(ServiceKey.plex, 'plex', movie(id: 'u1', title: 'Undated one')),
        rowOf(
          ServiceKey.jellyfin,
          'jf',
          movie(id: 'd', title: 'Dated', played: embyAt),
        ),
        rowOf(ServiceKey.emby, 'emby', movie(id: 'u2', title: 'Undated two')),
      ]);

      expect(merged.map((row) => row.item.id), ['d', 'u1', 'u2']);
    });
  });
}
