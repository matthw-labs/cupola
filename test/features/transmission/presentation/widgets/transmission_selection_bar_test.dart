/// Transmission's selection bar: the shared bar's words and reflow, carrying
/// this daemon's three list commands.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/models/service_kpi.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/features/services/domain/service_summary.dart';
import 'package:cupola/features/services/presentation/service_kpi_provider.dart';
import 'package:cupola/features/services/presentation/services_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/transmission/data/transmission_client.dart';
import 'package:cupola/features/transmission/domain/models/transmission_models.dart';
import 'package:cupola/features/transmission/presentation/transmission_provider.dart';
import 'package:cupola/features/transmission/presentation/transmission_screen.dart';

import '../../../../test_helpers/settings_scope.dart';

const _resumeKey = ValueKey('transmission-selection-resume');
const _stopKey = ValueKey('transmission-selection-stop');
const _deleteKey = ValueKey('transmission-selection-delete');
const _cancelKey = ValueKey('transmission-selection-cancel');

TransmissionTorrent _torrent(int id, String name) =>
    TransmissionTorrent.fromJson({
      'id': id,
      'hashString': 'hash$id',
      'name': name,
      'status': 4,
      'percentDone': 0.4,
      'totalSize': 1024 * 1024 * 1024,
      'leftUntilDone': 512 * 1024 * 1024,
      'rateDownload': 1048576,
      'eta': 600,
    });

class _RecordingTransmission extends TransmissionClient {
  _RecordingTransmission() : super(url: 'https://transmission.test');

  final List<List<String>> starts = [];
  final List<List<String>> stops = [];
  final List<({String ids, bool deleteData})> removals = [];

  @override
  Future<void> start(List<String> ids) async => starts.add(ids);

  @override
  Future<void> stop(List<String> ids) async => stops.add(ids);

  @override
  Future<void> removeTorrents(
    List<String> ids, {
    bool deleteLocalData = false,
  }) async => removals.add((ids: ids.join(','), deleteData: deleteLocalData));
}

Future<_RecordingTransmission> _pump(WidgetTester tester) async {
  final client = _RecordingTransmission();
  await tester.binding.setSurfaceSize(const Size(430, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));

  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        currentSettingsProvider.overrideWith(
          (ref) => settingsWith(transmissionUrl: 'https://transmission.test'),
        ),
        transmissionTorrentsProvider.overrideWith(
          (ref) async => [_torrent(1, 'Alpha.Release'), _torrent(2, 'Bravo')],
        ),
        transmissionPollingProvider.overrideWith((ref) {}),
        transmissionSessionProvider.overrideWith(
          (ref) async => TransmissionSession.fromJson(const {
            'version': '4.0.6',
            'rpc-version': 17,
          }),
        ),
        transmissionClientProvider.overrideWith((ref) => client),
        serviceSummaryProvider.overrideWith(
          (ref, service) async => ServiceSummary(
            service: service,
            status: ServiceSummaryStatus.online,
            host: 'transmission.test',
            version: '4.0.6',
          ),
        ),
        serviceKpiProvider.overrideWith(
          (ref, service) async => const <ServiceKpi>[],
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.darkTheme(),
        home: const TransmissionScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return client;
}

Future<void> _selectTwo(WidgetTester tester) async {
  await tester.longPress(find.text('Alpha.Release'));
  await tester.pumpAndSettle();
  expect(find.text('1 selected'), findsOneWidget);

  await tester.tap(find.text('Bravo'));
  await tester.pumpAndSettle();
  expect(find.text('2 selected'), findsOneWidget);
}

void main() {
  testWidgets('long press starts a selection and the bar acts on the list', (
    tester,
  ) async {
    final client = await _pump(tester);
    await _selectTwo(tester);

    await tester.tap(find.byKey(_resumeKey));
    await tester.pumpAndSettle();
    // One call for the whole selection, addressed by the durable id.
    expect(client.starts, [
      ['hash1', 'hash2'],
    ]);

    await tester.tap(find.byKey(_stopKey));
    await tester.pumpAndSettle();
    expect(client.stops, [
      ['hash1', 'hash2'],
    ]);
  });

  testWidgets('a tap with a selection running toggles the row, a tap without '
      'one would open the torrent', (tester) async {
    await _pump(tester);
    await tester.longPress(find.text('Alpha.Release'));
    await tester.pumpAndSettle();

    // The second tap takes the row out, rather than leaving for its page.
    await tester.tap(find.text('Alpha.Release'));
    await tester.pumpAndSettle();
    expect(find.textContaining('selected'), findsNothing);
  });

  testWidgets('Cancel ends the selection', (tester) async {
    await _pump(tester);
    await _selectTwo(tester);

    await tester.tap(find.byKey(_cancelKey));
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsNothing);
  });

  testWidgets('Remove torrents asks first, with the files as a second choice', (
    tester,
  ) async {
    final client = await _pump(tester);
    await _selectTwo(tester);

    await tester.tap(find.byKey(_deleteKey));
    await tester.pumpAndSettle();
    expect(find.text('Remove 2 torrents?'), findsOneWidget);

    // The default removes the torrents and leaves the data. Scoped to the
    // dialog: the bar's own cell carries the same words.
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Remove torrents'),
      ),
    );
    await tester.pumpAndSettle();
    expect(client.removals, [(ids: 'hash1,hash2', deleteData: false)]);
    // The selection is spent: the bar goes.
    expect(find.textContaining('selected'), findsNothing);
  });

  testWidgets('ticking the box deletes the data too, and the verb says so', (
    tester,
  ) async {
    final client = await _pump(tester);
    await _selectTwo(tester);

    await tester.tap(find.byKey(_deleteKey));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Also delete the downloaded files'));
    await tester.pumpAndSettle();
    expect(find.text('Remove and delete files'), findsOneWidget);

    await tester.tap(find.text('Remove and delete files'));
    await tester.pumpAndSettle();
    expect(client.removals, [(ids: 'hash1,hash2', deleteData: true)]);
  });
}
