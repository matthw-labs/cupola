import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/api/base_arr_service.dart';
import 'package:cupola/features/activity/data/acted_faults.dart';
import 'package:cupola/features/activity/domain/stuck_download_fault.dart';
import 'package:cupola/features/activity/presentation/widgets/stuck_action_taker.dart';
import 'package:cupola/features/deluge/data/deluge_client.dart';
import 'package:cupola/features/deluge/presentation/deluge_provider.dart';
import 'package:cupola/features/readarr/data/readarr_service.dart';
import 'package:cupola/features/readarr/presentation/readarr_provider.dart';
import 'package:cupola/features/services/domain/in_flight.dart';
import 'package:cupola/features/services/presentation/services_queue.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/transmission/data/transmission_client.dart';
import 'package:cupola/features/transmission/presentation/transmission_provider.dart';

import '../../../test_helpers/fake_api_client.dart';
import '../../../test_helpers/settings_scope.dart';

/// A Transmission that records the one call this test is about.
class _RecordingTransmission implements TransmissionClient {
  final List<List<String>> reannounced = [];

  @override
  Future<void> reannounce(List<String> ids) async => reannounced.add(ids);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The same, of a Deluge.
class _RecordingDeluge implements DelugeClient {
  final List<List<String>> reannounced = [];

  @override
  Future<void> reannounce(List<String> hashes) async => reannounced.add(hashes);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A Readarr that records the queue write this test is about.
class _RecordingReadarr extends ReadarrService {
  _RecordingReadarr() : clientRefuses = false, super(FakeApiClient());

  _RecordingReadarr.behindRelay()
    : clientRefuses = true,
      super(FakeApiClient());

  /// Whether the download client will not remove anything, which Readarr
  /// answers with a 500.
  final bool clientRefuses;

  final List<(int, bool, bool)> removed = [];

  @override
  Future<ArrRecordPage> getQueuePage({
    Map<String, dynamic>? queryParameters,
  }) async => const ArrRecordPage(
    records: [
      {'id': 7, 'downloadId': 'dl-orbital', 'bookId': 3},
    ],
    total: 1,
  );

  @override
  Future<void> removeFromQueue(
    int id, {
    bool removeFromClient = true,
    bool blocklist = false,
    bool? skipRedownload,
  }) async {
    removed.add((id, removeFromClient, blocklist));
    if (clientRefuses && removeFromClient) {
      final request = RequestOptions(path: '/queue/$id');
      throw DioException(
        requestOptions: request,
        type: DioExceptionType.badResponse,
        response: Response(requestOptions: request, statusCode: 500),
      );
    }
  }
}

/// Offers the card's one remedy, taken through the same executor the card and
/// the Home's Downloads use.
class _Harness extends ConsumerStatefulWidget {
  const _Harness({required this.item, this.action = StuckAction.lookForPeers});

  final ServiceQueueItem item;
  final StuckAction action;

  @override
  ConsumerState<_Harness> createState() => _HarnessState();
}

class _HarnessState extends ConsumerState<_Harness>
    with StuckActionTaker<_Harness> {
  @override
  String get stuckDownloadKey => 'harness';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: TextButton(
          onPressed: () => takeStuckAction(widget.action, widget.item),
          child: Text(stuckActionLabel(widget.action, widget.item)),
        ),
      ),
    );
  }
}

const _hash = '89abcdef0123456789abcdef0123456789abcdef';

ServiceQueueItem _torrentItem(ServiceKey client) => ServiceQueueItem(
  service: client,
  id: _hash,
  title: 'Big Buck Bunny',
  progress: 0.47,
  clientLabel: client.title,
  clientService: client,
  clientInstanceId: '',
  downloadId: _hash,
  fault: InFlightFault.stalled,
);

const _book = ServiceQueueItem(
  service: ServiceKey.readarr,
  id: '7',
  title: 'Orbital',
  progress: 0.47,
  clientLabel: 'qBittorrent',
  clientService: ServiceKey.qbittorrent,
  downloadId: 'dl-orbital',
  fault: InFlightFault.stalled,
);

/// What the card would say now.
String? _noteOf(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(_Harness)),
).read(actedFaultsProvider)['harness']?.note;

void main() {
  // The remedy is offered on every torrent client; this holds that the
  // action goes to the client that was asked, with the torrent's own hash.
  testWidgets('Look for peers again reaches Transmission', (tester) async {
    final client = _RecordingTransmission();
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          ...await settingsScopeOverrides(
            configured: const [ServiceKey.transmission],
          ),
          transmissionClientProvider.overrideWith((ref) => client),
        ],
        child: MaterialApp(
          home: _Harness(item: _torrentItem(ServiceKey.transmission)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Look for peers again'));
    await tester.pumpAndSettle();

    expect(client.reannounced, [
      [_hash],
    ]);
  });

  testWidgets('Look for peers again reaches Deluge', (tester) async {
    final client = _RecordingDeluge();
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          ...await settingsScopeOverrides(
            configured: const [ServiceKey.deluge],
          ),
          delugeClientProvider.overrideWith((ref) => client),
        ],
        child: MaterialApp(
          home: _Harness(item: _torrentItem(ServiceKey.deluge)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Look for peers again'));
    await tester.pumpAndSettle();

    expect(client.reannounced, [
      [_hash],
    ]);
  });

  // A book's queue record is an \*arr record like any other: the write goes to
  // Readarr's queue, and to the Readarr this test is, not to a Radarr that was
  // the default arm of the type lookup.
  testWidgets('Try another download on a book reaches Readarr', (tester) async {
    final readarr = _RecordingReadarr();
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          ...await settingsScopeOverrides(
            configured: const [ServiceKey.readarr],
          ),
          readarrServiceProvider.overrideWith((ref) => readarr),
        ],
        child: MaterialApp(
          home: _Harness(item: _book, action: StuckAction.tryAnotherDownload),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Try another download'));
    await tester.pumpAndSettle();

    expect(readarr.removed, [(7, true, true)]);
    expect(
      _noteOf(tester),
      'Dropped\u00A0· Readarr is looking for another download',
    );
  });

  testWidgets('a client that will not let go keeps the download, and the card '
      'says so', (tester) async {
    final readarr = _RecordingReadarr.behindRelay();
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          ...await settingsScopeOverrides(
            configured: const [ServiceKey.readarr],
          ),
          readarrServiceProvider.overrideWith((ref) => readarr),
        ],
        child: const MaterialApp(
          home: _Harness(item: _book, action: StuckAction.tryAnotherDownload),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Try another download'));
    await tester.pumpAndSettle();

    expect(readarr.removed, [(7, true, true), (7, false, true)]);
    expect(
      _noteOf(tester),
      'Readarr is looking for another download\u00A0· qBittorrent did not '
      'remove this one',
    );
    expect(find.byType(SnackBar), findsNothing);
  });
}
