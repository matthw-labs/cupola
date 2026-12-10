import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/import/data/manual_import_service.dart';
import 'package:cupola/features/import/domain/manual_import_edition.dart';
import 'package:cupola/features/import/domain/manual_import_models.dart';
import 'package:cupola/features/import/presentation/manual_import_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../../../test_helpers/fake_api_client.dart';

const _p301 = '/mnt/Downloads/Linkin Park - Meteora/01 Foreword.flac';
const _p302 = '/mnt/Downloads/Linkin Park - Meteora/02 Dont Stay.flac';
const _p303 = '/mnt/Downloads/Linkin Park - Meteora/03 Somewhere I Belong.flac';
const _p304 = '/mnt/Downloads/Linkin Park - Meteora/04 Unknown.flac';

Map<String, dynamic> _albumFixture() =>
    jsonDecode(
          File(
            'test/fixtures/lidarr/album_with_releases.json',
          ).readAsStringSync(),
        )
        as Map<String, dynamic>;

List<dynamic> _replyFixture() =>
    jsonDecode(
          File(
            'test/fixtures/lidarr/manualimport_reprocess.json',
          ).readAsStringSync(),
        )
        as List<dynamic>;

/// A file of the Meteora album as the scan holds it: compared with release 11,
/// and refused when it has no track of its own.
ManualImportItem _scanned(int id, String path, {bool refused = true}) {
  return ManualImportItem.fromJson({
    'id': id,
    'path': path,
    'name': '$id',
    'size': 1,
    'artist': {'id': 7, 'artistName': 'Linkin Park'},
    'album': _albumFixture(),
    'albumReleaseId': 11,
    'tracks': refused
        ? <dynamic>[]
        : [
            {'id': 900 + id, 'title': 'Old', 'trackNumber': id},
          ],
    'rejections': refused
        ? [
            {'reason': 'Unable to determine track', 'type': 'permanent'},
          ]
        : <dynamic>[],
  });
}

/// Answers the re-check and never anything else.
class _Lidarr extends FakeApiClient {}

/// A re-check the test answers when it chooses, to act while it runs.
class _Controlled extends FakeApiClient {
  final pending = Completer<Response<dynamic>>();

  @override
  Future<Response<dynamic>> post(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Duration? receiveTimeout,
    CancelToken? cancelToken,
  }) => pending.future;
}

/// A re-check that waits until it is cancelled, as a slow download would.
class _Held extends FakeApiClient {
  final _pending = Completer<Response<dynamic>>();

  @override
  Future<Response<dynamic>> post(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Duration? receiveTimeout,
    CancelToken? cancelToken,
  }) {
    cancelToken?.whenCancel.then(_pending.completeError);
    return _pending.future;
  }
}

ProviderContainer _container(FakeApiClient client) {
  return ProviderContainer(
    overrides: [
      manualImportServiceProvider(ServiceKey.lidarr).overrideWith(
        (ref) =>
            ManualImportService(client: client, service: ServiceKey.lidarr),
      ),
    ],
  );
}

/// The Meteora album's three files, all refused, with one matched file of
/// another album beside them.
void _seed(ProviderContainer container) {
  final items = [
    _scanned(301, _p301),
    _scanned(302, _p302),
    _scanned(303, _p303),
    _scanned(304, _p304),
    _scanned(777, '/mnt/Downloads/Other/777.flac', refused: false),
  ];
  container.read(manualImportFlowProvider.notifier).state = container
      .read(manualImportFlowProvider)
      .copyWith(
        service: ServiceKey.lidarr,
        items: items,
        selectedPaths: {'/mnt/Downloads/Other/777.flac'},
      );
}

