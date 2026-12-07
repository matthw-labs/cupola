import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/emby/data/emby_client.dart';
import 'package:cupola/features/emby/presentation/emby_provider.dart';
import 'package:cupola/features/home/data/resume.dart';
import 'package:cupola/features/jellyfin/data/jellyfin_client.dart';
import 'package:cupola/features/jellyfin/presentation/jellyfin_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';
import 'package:cupola/features/stream/domain/models/stream_item.dart';

import '../../../test_helpers/settings_scope.dart';

StreamItem _episode(
  String id, {
  required DateTime played,
  String series = 'Cosmos Laundromat',
  int number = 3,
}) => StreamItem(
  id: id,
  title: 'The Second Cycle $number',
  subtitle: series,
  kind: StreamItemKind.episode,
  posterPath: null,
  year: null,
  runtimeMs: 1500000,
  isPlayed: false,
  resumeOffsetMs: 300000,
  unplayedChildCount: null,
  seasonNumber: 2,
  episodeNumber: number,
  lastPlayedAt: played,
);

StreamItem _movie(String id, String title, DateTime played) => StreamItem(
  id: id,
  title: title,
  subtitle: '2010',
  kind: StreamItemKind.movie,
  posterPath: null,
  year: 2010,
  runtimeMs: 900000,
  isPlayed: false,
  resumeOffsetMs: 300000,
  unplayedChildCount: null,
  lastPlayedAt: played,
);

class _Server implements JellyfinClient {
  _Server(this.items);

  final List<StreamItem> items;

  @override
  Future<List<StreamItem>> getContinueWatching({
    String? viewerId,
    int count = 12,
    CancelToken? cancelToken,
  }) async => items;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Emby implements EmbyClient {
  _Emby(this.items);

  final List<StreamItem> items;

  @override
  Future<List<StreamItem>> getContinueWatching({
    String? viewerId,
    int count = 12,
    CancelToken? cancelToken,
  }) async => items;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Continue watching across two servers that hold one library in common.
void main() {
  final jellyfinNow = DateTime.utc(2026, 12, 3, 20);
  final embyNow = DateTime.utc(2026, 12, 4, 20);

  Future<HomeResume> read({
    required List<StreamItem> jellyfin,
    required List<StreamItem> emby,
  }) async {
    final instances = [
      ServiceInstance(
        id: 'jellyfin-1',
        service: ServiceKey.jellyfin,
        label: '',
        url: 'http://media.lan:8096',
        credential: 'k',
        viewerId: 'viewer-1',
      ),
      ServiceInstance(
        id: 'emby-1',
        service: ServiceKey.emby,
        label: '',
        url: 'http://media.lan:8097',
        credential: 'k',
        viewerId: 'viewer-1',
      ),
    ];
    final container = ProviderContainer(
      overrides: [
        ...await settingsScopeOverrides(),
        currentSettingsProvider.overrideWith(
          (ref) => SettingsModel(instances: instances),
        ),
        jellyfinClientProvider.overrideWithValue(_Server(jellyfin)),
        embyClientProvider.overrideWithValue(_Emby(emby)),
      ],
    );
    addTearDown(container.dispose);
    container.listen(homeResumeProvider, (_, _) {});
    return container.read(homeResumeProvider.future);
  }

  test(
    'the same episode on two servers is one row, the most recent copy',
    () async {
      final resume = await read(
        jellyfin: [_episode('j1', played: jellyfinNow)],
        emby: [_episode('e1', played: embyNow)],
      );

      expect(resume.rows, hasLength(1));
      final row = resume.rows.single;
      expect(row.service, ServiceKey.emby);
      expect(row.item.id, 'e1');
      expect(row.also.single.service, ServiceKey.jellyfin);
      expect(row.also.single.instanceId, 'jellyfin-1');
    },
  );

  test('the second server title shows when it is more recent than the first '
      "server's third", () async {
    final resume = await read(
      jellyfin: [
        _movie('j1', 'Spring', DateTime.utc(2026, 12, 3, 18)),
        _movie('j2', 'Sintel', DateTime.utc(2026, 12, 2, 18)),
        _movie('j3', 'Tears of Steel', DateTime.utc(2026, 12, 1, 18)),
      ],
      emby: [_movie('e1', 'Big Buck Bunny', DateTime.utc(2026, 12, 4, 18))],
    );

    expect(resume.rows.map((row) => row.item.title).take(3), [
      'Big Buck Bunny',
      'Spring',
      'Sintel',
    ]);
    expect(
      resume.rows.map((row) => row.item.title),
      contains('Tears of Steel'),
    );
  });
}
