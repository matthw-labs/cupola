import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/movies/data/radarr_service.dart';
import 'package:cupola/features/music/data/lidarr_service.dart';
import 'package:cupola/features/readarr/data/readarr_service.dart';
import 'package:cupola/features/readarr/presentation/readarr_provider.dart';
import 'package:cupola/features/series/data/sonarr_service.dart';
import 'package:cupola/features/services/presentation/arr_root_folders_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../../../test_helpers/fake_api_client.dart';
import '../../../test_helpers/fake_services.dart';

/// One server's `/rootfolder` answer, offline.
class _FoldersRadarr extends FakeRadarrService {
  _FoldersRadarr(this.records);

  final List<Map<String, dynamic>> records;

  @override
  Future<List<Map<String, dynamic>>> fetchRootFolders() async => records;
}

class _FoldersSonarr extends FakeSonarrService {
  @override
  Future<List<Map<String, dynamic>>> fetchRootFolders() async => const [
    {'path': '/data/tv', 'freeSpace': 902_000_000_000},
  ];
}

class _FoldersLidarr extends FakeLidarrService {
  @override
  Future<List<Map<String, dynamic>>> fetchRootFolders() async => const [
    {'path': '/data/music', 'freeSpace': 1_000},
  ];
}

void main() {
  test('every arr reads its own root folders, in one shape', () async {
    final container = ProviderContainer(
      overrides: [
        radarrServiceProvider.overrideWithValue(
          _FoldersRadarr(const [
            {'path': '/data/movies', 'freeSpace': 1_000_000},
          ]),
        ),
        sonarrServiceProvider.overrideWithValue(_FoldersSonarr()),
        lidarrServiceProvider.overrideWithValue(_FoldersLidarr()),
        readarrServiceProvider.overrideWithValue(
          // The four answer the same record; this one has no free figure.
          _ReadarrFolders(),
        ),
      ],
    );
    addTearDown(container.dispose);

    Future<List<String>> paths(ServiceKey service) async => [
      for (final folder in await container.read(
        arrRootFoldersProvider(service).future,
      ))
        folder.path,
    ];

    expect(await paths(ServiceKey.radarr), ['/data/movies']);
    expect(await paths(ServiceKey.sonarr), ['/data/tv']);
    expect(await paths(ServiceKey.lidarr), ['/data/music']);
    expect(await paths(ServiceKey.readarr), ['/data/books']);
    final books = await container.read(
      arrRootFoldersProvider(ServiceKey.readarr).future,
    );
    expect(books.single.freeLabel, '—');
  });

  test('a read that failed throws, so the section can say so', () async {
    final container = ProviderContainer(
      overrides: [
        radarrServiceProvider.overrideWithValue(_FailingFoldersRadarr()),
      ],
    );
    addTearDown(container.dispose);

    await expectLater(
      container.read(arrRootFoldersProvider(ServiceKey.radarr).future),
      throwsA(isA<Exception>()),
    );
  });

  test('a service with no root folder is refused', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await expectLater(
      container.read(arrRootFoldersProvider(ServiceKey.seerr).future),
      throwsArgumentError,
    );
  });
}

class _FailingFoldersRadarr extends FakeRadarrService {
  @override
  Future<List<Map<String, dynamic>>> fetchRootFolders() async =>
      throw Exception('root folders failed');
}

/// Readarr answers the same record; this one carries no free figure.
class _ReadarrFolders extends ReadarrService {
  _ReadarrFolders() : super(FakeApiClient());

  @override
  Future<List<Map<String, dynamic>>> fetchRootFolders() async => const [
    {'path': '/data/books'},
  ];
}
