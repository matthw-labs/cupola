/// What a media server answers about a title: read again only when its own
/// connection changes, and whole when several of its libraries hold it.
library;

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/jellyfin/data/jellyfin_client.dart';
import 'package:cupola/features/jellyfin/presentation/jellyfin_provider.dart';
import 'package:cupola/features/media/domain/media_copies.dart';
import 'package:cupola/features/media/domain/media_key.dart';
import 'package:cupola/features/media/domain/media_reading.dart';
import 'package:cupola/features/media/domain/media_row_view.dart';
import 'package:cupola/features/media/domain/media_rows.dart';
import 'package:cupola/features/media/presentation/media_identity.dart';
import 'package:cupola/features/media/presentation/media_sources_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/stream/domain/models/stream_item.dart';
import 'package:cupola/features/stream/domain/stream_external_match.dart';
import 'package:cupola/features/stream/domain/stream_server_client.dart';

import '../../test_helpers/settings_scope.dart';

const _hd = StreamVideo(width: 1920, height: 800);
const _uhd = StreamVideo(width: 3840, height: 1600);

StreamItem _item(
  String id, {
  StreamItemKind kind = StreamItemKind.movie,
  StreamVideo? video,
  String? series,
  int? number,
}) => StreamItem(
  id: id,
  title: 'The Matrix',
  subtitle: null,
  kind: kind,
  posterPath: null,
  year: 1999,
  runtimeMs: 8160000,
  isPlayed: false,
  resumeOffsetMs: null,
  unplayedChildCount: null,
  externalIds: const StreamExternalIds(tmdb: '603'),
  video: video,
  seriesId: series,
  seasonNumber: number == null ? null : 1,
  episodeNumber: number,
);

/// A server whose libraries hold [copies] of the title, and of each series the
/// episodes in [episodes]; one that is not there does not answer.
class _Server implements JellyfinClient {
  _Server(this.copies, {this.episodes = const {}});

  final List<StreamItem> copies;
  final Map<String, List<StreamItem>> episodes;
  final pictures = <bool>[];

  @override
  Future<StreamExternalLookup> lookupByExternalId({
    String? tmdbId,
    String? tvdbId,
    String? imdbId,
    StreamItemKind? kind,
    String? title,
    int? year,
    CancelToken? cancelToken,
  }) async => StreamExternalLookup.found(copies);

  @override
  Future<List<StreamItem>> getEpisodes(
    String seriesId, {
    String? viewerId,
    bool pictures = false,
    CancelToken? cancelToken,
  }) async {
    this.pictures.add(pictures);
    return episodes[seriesId] ?? (throw StateError('no answer'));
  }

