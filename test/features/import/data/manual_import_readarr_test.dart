import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/import/data/manual_import_service.dart';
import 'package:cupola/features/import/domain/blocked_import.dart';
import 'package:cupola/features/import/domain/manual_import_display.dart';
import 'package:cupola/features/import/domain/manual_import_errors.dart';
import 'package:cupola/features/import/domain/manual_import_models.dart';
import 'package:cupola/features/import/presentation/manual_import_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../../../test_helpers/fake_api_client.dart';

List<dynamic> _fixture(String name) =>
    jsonDecode(File('test/fixtures/readarr/$name').readAsStringSync())
        as List<dynamic>;

Map<String, dynamic> _commandFixture() =>
    jsonDecode(
          File(
            'test/fixtures/readarr/command_manualimport.json',
          ).readAsStringSync(),
        )
        as Map<String, dynamic>;

void main() {
  group('Readarr manual import, from the captured fixtures', () {
    test('the unmatched capture has no match and needs an identity', () {
      final item = ManualImportItem.fromJson(
        _fixture('manualimport_unmatched.json').single as Map<String, dynamic>,
      );

      expect(item.author, isNull);
      expect(item.book, isNull);
      expect(item.hasMatchFor(ServiceKey.readarr), isFalse);
      expect(item.hasBlockingRequirementsFor(ServiceKey.readarr), isTrue);
      expect(item.hasBlockingIdentityRejection, isTrue);
      expect(manualImportIsSupportedFile(ServiceKey.readarr, item), isTrue);
      expect(manualImportGroupTitle(ServiceKey.readarr, item), 'Unmatched');
    });

    test('the matched capture is ready, with its foreign edition id', () {
      final item = ManualImportItem.fromJson(
        _fixture('manualimport_matched.json').single as Map<String, dynamic>,
      );

      expect(item.author?['authorName'], 'Jane Austen');
      expect(item.book?['title'], 'Pride and Prejudice');
      expect(item.foreignEditionId, 'book-austen-pride-ebook');
      expect(item.hasMatchFor(ServiceKey.readarr), isTrue);
      expect(item.isReadyForImportFor(ServiceKey.readarr), isTrue);
      expect(item.matchedTitleId(ServiceKey.readarr), 7);
      expect(manualImportGroupTitle(ServiceKey.readarr, item), 'Jane Austen');
      expect(
        manualImportIdentityFor(ServiceKey.readarr, item).title,
        'Pride and Prejudice',
      );
      expect(splitBlockedImport(ServiceKey.readarr, [item]).clear, [item]);
    });

    test('the command file is the captured file, key for key', () {
      final item = ManualImportItem.fromJson(
        _fixture('manualimport_matched.json').single as Map<String, dynamic>,
      );
      final captured = _commandFixture();
      final request = captured['request'] as Map<String, dynamic>;

      expect(item.toCommandFileJson(ServiceKey.readarr), {
        ...request['files'].single as Map<String, dynamic>,
      });
      expect((captured['reply'] as Map)['name'], 'ManualImport');
    });

    test('the scan asks the captured endpoint with no Lidarr switch', () async {
      final client = FakeApiClient();
      client.getResponseData = _fixture('manualimport_matched.json');
      final service = ManualImportService(
        client: client,
        service: ServiceKey.readarr,
      );

      final items = await service.getManualImportItems(folder: '/downloads/x');

      expect(client.lastGetPath, '/api/v1/manualimport');
      expect(client.lastGetQueryParameters, {
        'folder': '/downloads/x',
        'filterExistingFiles': true,
      });
      expect(items.single.book?['title'], 'Pride and Prejudice');
    });

    test(
      'the import posts one ManualImport command and no top-level flag',
      () async {
        final client = FakeApiClient();
        client.postResponseData = {'id': 38956, 'name': 'ManualImport'};
        final item = ManualImportItem.fromJson(
          _fixture('manualimport_matched.json').single as Map<String, dynamic>,
        );

        await ManualImportService(
          client: client,
          service: ServiceKey.readarr,
        ).startManualImport([item], importMode: ManualImportMode.copy);

        expect(client.lastPostPath, '/api/v1/command');
        final body = client.lastPostData as Map<String, dynamic>;
        expect(body.keys, containsAll(['name', 'importMode', 'files']));
        expect(body.containsKey('replaceExistingFiles'), isFalse);
        expect(body['importMode'], 'copy');
      },
    );

    test('a fix assignment moves the file to the chosen author and book', () {
      final item = ManualImportItem.fromJson(
        _fixture('manualimport_unmatched.json').single as Map<String, dynamic>,
      );
      final assignment = ManualImportFixAssignment(
        match: ManualImportLookupResult.fromJson(ServiceKey.readarr, {
          'id': 7,
          'authorName': 'Jane Austen',
        }),
        book: ManualImportBook.fromJson({
          'id': 7,
          'title': 'Pride and Prejudice',
          'foreignEditionId': 'book-austen-pride-ebook',
          'releaseDate': '1813-01-01T00:00:00Z',
        }),
      );

      expect(libraryGuardError(ServiceKey.readarr, assignment), isNull);
      final resolved = item.resolvedWithAssignment(
        ServiceKey.readarr,
        assignment,
      );
      expect(resolved.isReadyForImportFor(ServiceKey.readarr), isTrue);
      expect(resolved.foreignEditionId, 'book-austen-pride-ebook');
      expect(resolved.toCommandFileJson(ServiceKey.readarr)['bookId'], 7);
    });

    test('the guard refuses an author with no book picked', () {
      final assignment = ManualImportFixAssignment(
        match: ManualImportLookupResult.fromJson(ServiceKey.readarr, {
          'id': 7,
          'authorName': 'Jane Austen',
        }),
      );

      expect(
        libraryGuardError(ServiceKey.readarr, assignment),
        contains('Pick a book'),
      );
    });

    test('the blocked words name the book and its author', () {
      final item = ManualImportItem.fromJson(
        _fixture('manualimport_unmatched.json').single as Map<String, dynamic>,
      );

      expect(needYouKindOf(ServiceKey.readarr, item), NeedYouKind.identity);
      expect(
        blockedImportExplanation(
          ServiceKey.readarr,
          BlockedImportCause.namesDontMatch,
          one: true,
        ),
        contains("author's name"),
      );
      expect(
        needYouExplanation(ServiceKey.readarr, [
          NeedYouKind.identity,
        ], one: true),
        contains('Pick the book.'),
      );
    });

    test('target preselection applies to a Readarr file whose book the scan '
        'parsed but whose author it did not', () async {
      final client = _ReadarrFlowClient();
      final container = ProviderContainer(
        overrides: [
          manualImportServiceProvider(ServiceKey.readarr).overrideWith(
            (ref) => ManualImportService(
              client: client,
              service: ServiceKey.readarr,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      final notifier = container.read(manualImportFlowProvider.notifier);

      await notifier.start(
        ServiceKey.readarr,
        targetId: 7,
        force: true,
        initialPath: '/downloads',
      );
      await notifier.loadSelectedFolderItems();

      final item = container.read(manualImportFlowProvider).items.single;
      // The launch author is assigned, with the parsed book kept: the
      // guard needs a book, so preselection never applied without it.
      expect(item.author?['id'], 7);
      expect(item.book?['id'], 7);
      expect(item.foreignEditionId, 'book-austen-pride-ebook');
      expect(item.isReadyForImportFor(ServiceKey.readarr), isTrue);
      // A guess is assigned, never ticked for the user.
      expect(container.read(manualImportFlowProvider).selectedPaths, isEmpty);
    });

    test(
      'books are read by author, and the library is the author list',
      () async {
        final client = FakeApiClient();
        client.getResponseData = [
          {'id': 7, 'title': 'Pride and Prejudice'},
          {'id': 0, 'title': 'Ghost'},
        ];
        final service = ManualImportService(
          client: client,
          service: ServiceKey.readarr,
        );

        final books = await service.getBooks(7);
        expect(client.lastGetPath, '/api/v1/book');
        expect(client.lastGetQueryParameters, {'authorId': 7});
        expect(books.map((book) => book.id), [7]);

        client.getResponseData = [
          {'id': 7, 'authorName': 'Jane Austen'},
        ];
        final authors = await service.getLibraryMatches();
        expect(client.lastGetPath, '/api/v1/author');
        expect(authors.single.title, 'Jane Austen');
      },
    );
  });
}

/// Answers the Readarr wizard by path: one author in the library, and a scan
/// of one file whose book was parsed while its author was not.
class _ReadarrFlowClient extends FakeApiClient {
  @override
  Future<Response<dynamic>> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
    Duration? receiveTimeout,
  }) async {
    final dynamic data = path.endsWith('/rootfolder')
        ? [
            {'id': 1, 'path': '/downloads', 'accessible': true},
          ]
        : path.endsWith('/author')
        ? [
            {'id': 7, 'authorName': 'Jane Austen'},
          ]
        : path.endsWith('/filesystem')
        ? {'parent': null, 'directories': <dynamic>[], 'files': <dynamic>[]}
        : path.endsWith('/manualimport')
        ? [
            {
              'id': 55,
              'path': '/downloads/Jane Austen - Pride and Prejudice.epub',
              'name': 'Jane Austen - Pride and Prejudice',
              'size': 6,
              'book': {
                'id': 7,
                'title': 'Pride and Prejudice',
                'foreignEditionId': 'book-austen-pride-ebook',
              },
              'rejections': [
                {'reason': 'Author is unknown', 'type': 'permanent'},
              ],
            },
          ]
        : const <dynamic>[];
    return Response<dynamic>(
      requestOptions: RequestOptions(path: path),
      data: data,
    );
  }
}