void main() {
  group('checking an album against an edition', () {
    test(
      'the answer replaces the files, and the matched ones are ticked',
      () async {
        final client = _Lidarr()..postResponseData = _replyFixture();
        final container = _container(client);
        addTearDown(container.dispose);
        _seed(container);
        final notifier = container.read(manualImportFlowProvider.notifier);

        await notifier.checkAlbumEdition('id:9', _release(12));

        final state = container.read(manualImportFlowProvider);
        expect(state.editionCheck, isNull);
        expect(state.editionByAlbum, {'id:9': 12});
        final byPath = {for (final item in state.items) item.path: item};
        expect(byPath[_p301]!.albumReleaseId, 12);
        expect(byPath[_p301]!.disableReleaseSwitching, isTrue);
        expect(byPath[_p301]!.isReadyForImportFor(ServiceKey.lidarr), isTrue);
        expect(byPath[_p302]!.isReadyForImportFor(ServiceKey.lidarr), isTrue);
        expect(byPath[_p303]!.isReadyForImportFor(ServiceKey.lidarr), isTrue);
        expect(byPath[_p304]!.isReadyForImportFor(ServiceKey.lidarr), isFalse);
        // The matched files are ticked; the refused one is not, and the file of
        // another album keeps its own selection.
        expect(state.selectedPaths, {
          _p301,
          _p302,
          _p303,
          '/mnt/Downloads/Other/777.flac',
        });
        // Nothing was imported: the only post is the re-check.
        expect(client.lastPostPath, '/api/v1/manualimport');
        expect(client.postCallCount, 1);
      },
    );

    test('a failure leaves the files as they were and says so', () async {
      final client = _Lidarr()
        ..postException = DioException(
          requestOptions: RequestOptions(path: '/api/v1/manualimport'),
          type: DioExceptionType.connectionError,
        );
      final container = _container(client);
      addTearDown(container.dispose);
      _seed(container);
      final notifier = container.read(manualImportFlowProvider.notifier);
      final release = _release(12);

      await notifier.checkAlbumEdition('id:9', release);

      final state = container.read(manualImportFlowProvider);
      final check = state.editionCheck!;
      expect(check.isRunning, isFalse);
      expect(check.message, isNotEmpty);
      expect(check.error, isNotNull);
      expect(check.albumKey, 'id:9');
      expect(state.editionByAlbum, isEmpty);
      expect(
        state.items.where((item) => item.albumReleaseId == 11),
        hasLength(5),
      );
      expect(state.error, isNull);
    });

    test('an answer over files already handed to an import does not tick '
        'them again', () async {
      final client = _Controlled();
      final container = _container(client);
      addTearDown(container.dispose);
      _seed(container);
      final notifier = container.read(manualImportFlowProvider.notifier);

      final pending = notifier.checkAlbumEdition('id:9', _release(12));
      await Future<void>.delayed(Duration.zero);
      // While Lidarr checks, the album's matched files go to an import:
      // the state confirmImport leaves behind, spent and unticked.
      final spent = {_p301, _p302, _p303};
      notifier.state = container
          .read(manualImportFlowProvider)
          .copyWith(
            command: const ManualImportCommandStatus(
              id: 9,
              name: 'ManualImport',
              status: 'started',
            ),
            submittedPaths: spent,
            selectedPaths: {'/mnt/Downloads/Other/777.flac'},
          );

      client.pending.complete(
        Response<dynamic>(
          requestOptions: RequestOptions(path: '/api/v1/manualimport'),
          data: _replyFixture(),
        ),
      );
      await pending;

      final state = container.read(manualImportFlowProvider);
      expect(state.selectedPaths, {'/mnt/Downloads/Other/777.flac'});
      // The selection is not wedged on spent files nobody can untick.
      expect(state.canImportSelected, isTrue);
    });

    test(
      'an answer after a flow switch writes nothing to the new flow',
      () async {
        final client = _Controlled();
        final container = _container(client);
        addTearDown(container.dispose);
        _seed(container);
        final notifier = container.read(manualImportFlowProvider.notifier);

        final pending = notifier.checkAlbumEdition('id:9', _release(12));
        await Future<void>.delayed(Duration.zero);
        final other = _scanned(999, '/mnt/Downloads/Other/999.flac');
        notifier.state = container
            .read(manualImportFlowProvider)
            .copyWith(
              service: ServiceKey.radarr,
              instanceId: 'elsewhere',
              items: [other],
              editionCheck: null,
            );

        client.pending.complete(
          Response<dynamic>(
            requestOptions: RequestOptions(path: '/api/v1/manualimport'),
            data: _replyFixture(),
          ),
        );
        await pending;

        final state = container.read(manualImportFlowProvider);
        expect(state.service, ServiceKey.radarr);
        expect(state.items, [other]);
        expect(state.editionByAlbum, isEmpty);
        expect(state.editionCheck, isNull);
      },
    );

    test('cancelling keeps the files, and leaves no error behind', () async {
      final client = _Held();
      final container = _container(client);
      addTearDown(container.dispose);
      _seed(container);
      final notifier = container.read(manualImportFlowProvider.notifier);

      final pending = notifier.checkAlbumEdition('id:9', _release(12));
      await Future<void>.delayed(Duration.zero);
      expect(
        container.read(manualImportFlowProvider).editionCheck!.isRunning,
        isTrue,
      );

      notifier.cancelAlbumEdition();
      await pending;

      final state = container.read(manualImportFlowProvider);
      expect(state.editionCheck, isNull);
      expect(state.editionByAlbum, isEmpty);
      expect(state.error, isNull);
      expect(
        state.items.where((item) => item.albumReleaseId == 11),
        hasLength(5),
      );
    });
  });
}

ManualImportRelease _release(int id) {
  return _albumFixtureReleases().firstWhere((release) => release.id == id);
}

List<ManualImportRelease> _albumFixtureReleases() {
  return _scanned(1, _p301).albumReleases;
}