  @override
  StreamImageSource? imageFor(String posterPath, {int? width}) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<MediaStreamCopy> _copyOn(_Server server, MediaKey key) async {
  final container = ProviderContainer(
    overrides: [
      ...await settingsScopeOverrides(configured: [ServiceKey.jellyfin]),
      jellyfinClientForProvider.overrideWith((ref, id) => server),
    ],
  );
  addTearDown(container.dispose);
  final source = (
    key: key,
    connectionId: container
        .read(currentSettingsProvider)
        .instancesOf(ServiceKey.jellyfin)
        .first
        .id,
  );
  container.listen(mediaStreamCopyProvider(source), (_, _) {});
  return (await container.read(mediaStreamCopyProvider(source).future)).value;
}

MediaRow _row(MediaStreamCopy copy) => MediaConnectionRow<MediaStreamCopy>(
  const ServiceInstance(id: 'jellyfin', service: ServiceKey.jellyfin),
  MediaReadingAnswered(MediaAnswer(copy, DateTime(2026, 12, 25))),
);

String _detail(MediaStreamCopy copy) => mediaRowView(
  _row(copy),
  title: (_) => 'Jellyfin',
  now: DateTime(2026, 12, 25),
)!.detail;

void main() {
  test(
    'a movie in two libraries opens the better copy and names both',
    () async {
      final copy = await _copyOn(
        _Server([_item('hd', video: _hd), _item('uhd', video: _uhd)]),
        const MediaKey.movie(603),
      );

      expect(copy.item?.id, 'uhd');
      expect([for (final other in copy.others) other.id], ['hd']);
      expect(_detail(copy), '1080p and 2160p');
    },
  );

  test('the row names a picture once, with its range, from the smaller up', () {
    MediaStreamCopy held(List<StreamVideo?> pictures) => MediaStreamCopy.found(
      _item('a', video: pictures.first),
      others: [for (final each in pictures.skip(1)) _item('b', video: each)],
    );
    const hdr = StreamVideo(width: 3840, height: 2160, range: 'HDR10');
    const small = StreamVideo(width: 1280, height: 720);

    expect(_detail(held([_hd, _hd])), '1080p');
    expect(_detail(held([hdr])), '2160p\u00A0· HDR10');
    expect(_detail(held([hdr, null])), '2160p\u00A0· HDR10');
    expect(_detail(held([hdr, _hd])), '1080p and 2160p\u00A0HDR10');
    expect(_detail(held([_uhd, small, _hd])), '720p, 1080p and 2160p');
    // The 4K mark is the title's, whichever copy Play opens.
    expect(
      mediaFormatMarks([
        _row(held([_hd, hdr])),
      ]),
      ['4K', 'HDR10'],
    );
  });

  test(
    'a series split between two libraries has the episodes of both',
    () async {
      StreamItem episode(String series, int number, StreamVideo video) => _item(
        '$series-$number',
        kind: StreamItemKind.episode,
        series: series,
        number: number,
        video: video,
      );
      final server = _Server(
        [
          _item('hd', kind: StreamItemKind.series),
          _item('uhd', kind: StreamItemKind.series),
        ],
        episodes: {
          'hd': [episode('hd', 1, _hd), episode('hd', 2, _hd)],
          'uhd': [episode('uhd', 2, _uhd), episode('uhd', 3, _uhd)],
        },
      );

      final copy = await _copyOn(server, const MediaKey.tv(603));

      expect(
        [for (final each in copy.episodes!) each.id],
        ['hd-1', 'uhd-2', 'uhd-3'],
      );
      // Two of the three are played from there.
      expect(copy.item?.id, 'uhd');
      expect(server.pictures, [true, true]);
    },
  );

  test('a library whose episodes did not answer leaves them unknown', () async {
    final copy = await _copyOn(
      _Server(
        [
          _item('hd', kind: StreamItemKind.series),
          _item('uhd', kind: StreamItemKind.series),
        ],
        episodes: {'hd': const []},
      ),
      const MediaKey.tv(603),
    );

    expect(copy.outcome, StreamLookupOutcome.found);
    expect(copy.episodes, isNull);
  });

  test('a series in one library asks for no pictures', () async {
    final server = _Server(
      [_item('hd', kind: StreamItemKind.series)],
      episodes: {'hd': const []},
    );

    await _copyOn(server, const MediaKey.tv(603));

    expect(server.pictures, [false]);
  });

  test('a settings write that does not touch the connection asks nothing '
      'again', () async {
    final container = ProviderContainer(
      overrides: await settingsScopeOverrides(),
    );
    addTearDown(container.dispose);
    const source = (key: MediaKey.movie(653), connectionId: 'cabin');

    var updates = 0;
    container.listen(mediaStreamCopyProvider(source), (_, _) => updates++);
    // No such connection here: the first read fails, and that is all.
    await expectLater(
      container.read(mediaStreamCopyProvider(source).future),
      throwsArgumentError,
    );
    updates = 0;

    final settings = container.read(currentSettingsProvider);
    await container
        .read(settingsProvider.notifier)
        .updateSettings(settings.copyWith(region: 'DE'));
    await Future<void>.delayed(Duration.zero);

    expect(container.read(currentSettingsProvider).region, 'DE');
    expect(updates, 0);
  });
}
