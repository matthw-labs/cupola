import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/models/service_kpi.dart';
import 'package:cupola/features/qbittorrent/domain/models/torrent.dart';
import 'package:cupola/features/qbittorrent/presentation/qbittorrent_provider.dart';
import 'package:cupola/features/qbittorrent/presentation/qbittorrent_screen.dart';
import 'package:cupola/features/services/domain/download_queue_sort.dart';
import 'package:cupola/features/services/presentation/service_kpi_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';

import '../../../test_helpers/settings_scope.dart';

Torrent _torrent(String name, {required int priority}) => Torrent.fromJson({
  'hash': name.toLowerCase(),
  'name': name,
  'state': 'downloading',
  'size': 1024 * 1024 * 1024,
  'progress': 0.4,
  'dlspeed': 1024,
  'eta': 600,
  'priority': priority,
});

Future<void> _pump(WidgetTester tester, List<Torrent> torrents) async {
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        currentSettingsProvider.overrideWith(
          (ref) => settingsWith(qbittorrentUrl: 'http://qb.test'),
        ),
        torrentsProvider.overrideWith((ref) async => torrents),
        allTorrentsProvider.overrideWith((ref) async => torrents),
        torrentPollingProvider.overrideWith((ref) {}),
        serviceKpiProvider.overrideWith(
          (ref, service) async => const <ServiceKpi>[],
        ),
      ],
      child: const MaterialApp(home: QbittorrentScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

/// The sort panel with its field open, the way a person opens it: the options
/// exist only in the dropdown's menu.
Future<void> _openSort(WidgetTester tester) async {
  await tester.tap(find.text('Sort'));
  await tester.pumpAndSettle();
  await tester.tap(find.byType(DropdownButton<DownloadQueueSort>));
  await tester.pumpAndSettle();
}

void main() {
  // WebUI API, *Get torrent list*: `priority` is the torrent's place in
  // qBittorrent's own queue, -1 when queueing is off or the torrent is seeding.
  testWidgets('Queue order joins the sort list when the server has a queue', (
    tester,
  ) async {
    await _pump(tester, [
      _torrent('Alpha', priority: 2),
      _torrent('Bravo', priority: 0),
    ]);
    await _openSort(tester);

    expect(find.text('Queue order'), findsOneWidget);
  });

  testWidgets('and is withheld when no torrent has a place', (tester) async {
    await _pump(tester, [
      _torrent('Alpha', priority: -1),
      _torrent('Bravo', priority: -1),
    ]);
    await _openSort(tester);

    expect(find.text('Queue order'), findsNothing);
  });

  testWidgets('sorting by it puts the first place first, not the A-Z one', (
    tester,
  ) async {
    await _pump(tester, [
      _torrent('Alpha', priority: 2),
      _torrent('Bravo', priority: 0),
    ]);
    await _openSort(tester);
    await tester.tap(find.text('Queue order').last);
    await tester.pumpAndSettle();

    expect(
      tester.getTopLeft(find.text('Bravo')).dy,
      lessThan(tester.getTopLeft(find.text('Alpha')).dy),
    );
  });
}
