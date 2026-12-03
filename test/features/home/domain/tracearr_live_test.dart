/// The words and the order of the Home's Tracearr Live rows, without a widget:
/// the count, the transcodes first, and the parts of one row.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/home/domain/tracearr_live.dart';
import 'package:cupola/features/tracearr/domain/models/tracearr_enums.dart';
import 'package:cupola/features/tracearr/domain/models/tracearr_playback.dart';
import 'package:cupola/features/tracearr/domain/models/tracearr_stream.dart';

TracearrStream _row(
  String id, {
  bool transcode = false,
  String person = 'Anna',
  String? product,
  int? durationMs,
  int progressMs = 0,
  TracearrStreamState state = TracearrStreamState.playing,
}) => TracearrStream(
  id: id,
  person: TracearrPerson(name: person),
  media: TracearrMedia(
    type: TracearrMediaType.movie,
    title: id,
    durationMs: durationMs,
  ),
  device: TracearrDevice(product: product),
  quality: TracearrQuality(
    isTranscode: transcode,
    videoDecision: TracearrDecision.transcode,
  ),
  state: state,
  progressMs: progressMs,
);

TracearrStreams _data(List<TracearrStream> rows) => TracearrStreams(
  streams: rows,
  summary: TracearrStreamSummary(
    total: rows.length,
    transcodes: rows.where((row) => row.quality.isTranscode).length,
  ),
);

void main() {
  test('the count, with the transcodes only when there are any', () {
    expect(tracearrLiveSummary(_data([_row('a')])), '1 stream');
    expect(tracearrLiveSummary(_data([_row('a'), _row('b')])), '2 streams');
    expect(
      tracearrLiveSummary(
        _data([_row('a', transcode: true), _row('b'), _row('c')]),
      ),
      '3 streams\u00A0· 1 transcode',
    );
  });

  test('the transcodes first, each group in the order Tracearr sent', () {
    // More than the 32 rows Dart's sort switches algorithm at, so an unstable
    // comparison would show here and not on a small list.
    final rows = [
      for (var i = 0; i < 40; i++) _row('row-$i', transcode: i % 7 == 0),
    ];
    final ordered = tracearrLiveOrdered(rows);

    expect(ordered.take(6).every((row) => row.quality.isTranscode), isTrue);
    expect([
      for (final row in ordered) row.quality.isTranscode,
    ], orderedEquals([...List.filled(6, true), ...List.filled(34, false)]));
    // Same order inside each group as the source.
    expect(
      [for (final row in ordered) row.id],
      orderedEquals([
        for (var i = 0; i < 40; i++)
          if (i % 7 == 0) 'row-$i',
        for (var i = 0; i < 40; i++)
          if (i % 7 != 0) 'row-$i',
      ]),
    );
  });

  test('who, on which screen, and the initial on the disc', () {
    final row = _row('a', person: 'Luca', product: 'Living Room TV');
    expect(tracearrLiveViewerLine(row), 'Luca\u00A0· Living Room TV');
    expect(tracearrLiveInitial(row), 'L');
    expect(tracearrLiveViewerLine(_row('b', person: '')), 'Someone');
    expect(tracearrLiveInitial(_row('c', person: '')), '?');
  });

  test(
    'a time left only when the length is known; a pause is said beside it',
    () {
      final known = _row(
        'a',
        durationMs: const Duration(minutes: 90).inMilliseconds,
        progressMs: const Duration(minutes: 60).inMilliseconds,
      );
      expect(tracearrLiveTimeLeft(known), '30\u00A0min left');
      expect(tracearrLiveTimeLeft(_row('b')), isNull);
      expect(
        tracearrLiveTimeLeft(_row('c', state: TracearrStreamState.paused)),
        'Paused',
      );
      expect(
        tracearrLiveTimeLeft(
          _row(
            'd',
            state: TracearrStreamState.paused,
            durationMs: const Duration(minutes: 30).inMilliseconds,
            progressMs: const Duration(minutes: 21).inMilliseconds,
          ),
        ),
        'Paused\u00A0· 9\u00A0min left',
      );
    },
  );

  test('the output picture and the bitrate, or nothing at all', () {
    expect(
      tracearrLiveQualityOf(
        const TracearrQuality(
          bitrate: 8200,
          output: TracearrMediaFormat(videoCodecDisplay: 'H.264', height: 1080),
        ),
      ),
      '1080p H.264\u00A0· 8.2\u00A0Mbps',
    );

    // Tracearr's own label for the stream stands in when the output block has
    // no height.
    expect(
      tracearrLiveQualityOf(
        const TracearrQuality(
          resolution: '4K',
          output: TracearrMediaFormat(videoCodecDisplay: 'HEVC'),
        ),
      ),
      '4K HEVC',
    );

    // Nothing stated: no line, and no separator left behind.
    expect(tracearrLiveQualityOf(const TracearrQuality()), isNull);
    expect(
      tracearrLiveQualityOf(
        const TracearrQuality(
          output: TracearrMediaFormat(videoCodecDisplay: 'H.264'),
        ),
      ),
      'H.264',
    );
  });

  test('a row with no decision says Playing', () {
    final row = TracearrStream(id: 'a', quality: const TracearrQuality());
    expect(tracearrLiveMethodOf(row), 'Playing');
  });
}
