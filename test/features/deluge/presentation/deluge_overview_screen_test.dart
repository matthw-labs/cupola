import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/deluge/presentation/deluge_overview_screen.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';

import '../../../test_helpers/deluge_page.dart';
import '../../../test_helpers/fake_deluge_web.dart';

const _page = Scaffold(body: DelugeOverviewScreen());

Future<void> _pump(
  WidgetTester tester,
  FakeDelugeWeb web, {
  double textScale = 1,
}) => pumpDelugePage(
  tester,
  web,
  MediaQuery(
    data: MediaQueryData(
      size: const Size(420, 3600),
      textScaler: TextScaler.linear(textScale),
    ),
    child: _page,
  ),
  size: const Size(420, 3600),
);

List<String> _headers(WidgetTester tester) => [
  for (final header in tester.widgetList<SectionHeader>(
    find.byType(SectionHeader),
  ))
    header.title,
];

String? _subtitleOf(WidgetTester tester, String title) => tester
    .widget<SectionHeader>(
      find.byWidgetPredicate((w) => w is SectionHeader && w.title == title),
    )
    .subtitle;

/// Midnight today or two hours ago, whichever is later: always today.
int _today() {
  final now = DateTime.now();
  final midnight = DateTime(now.year, now.month, now.day);
  final ago = now.subtract(const Duration(hours: 2));
  return (ago.isBefore(midnight) ? midnight : ago).millisecondsSinceEpoch ~/
      1000;
}

void main() {
  testWidgets('draws the regions of the other torrent clients, in their '
      'order', (tester) async {
    await _pump(
      tester,
      delugeHolding(
        [
          delugeRow(1, more: const {'label': 'movies'}),
          delugeRow(2, state: 'Seeding', more: {'completed_time': _today()}),
        ],
        labels: const ['movies', 'tv'],
      ),
    );

    expect(_headers(tester), [
      'Needs you',
      'Queue',
      'Labels',
      'Session',
      'Finished today',
    ]);
    expect(find.text('Nothing stuck or errored'), findsOneWidget);
    expect(_subtitleOf(tester, 'Queue'), '2 torrents');
    expect(_subtitleOf(tester, 'Labels'), '2');
    expect(_subtitleOf(tester, 'Finished today'), '1');
    expect(find.text('Seed 2'), findsNWidgets(2));
    await closeDelugePage(tester);
  });

  testWidgets('one broken torrent leads, in the daemon\'s words; two are '
      'counted', (tester) async {
    MapEntry<String, Object?> broken(int id) => delugeRow(
      id,
      name: 'Broken $id',
      state: 'Error',
      more: const {'message': 'No space left on device', 'is_finished': false},
    );
    await _pump(tester, delugeHolding([broken(1)]));
    expect(find.text('1 torrent needs you'), findsOneWidget);
    expect(find.textContaining('No space left on device'), findsWidgets);

    await _pump(tester, delugeHolding([broken(1), broken(2)]));
    expect(find.text('2 torrents need you'), findsOneWidget);
    await closeDelugePage(tester);
  });

  testWidgets('a download with nothing arriving is stuck in the notice and in '
      'its row', (tester) async {
    await _pump(
      tester,
      delugeHolding([
        delugeRow(
          1,
          more: const {
            'download_payload_rate': 0,
            'time_since_transfer': 7200,
            'active_time': 7200,
          },
        ),
      ]),
    );
    expect(find.text('1 torrent needs you'), findsOneWidget);
    expect(find.text('Download 1\u00A0· Stuck'), findsOneWidget);
    expect(find.text('Stuck'), findsOneWidget);
    expect(find.text('Downloading'), findsNothing);
    await closeDelugePage(tester);
  });

  testWidgets('a Label plugin that is off is not an empty list of labels', (
    tester,
  ) async {
    await _pump(tester, delugeHolding([delugeRow(1)], labels: null));
    expect(find.text('The Label plugin is off'), findsOneWidget);
    expect(_subtitleOf(tester, 'Labels'), '—');

    await _pump(tester, delugeHolding([delugeRow(1)]));
    expect(find.text('No labels yet'), findsOneWidget);
    await closeDelugePage(tester);
  });

  testWidgets('a session that could not be read leaves the queue where it is', (
    tester,
  ) async {
    final web = delugeHolding([delugeRow(1)])
      ..replace('core.get_listen_port', const DelugeReply.error('no', code: 4));
    await _pump(tester, web);

    expect(find.text('Download 1'), findsOneWidget);
    expect(
      find.textContaining('its session settings are not shown'),
      findsOneWidget,
    );
    await closeDelugePage(tester);
  });

  testWidgets('nothing overflows at an accessibility reading size', (
    tester,
  ) async {
    await _pump(
      tester,
      delugeHolding(
        [
          delugeRow(1, more: const {'label': 'movies'}),
          delugeRow(2, state: 'Seeding', more: {'completed_time': _today()}),
        ],
        labels: const ['movies'],
      ),
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
    await closeDelugePage(tester);
  });

  testWidgets('a Deluge that was never set up gets its own door, and is asked '
      'nothing', (tester) async {
    final web = delugeHolding([]);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          ...delugeOverrides(web).skip(1),
          currentSettingsProvider.overrideWith((ref) => const SettingsModel()),
        ],
        child: const MaterialApp(home: _page),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(NotConfiguredPlaceholder), findsOneWidget);
    expect(web.calls, isEmpty);
  });
}
