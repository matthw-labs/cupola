import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

import 'package:cupola/core/models/service_kpi.dart';
import 'package:cupola/core/widgets/download_queue_tile.dart';
import 'package:cupola/features/nzbget/data/nzbget_client.dart';
import 'package:cupola/features/nzbget/domain/models/nzbget_models.dart';
import 'package:cupola/features/nzbget/presentation/nzbget_provider.dart';
import 'package:cupola/features/nzbget/presentation/nzbget_screen.dart';
import 'package:cupola/features/services/domain/service_summary.dart';
import 'package:cupola/features/services/presentation/service_kpi_provider.dart';
import 'package:cupola/features/services/presentation/services_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';

import '../../../test_helpers/settings_scope.dart';
import '../../../test_helpers/tooltip_finders.dart';

final _configured = settingsWith(nzbgetUrl: 'http://nzbget.local:6789');

NzbgetGroup _group(int id) => NzbgetGroup.fromJson({
  'NZBID': id,
  'NZBName': 'Job.$id',
  'Status': 'DOWNLOADING',
  'Category': 'tv',
  'FileSizeMB': 4800,
  'RemainingSizeMB': 2400,
});

List<Override> _overrides(_RecordingNzbget client) => [
  currentSettingsProvider.overrideWith((ref) => _configured),
  serviceSummaryProvider.overrideWith(
    (ref, service) async => ServiceSummary(
      service: service,
      status: ServiceSummaryStatus.online,
      host: 'nzbget.local:6789',
      version: '21.1',
    ),
  ),
  serviceKpiProvider.overrideWith((ref, service) async => const <ServiceKpi>[]),
  nzbgetClientProvider.overrideWith((ref) => client),
  nzbgetQueueProvider.overrideWith((ref) async => [_group(1), _group(2)]),
  nzbgetStatusProvider.overrideWith(
    (ref) async => const NzbgetStatus(
      downloadRateBytes: 0,
      remainingSizeMb: 0,
      paused: false,
    ),
  ),
  nzbgetHistoryProvider.overrideWith(
    (ref) async => const <NzbgetHistoryItem>[],
  ),
];

Future<_RecordingNzbget> _pump(WidgetTester tester) async {
  final client = _RecordingNzbget();
  await tester.binding.setSurfaceSize(const Size(420, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: _overrides(client),
      child: const MaterialApp(home: NzbgetScreen()),
    ),
  );
  await tester.pumpAndSettle();
  return client;
}

Future<void> _selectBoth(WidgetTester tester) async {
  final tiles = find.byType(DownloadQueueTile);
  await tester.longPress(tiles.at(0));
  await tester.pumpAndSettle();
  await tester.tap(tiles.at(1));
  await tester.pumpAndSettle();
  expect(find.text('2 selected'), findsOneWidget);
}

void main() {
  testWidgets('a long press starts a selection and a tap adds to it', (
    tester,
  ) async {
    await _pump(tester);

    // No bar while nothing is selected, and every row keeps its own menu.
    expect(find.textContaining('selected'), findsNothing);
    expect(find.byUiTooltip('Actions for Job.1'), findsOneWidget);

    await _selectBoth(tester);

    expect(find.text('Resume'), findsOneWidget);
    expect(find.text('Stop'), findsOneWidget);
    expect(find.text('Remove jobs'), findsOneWidget);

    // The row's own menu steps aside: the bar acts on the selection then.
    expect(find.byUiTooltip('Actions for Job.1'), findsNothing);
    expect(find.byUiTooltip('Actions for Job.2'), findsNothing);
  });

  testWidgets('Stop asks NZBGet once, with every selected id', (tester) async {
    final client = await _pump(tester);
    await _selectBoth(tester);

    await tester.tap(find.byKey(const ValueKey('nzbget-selection-stop')));
    await tester.pumpAndSettle();

    // One `editqueue` carrying both ids, never one call a job.
    expect(client.edits, hasLength(1));
    expect(client.edits.single.command, 'GroupPause');
    expect(client.edits.single.ids, [1, 2]);
    expect(find.text('Jobs stopped'), findsOneWidget);
  });

  testWidgets('Cancel ends the selection and sends nothing', (tester) async {
    final client = await _pump(tester);
    await _selectBoth(tester);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(find.textContaining('selected'), findsNothing);
    expect(client.edits, isEmpty);
  });

  testWidgets('Remove asks, then deletes the whole set and clears the bar', (
    tester,
  ) async {
    final client = await _pump(tester);
    await _selectBoth(tester);

    await tester.tap(find.byKey(const ValueKey('nzbget-selection-remove')));
    await tester.pumpAndSettle();

    // A confirmation, in the lexicon's words, and not a red one.
    expect(find.text('Remove 2 jobs?'), findsOneWidget);
    expect(
      find.textContaining('NZBGet moves them to its history'),
      findsOneWidget,
    );
    expect(find.widgetWithText(FilledButton, 'Remove jobs'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Remove jobs'));
    await tester.pumpAndSettle();

    expect(client.edits, hasLength(1));
    expect(client.edits.single.command, 'GroupDelete');
    expect(client.edits.single.ids, [1, 2]);
    expect(find.text('Removed'), findsOneWidget);
    expect(find.textContaining('selected'), findsNothing);
  });
}

/// Records the queue edits NZBGet is asked for.
class _RecordingNzbget implements NzbgetClient {
  final edits = <({String command, List<int> ids})>[];

  @override
  Future<bool> editQueue(
    String command,
    List<int> ids, {
    int offset = 0,
    String editText = '',
  }) async {
    edits.add((command: command, ids: ids));
    return true;
  }

  @override
  Future<bool> pauseGroups(List<int> ids) => editQueue('GroupPause', ids);

  @override
  Future<bool> resumeGroups(List<int> ids) => editQueue('GroupResume', ids);

  @override
  Future<bool> deleteGroups(List<int> ids) => editQueue('GroupDelete', ids);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
