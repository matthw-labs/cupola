import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/stream/domain/models/stream_item.dart';
import 'package:cupola/features/stream/domain/stream_copies.dart';

const _hd = StreamVideo(width: 1920, height: 800);
const _uhd = StreamVideo(width: 3840, height: 1600);

StreamItem _copy(
  String id, {
  StreamVideo? video,
  StreamItemKind kind = StreamItemKind.movie,
  int? season,
  int? number,
  bool played = false,
  int? resumeMs,
}) => StreamItem(
  id: id,
  title: 'The Matrix',
  subtitle: null,
  kind: kind,
  posterPath: null,
  year: 1999,
  runtimeMs: 8160000,
  isPlayed: played,
  resumeOffsetMs: resumeMs,
  unplayedChildCount: null,
  video: video,
  seasonNumber: season,
  episodeNumber: number,
);

List<String> _ids(List<StreamItem> items) => [
  for (final item in items) item.id,
];

void main() {
  group('streamCopiesInPlayOrder', () {
    test('the better picture first, whichever the server lists first', () {
      final hd = _copy('hd', video: _hd);
      final uhd = _copy('uhd', video: _uhd);

      expect(_ids(streamCopiesInPlayOrder([hd, uhd])), ['uhd', 'hd']);
      expect(_ids(streamCopiesInPlayOrder([uhd, hd])), ['uhd', 'hd']);
    });

    test('at one resolution the one with a dynamic range, and equals as the '
        'server lists them', () {
      final copies = [
        _copy('unknown'),
        _copy('sdr', video: _uhd),
        _copy('again', video: _uhd),
        _copy(
          'hdr',
          video: const StreamVideo(width: 3840, height: 2160, range: 'HDR10'),
        ),
      ];

      expect(_ids(streamCopiesInPlayOrder(copies)), [
        'hdr',
        'sdr',
        'again',
        'unknown',
      ]);
    });

    test('the copy the viewer is partway in comes before a better one', () {
      final copies = streamCopiesInPlayOrder([
        _copy('uhd', video: _uhd, played: true),
        _copy('hd', video: _hd, resumeMs: 600000),
      ]);

      expect(_ids(copies), ['hd', 'uhd']);
      expect(copies.first.isInProgress, isTrue);
    });

    test('watched in one library is watched', () {
      final copies = streamCopiesInPlayOrder([
        _copy('hd', video: _hd, played: true),
        _copy('uhd', video: _uhd),
      ]);

      expect(copies.first.id, 'uhd');
      expect(copies.first.isPlayed, isTrue);
      expect(copies.first.video, _uhd);
    });

    test('but not for a series, whose libraries hold different seasons', () {
      final copies = streamCopiesInPlayOrder([
        _copy('first', kind: StreamItemKind.series),
        _copy('second', kind: StreamItemKind.series, played: true),
      ]);

      expect(copies.first.id, 'first');
      expect(copies.first.isPlayed, isFalse);
    });
  });

  group('mergeStreamEpisodes', () {
    StreamItem episode(
      String id,
      int? season,
      int? number, {
      StreamVideo? video,
    }) => _copy(
      id,
      kind: StreamItemKind.episode,
      season: season,
      number: number,
      video: video,
    );

    test('every library\'s episodes, each once and from the better copy', () {
      final merged = mergeStreamEpisodes([
        [episode('a1', 1, 1, video: _hd), episode('a2', 1, 2, video: _hd)],
        [episode('b2', 1, 2, video: _uhd), episode('b3', 2, 1, video: _uhd)],
      ]);

      expect(_ids(merged), ['a1', 'b2', 'b3']);
    });

    test('one without a number is nobody else\'s', () {
      final merged = mergeStreamEpisodes([
        [episode('a', null, null)],
        [episode('b', null, null)],
      ]);

      expect(_ids(merged), ['a', 'b']);
    });
  });
}
