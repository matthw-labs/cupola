import 'dart:async';

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/duration_format.dart';
import 'package:cupola/features/import/data/manual_import_service.dart';
import 'package:cupola/features/import/domain/manual_import_display.dart';
import 'package:cupola/features/import/domain/manual_import_models.dart';
import 'package:cupola/features/import/presentation/manual_import_provider.dart';
import 'package:cupola/features/import/presentation/manual_import_review_rows.dart';
import 'package:cupola/features/import/presentation/manual_import_widgets.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import '../../../test_helpers/fake_api_client.dart';

/// A scan that is held until the test completes it, and that records the
/// token the wizard handed it.
class _HeldScanService extends ManualImportService {
  _HeldScanService()
    : super(client: FakeApiClient(), service: ServiceKey.lidarr);

  CancelToken? scanToken;
  final scan = Completer<List<ManualImportItem>>();

  @override
  Future<List<ManualImportRootFolder>> getRootFolders() async => const [];

  @override
  Future<List<String>> getDownloadFolders() async => const [];

  @override
  Future<ManualImportFileSystemResult> getFileSystem(String path) async =>
      const ManualImportFileSystemResult();

  @override
  Future<List<ManualImportItem>> getManualImportItems({
    required String folder,
    bool filterExistingFiles = true,
    CancelToken? cancelToken,
  }) {
    scanToken = cancelToken;
    return scan.future;
  }
}

ManualImportItem _track({
  String album = 'From Zero',
  int number = 1,
  int? disc,
}) => ManualImportItem.fromJson({
  'path': '/downloads/From Zero/$number.flac',
  'name': '$number',
  'size': 2621440,
  'quality': {
    'quality': {'id': 6, 'name': 'FLAC'},
  },
  'artist': {'id': 1, 'artistName': 'Linkin Park'},
  'album': {'id': 2, 'title': album},
  'tracks': [
    {
      'id': number,
      'trackNumber': number,
      'mediumNumber': ?disc,
      'title': 'Song $number',
    },
  ],
});

Widget _host(Widget child) => MaterialApp(
  theme: AppTheme.darkTheme(),
  home: Scaffold(body: ListView(children: [child])),
);

void main() {
  group('the scan wait', () {
    testWidgets('shows the clock from three seconds and the note from ten', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          ImportReadingWait(
            sentence: manualImportScanSentence('From Zero'),
            note: manualImportScanNote(ServiceKey.lidarr),
            onCancel: () {},
          ),
        ),
      );
      expect(find.text('Reading the files in From Zero…'), findsOneWidget);
      expect(find.text(manualImportScanNote(ServiceKey.lidarr)), findsNothing);

      await tester.pump(const Duration(seconds: 3));
      expect(
        find.text(formatElapsed(const Duration(seconds: 3))),
        findsOneWidget,
      );

      await tester.pump(const Duration(seconds: 7));
      expect(
        find.text(manualImportScanNote(ServiceKey.lidarr)),
        findsOneWidget,
      );
      expect(
        find.text(
          'Lidarr checks every file before it answers. A large folder can take '
          'a few minutes.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('Cancel calls back', (tester) async {
      var cancelled = 0;
      await tester.pumpWidget(
        _host(
          ImportReadingWait(
            sentence: 'Reading the files in From Zero…',
            note: 'note',
            onCancel: () => cancelled++,
          ),
        ),
      );
      await tester.tap(find.text('Cancel'));
      expect(cancelled, 1);
    });

    test(
      'Cancel cancels the scan, leaves no error, and goes back to Locate',
      () async {
        final service = _HeldScanService();
        final container = ProviderContainer(
          overrides: [
            manualImportServiceProvider(
              ServiceKey.lidarr,
            ).overrideWith((ref) => service),
          ],
        );
        addTearDown(container.dispose);
        final notifier = container.read(manualImportFlowProvider.notifier);

        await notifier.start(
          ServiceKey.lidarr,
          initialPath: '/downloads/From Zero',
        );
        unawaited(notifier.loadSelectedFolderItems());
        await pumpEventQueue();

        expect(container.read(manualImportFlowProvider).isLoadingItems, isTrue);
        expect(service.scanToken, isNotNull);

        notifier.cancelScan();

        expect(service.scanToken!.isCancelled, isTrue);
        final state = container.read(manualImportFlowProvider);
        expect(state.isLoadingItems, isFalse);
        expect(state.error, isNull);
        expect(state.items, isEmpty);
        // The folder the scan read is still the one the wizard holds.
        expect(state.selectedFolder, '/downloads/From Zero');
      },
    );
  });

  group('the breadcrumb', () {
    testWidgets('opens scrolled to the folder being looked at', (tester) async {
      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 220,
            child: ImportBreadcrumb(
              service: ServiceKey.lidarr,
              path:
                  '/mnt/media/downloads/complete/Lidarr/Linkin Park/Hybrid Theory/'
                  'Disc One/From Zero',
              onSegmentTap: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final position = tester
          .state<ScrollableState>(
            find.descendant(
              of: find.byType(ImportBreadcrumb),
              matching: find.byType(Scrollable),
            ),
          )
          .position;
      expect(position.maxScrollExtent, greaterThan(0));
      expect(position.pixels, position.maxScrollExtent);
    });
  });

  group('a Lidarr row', () {
    testWidgets('titles the track, leads the meta line with the album', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          MatchedFileRow.ready(
            service: ServiceKey.lidarr,
            item: _track(number: 1),
            groupTitle: 'Linkin Park',
            underGroupHeader: true,
            selected: false,
            onSelectedChanged: (_) {},
            onOpenOptions: () {},
          ),
        ),
      );

      expect(find.text('Song 1'), findsOneWidget);
      expect(find.textContaining('From Zero$dotSeparator'), findsOneWidget);
      expect(find.text('Track 1'), findsOneWidget);
    });

    testWidgets('names the disc when the album spans two', (tester) async {
      await tester.pumpWidget(
        _host(
          MatchedFileRow.ready(
            service: ServiceKey.lidarr,
            item: _track(number: 1, disc: 2),
            groupTitle: 'Linkin Park',
            underGroupHeader: true,
            selected: false,
            onSelectedChanged: (_) {},
            onOpenOptions: () {},
            multiDisc: true,
          ),
        ),
      );

      expect(
        find.text(
          'Disc 2$dotSeparator'
          'Track 1',
        ),
        findsOneWidget,
      );
    });
  });

  group('the Locate shortcuts', () {
    test(
      'a download folder comes from the queue, deduplicated, at most two',
      () async {
        final client = FakeApiClient()
          ..getResponseData = {
            'records': [
              {'outputPath': '/downloads/complete/A'},
              {'outputPath': '/downloads/complete/B'},
              {'outputPath': '/downloads/incomplete/C'},
              {'outputPath': '/srv/torrents/D'},
            ],
          };
        final folders = await ManualImportService(
          client: client,
          service: ServiceKey.lidarr,
        ).getDownloadFolders();

        expect(folders, ['/downloads/complete', '/downloads/incomplete']);
        expect(client.lastGetPath, '/api/v1/queue');
        expect(client.lastGetQueryParameters, containsPair('pageSize', 100));
      },
    );

    test(
      'a queue that cannot be read means no shortcut, not an error',
      () async {
        final client = FakeApiClient()..getException = Exception('unreachable');
        final folders = await ManualImportService(
          client: client,
          service: ServiceKey.lidarr,
        ).getDownloadFolders();
        expect(folders, isEmpty);
      },
    );

    test('the folder listing asks for files as well as folders', () async {
      final client = FakeApiClient()
        ..getResponseData = {'parent': null, 'directories': [], 'files': []};
      await ManualImportService(
        client: client,
        service: ServiceKey.radarr,
      ).getFileSystem('/downloads');
      expect(client.lastGetQueryParameters, containsPair('includeFiles', true));
    });
  });
}
