@Tags(['catalog'])
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/widgets/app_bottom_sheet.dart';
import 'package:cupola/core/widgets/service_overview.dart';
import 'package:cupola/features/deluge/domain/models/deluge_models.dart';
import 'package:cupola/features/deluge/presentation/deluge_provider.dart';
import 'package:cupola/features/deluge/presentation/deluge_screen.dart';
import 'package:cupola/features/deluge/presentation/deluge_tab_screens.dart';
import 'package:cupola/features/deluge/presentation/deluge_torrent_detail_screen.dart';
import 'package:cupola/features/deluge/presentation/widgets/add_deluge_torrent.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/qbittorrent/presentation/qbittorrent_screen.dart';
import 'package:cupola/features/qbittorrent/presentation/qbittorrent_session_screen.dart';
import 'package:cupola/features/qbittorrent/presentation/widgets/torrent_tile.dart';
import 'package:cupola/features/services/domain/download_queue_sort.dart';
import 'package:cupola/features/sabnzbd/presentation/sabnzbd_provider.dart';
import 'package:cupola/features/sabnzbd/presentation/sabnzbd_screen.dart';
import 'package:cupola/features/sabnzbd/presentation/widgets/add_nzb_button.dart';
import 'package:cupola/features/sabnzbd/presentation/sabnzbd_tab_screens.dart';
import 'package:cupola/core/widgets/download_queue_tile.dart';
import 'package:cupola/features/nzbget/presentation/nzbget_screen.dart';
import 'package:cupola/features/nzbget/presentation/nzbget_tab_screens.dart';
import 'package:cupola/features/services/presentation/service_bar_action.dart';
import 'package:cupola/features/services/presentation/service_home_screen.dart';
import 'package:cupola/features/services/presentation/service_tab_scaffold.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/transmission/domain/models/transmission_models.dart';
import 'package:cupola/features/transmission/presentation/transmission_provider.dart';
import 'package:cupola/features/transmission/presentation/transmission_screen.dart';
import 'package:cupola/features/transmission/presentation/transmission_torrent_detail_screen.dart';
import 'package:cupola/features/transmission/presentation/widgets/transmission_torrent_tile.dart';

import '../test_helpers/profiles/profiles.dart';
import '../test_helpers/settings_scope.dart';
import 'catalog.dart';
import 'emby_world.dart';

void main() {
  catalogCard(
    'DownloadClientQueue',
    width: 1328,
    overrides: () => startEmbyWorld(
      Profiles.p4
          .withConnection(WorldConnections.deluge)
          .withConnection(WorldConnections.sabnzbd)
          .withConnection(WorldConnections.nzbget),
    ),
    scenes: [
      CatalogScene(
        'qBittorrent Queue',
        (_) => _serviceQueue(
          ServiceKey.qbittorrent,
          const QbittorrentScreen(
            topPadding: ServiceOverviewPage.hostedTopPadding,
          ),
        ),
        width: 390,
        height: 1000,
      ),
      CatalogScene(
        'qBittorrent Queue · Queue order',
        (_) => _withLocalNavigator(
          _serviceQueue(
            ServiceKey.qbittorrent,
            const QbittorrentScreen(
              topPadding: ServiceOverviewPage.hostedTopPadding,
            ),
          ),
        ),
        width: 390,
        height: 1000,
        id: 'qbittorrent-queue-order',
        act: _openSortMenu,
      ),
      CatalogScene(
        'qBittorrent Queue · row menu with the moves',
        (_) => _withLocalNavigator(
          _serviceQueue(
            ServiceKey.qbittorrent,
            const QbittorrentScreen(
              topPadding: ServiceOverviewPage.hostedTopPadding,
            ),
          ),
        ),
        width: 390,
        height: 1000,
        id: 'qbittorrent-row-menu',
        act: _openFirstRowMenu,
      ),
      CatalogScene(
        'qBittorrent Queue · selection',
        (_) => _serviceQueue(
          ServiceKey.qbittorrent,
          const QbittorrentScreen(
            topPadding: ServiceOverviewPage.hostedTopPadding,
          ),
        ),
        width: 390,
        height: 1000,
        id: 'qbittorrent-queue-selection',
        act: _selectTwo,
      ),
      CatalogScene(
        'qBittorrent Queue · selection at 200%',
        (_) => _serviceQueue(
          ServiceKey.qbittorrent,
          const QbittorrentScreen(
            topPadding: ServiceOverviewPage.hostedTopPadding,
          ),
        ),
        width: 390,
        height: 1200,
        textScale: catalogTextScale,
        id: 'qbittorrent-queue-selection-200',
        act: _selectTwo,
      ),
      CatalogScene(
        'qBittorrent Queue · selection in a wide window',
        (_) => _serviceQueue(
          ServiceKey.qbittorrent,
          const QbittorrentScreen(
            topPadding: ServiceOverviewPage.hostedTopPadding,
          ),
        ),
        width: 1200,
        height: 900,
        platform: CatalogPlatform.desktop,
        id: 'qbittorrent-queue-selection-desktop',
        act: _selectTwo,
      ),
      // The rows read in the 720 reading well on a wide window, and stand at
      // the gutter on a tablet's (`ServiceTabWell`), not across the page.
      CatalogScene(
        'qBittorrent Queue · desktop window',
        (_) => _serviceQueue(
          ServiceKey.qbittorrent,
          const QbittorrentScreen(
            topPadding: ServiceOverviewPage.hostedTopPadding,
          ),
        ),
        width: 1280,
        height: 900,
        platform: CatalogPlatform.desktop,
        id: 'qbittorrent-queue-desktop-1280',
      ),
      CatalogScene(
        'qBittorrent Queue · tablet window',
        (_) => _serviceQueue(
          ServiceKey.qbittorrent,
          const QbittorrentScreen(
            topPadding: ServiceOverviewPage.hostedTopPadding,
          ),
        ),
        width: 1180,
        height: 900,
        id: 'qbittorrent-queue-tablet-1180',
      ),
      CatalogScene(
        'qBittorrent Session',
        (_) => _serviceQueue(
          ServiceKey.qbittorrent,
          const QbittorrentSessionScreen(
            topPadding: ServiceOverviewPage.hostedTopPadding,
          ),
          tab: ServiceTab.session,
        ),
        width: 390,
        height: 1500,
      ),
      CatalogScene(
        'SABnzbd Queue',
        (_) => _serviceQueue(
          ServiceKey.sabnzbd,
          const SabnzbdScreen(
            showAppBar: false,
            topPadding: ServiceOverviewPage.hostedTopPadding,
          ),
        ),
        width: 390,
        height: 1000,
      ),
      CatalogScene(
        'SABnzbd Queue sort',
        (_) => _serviceQueue(
          ServiceKey.sabnzbd,
          const SabnzbdScreen(
            showAppBar: false,
            topPadding: ServiceOverviewPage.hostedTopPadding,
          ),
        ),
        width: 390,
        height: 1000,
        act: _openSort,
      ),
      CatalogScene(
        'NZBGet Queue',
        (_) => _serviceQueue(
          ServiceKey.nzbget,
          const NzbgetScreen(
            showAppBar: false,
            topPadding: ServiceOverviewPage.hostedTopPadding,
          ),
        ),
        width: 390,
        height: 1000,
      ),
      CatalogScene(
        'NZBGet Queue · selection',
        (_) => _serviceQueue(
          ServiceKey.nzbget,
          const NzbgetScreen(
            showAppBar: false,
            topPadding: ServiceOverviewPage.hostedTopPadding,
          ),
        ),
        width: 390,
        height: 1000,
        id: 'nzbget-queue-selection',
        act: _selectTwoJobs,
      ),
      CatalogScene(
        'NZBGet Servers',
        (_) => _serviceTab(
          ServiceKey.nzbget,
          ServiceTab.servers,
          const NzbgetServersScreen(
            topPadding: ServiceOverviewPage.hostedTopPadding,
          ),
        ),
        width: 390,
        height: 800,
        id: 'nzbget-servers',
      ),
      CatalogScene(
        'Transmission Queue',
        (_) => _queue(),
        width: 390,
        height: 1000,
      ),
      CatalogScene(
        'Transmission Queue sort',
        (_) => _queue(),
        width: 390,
        height: 1000,
        act: _openSort,
      ),
      CatalogScene(
        'Transmission Queue · selection',
        (_) => _queue(),
        width: 390,
        height: 1000,
        id: 'transmission-queue-selection',
        act: _selectTransmissionTwo,
      ),
      CatalogScene(
        'Transmission Queue at 200%',
        (_) => _queue(),
        width: 390,
        height: 950,
        textScale: catalogTextScale,
        act: _openSort,
      ),
      CatalogScene(
        'Transmission torrent Files',
        (_) => _torrentPage(),
        width: 390,
        height: 1000,
        id: 'transmission-torrent-files',
        act: _openFilesTab,
      ),
      CatalogScene(
        'Transmission torrent Trackers',
        (_) => _torrentPage(),
        width: 390,
        height: 1000,
        id: 'transmission-torrent-trackers',
        act: _openTrackersTab,
      ),
      CatalogScene(
        'Deluge Queue',
        (_) => _delugeTab(ServiceTab.queue),
        width: 390,
        height: 1000,
      ),
      CatalogScene(
        'Deluge Queue · selection',
        (_) => _delugeTab(ServiceTab.queue),
        width: 390,
        height: 1000,
        id: 'deluge-queue-selection',
        act: _selectTwoInDeluge,
      ),
      CatalogScene(
        'Deluge Queue · add a torrent, with a label from the plugin\'s list',
        (_) => _delugeTab(ServiceTab.queue, opens: true),
        width: 390,
        height: 1000,
        id: 'deluge-queue-add',
      ),
      CatalogScene(
        'Deluge torrent Files',
        (_) => _delugeTorrentPage(),
        width: 390,
        height: 1000,
        id: 'deluge-torrent-files',
        act: _openFilesTab,
      ),
      CatalogScene(
        'Deluge torrent Trackers',
        (_) => _delugeTorrentPage(),
        width: 390,
        height: 1000,
        id: 'deluge-torrent-trackers',
        act: _openTrackersTab,
      ),
      CatalogScene(
        'Deluge Labels',
        (_) => _delugeTab(ServiceTab.labels),
        width: 390,
        height: 1000,
        id: 'deluge-labels',
      ),
      CatalogScene(
        'Deluge Labels · the Label plugin is off',
        (_) => _delugeTab(ServiceTab.labels, labels: null),
        width: 390,
        height: 650,
        id: 'deluge-labels-off',
      ),
      CatalogScene(
        'Deluge Session',
        (_) => _delugeTab(ServiceTab.session),
        width: 390,
        height: 1700,
        id: 'deluge-session',
      ),
      // At the end, after every act that needs a pointer: the sheet is long,
      // and a gesture act this far down it lands past the window the harness
      // grows for its acts. None of these needs one (the sheet is opened
      // through the button's own ref, the selection is set through its
      // provider, the feeds are at rest).
      CatalogScene(
        'SABnzbd Queue · add by file',
        (_) => _addSheetOpen(
          _serviceQueue(
            ServiceKey.sabnzbd,
            const SabnzbdScreen(
              showAppBar: false,
              topPadding: ServiceOverviewPage.hostedTopPadding,
            ),
          ),
        ),
        width: 390,
        height: 1000,
        id: 'sabnzbd-add-by-file',
        overrides: [
          sabnzbdCategoriesProvider.overrideWith(
            (ref) async => const ['*', 'movies', 'tv'],
          ),
        ],
      ),
      CatalogScene(
        'SABnzbd Queue · selection',
        (_) => _serviceQueue(
          ServiceKey.sabnzbd,
          const SabnzbdScreen(
            showAppBar: false,
            topPadding: ServiceOverviewPage.hostedTopPadding,
          ),
        ),
        width: 390,
        height: 1000,
        id: 'sabnzbd-queue-selection',
        act: _selectTwoSabnzbdJobs,
      ),
      CatalogScene(
        'SABnzbd Feeds',
        (_) => _serviceTab(
          ServiceKey.sabnzbd,
          ServiceTab.feeds,
          const SabnzbdFeedsScreen(
            topPadding: ServiceOverviewPage.hostedTopPadding,
          ),
        ),
        width: 390,
        height: 800,
        id: 'sabnzbd-feeds',
      ),
    ],
  );
}

/// Transmission's torrent page, its Files and Trackers tabs opened in turn.
///
/// The torrent and its two one-id reads come from the capture's own shape
/// (`test/fixtures/transmission/`): one file wanted and high priority, one
/// not wanted; one tracker whose last announce failed, one backup that has
/// not announced yet with its swarm counts still unknown.
Widget _torrentPage() {
  final torrent = TransmissionTorrent.fromJson({
    'id': 2,
    'hashString': 'torrent-1',
    'name': 'Night Shift',
    'status': 4,
    'percentDone': 0.42,
    'totalSize': 1181392896,
    'sizeWhenDone': 1181392896,
    'leftUntilDone': 700000000,
    'rateDownload': 3145728,
    'rateUpload': 0,
    'eta': 220,
    'uploadRatio': 0.4,
    'files': [
      {
        'begin_piece': 0,
        'bytesCompleted': 600000000,
        'end_piece': 900,
        'length': 1181000000,
        'name': 'night-shift/night.shift.mkv',
      },
      {
        'begin_piece': 900,
        'bytesCompleted': 0,
        'end_piece': 905,
        'length': 392896,
        'name': 'night-shift/extras/sample.mkv',
      },
    ],
    'fileStats': [
      {'bytesCompleted': 600000000, 'priority': 1, 'wanted': true},
      {'bytesCompleted': 0, 'priority': 0, 'wanted': false},
    ],
    'priorities': [1, 0],
    'wanted': [1, 0],
    'trackerStats': [
      {
        'announce': 'https://tracker.example.org/announce',
        'announceState': 0,
        'downloadCount': 412,
        'hasAnnounced': true,
        'hasScraped': true,
        'host': 'tracker.example.org',
        'id': 0,
        'isBackup': false,
        'lastAnnouncePeerCount': 38,
        'lastAnnounceResult': 'connection timed out',
        'lastAnnounceSucceeded': false,
        'lastAnnounceTime': 1796890000,
        'lastScrapeResult': '',
        'lastScrapeSucceeded': true,
        'lastScrapeTime': 1796890000,
        'leecherCount': 17,
        'nextAnnounceTime': 1796893600,
        'nextScrapeTime': 1796893600,
        'scrape': 'https://tracker.example.org/scrape',
        'scrapeState': 1,
        'seederCount': 124,
        'sitename': 'Example Tracker',
        'tier': 0,
      },
      {
        'announce': 'https://backup.example.org/announce',
        'announceState': 0,
        'downloadCount': -1,
        'hasAnnounced': false,
        'hasScraped': false,
        'host': 'backup.example.org',
        'id': 1,
        'isBackup': true,
        'lastAnnouncePeerCount': 0,
        'lastAnnounceResult': '',
        'lastAnnounceSucceeded': false,
        'lastAnnounceTime': 0,
        'lastScrapeResult': '',
        'lastScrapeSucceeded': false,
        'lastScrapeTime': 0,
        'leecherCount': -1,
        'nextAnnounceTime': 0,
        'nextScrapeTime': 1796895430,
        'scrape': 'https://backup.example.org/scrape',
        'scrapeState': 1,
        'seederCount': -1,
        'sitename': 'Example Tracker',
        'tier': 0,
      },
    ],
  });
  return EmbyWorldScope(
    overrides: [
      currentSettingsProvider.overrideWith(
        (ref) => settingsWith(transmissionUrl: 'https://transmission.test'),
      ),
      transmissionTorrentsProvider.overrideWith((ref) async => [torrent]),
      transmissionTorrentFilesProvider.overrideWith(
        (ref, id) async => torrent.files,
      ),
      transmissionTorrentTrackersProvider.overrideWith(
        (ref, id) async => torrent.trackerStats,
      ),
      transmissionDetailPollingProvider.overrideWith((ref, id) {}),
    ],
    child: const TransmissionTorrentDetailScreen(id: 'torrent-1'),
  );
}

Future<void> _openFilesTab(WidgetTester tester, Finder scene) async {
  final tab = find.descendant(of: scene, matching: find.text('Files'));
  await tester.tap(tab);
  await tester.pumpAndSettle();
}

Future<void> _openTrackersTab(WidgetTester tester, Finder scene) async {
  final tab = find.descendant(of: scene, matching: find.text('Trackers'));
  await tester.tap(tab);
  await tester.pumpAndSettle();
}

/// The Add sheet as it stands open over the queue: the page under the modal
/// barrier, and the panel risen from the bottom edge. An open sheet is a
/// route of its own on the root navigator and paints above the page, outside
/// the sheet this capture takes, so the scene draws the same panel in place,
/// as the InviteSheet card does.
Widget _addSheetOpen(Widget queue) => Builder(
  builder: (context) => Stack(
    fit: StackFit.expand,
    children: [
      queue,
      const ColoredBox(color: Colors.black54),
      Align(
        alignment: Alignment.bottomCenter,
        // The panel at the height the sheet itself takes it: drawn in place
        // it would otherwise stretch to the scene's height.
        child: SizedBox(
          height: 400,
          child: AppBottomSheet(
            title: 'Add NZB',
            icon: Symbols.add_link_rounded,
            accent: ServiceKey.sabnzbd.accent,
            child: SabnzbdAddNzbForm(),
          ),
        ),
      ),
    ],
  ),
);

Future<void> _openSort(WidgetTester tester, Finder scene) async {
  final sort = find.descendant(of: scene, matching: find.text('Sort'));
  if (sort.evaluate().isNotEmpty) await tester.tap(sort);
}

/// A scene whose menus are drawn inside its own box.
///
/// A popup or a dropdown is a route on the nearest navigator, and the sheet is
/// captured as a repaint boundary: over the app's own navigator the menu would
/// be drawn above it and lost. A navigator of the scene's own puts it inside.
Widget _withLocalNavigator(Widget child) => Navigator(
  onGenerateRoute: (_) =>
      PageRouteBuilder<void>(pageBuilder: (context, _, _) => child),
);

/// The sort panel with its field open: the list of orders, Queue order among
/// them while the server is ordering its queue.
Future<void> _openSortMenu(WidgetTester tester, Finder scene) async {
  await _openSort(tester, scene);
  await tester.pumpAndSettle();
  final field = find.byType(DropdownButton<DownloadQueueSort>);
  if (field.evaluate().isNotEmpty) await tester.tap(field);
  await tester.pumpAndSettle();
}

/// The first row's ⋯, where the four queue moves live beside the commands.
/// Scoped to the row: the band above it carries a ⋯ of its own.
Future<void> _openFirstRowMenu(WidgetTester tester, Finder scene) async {
  final menu = find.descendant(
    of: find.descendant(of: scene, matching: find.byType(TorrentTile)).first,
    matching: find.byIcon(Symbols.more_vert_rounded),
  );
  await tester.tap(menu);
  await tester.pumpAndSettle();
}

/// Starts a queue selection with the long press the screen listens for, then
/// adds the row below it with a tap: the two gestures that put two torrents in
/// the bar. Both land on the torrents the world's qBittorrent answers with, so
/// the sheet shows the real queue's own rows, not a stand-in list.
///
/// At the default size both rows sit in the viewport. The taller bar at 200%
/// can leave the second pick below the fold, so only then is that row scrolled
/// to the middle of the list, each gesture is followed by a pump, and the
/// count proves both landed.
Future<void> _selectTwo(WidgetTester tester, Finder scene) async {
  Future<void> pick(int index, {required bool long}) async {
    final tile = find
        .descendant(of: scene, matching: find.byType(TorrentTile))
        .at(index);
    if (tile.hitTestable().evaluate().isEmpty) {
      await Scrollable.ensureVisible(tester.element(tile), alignment: 0.5);
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tile.hitTestable(), findsOneWidget);
    if (long) {
      await tester.longPress(tile);
    } else {
      await tester.tap(tile);
    }
  }

  await pick(0, long: true);
  await tester.pump(const Duration(milliseconds: 100));
  await pick(1, long: false);
  await tester.pump(const Duration(milliseconds: 100));
  expect(
    find.descendant(of: scene, matching: find.text('2 selected')),
    findsOneWidget,
  );
}

/// Transmission's selection, made the way the screen listens for it: a long
/// press on the first row, then a tap on the second.
Future<void> _selectTransmissionTwo(WidgetTester tester, Finder scene) async {
  final tiles = find.descendant(
    of: scene,
    matching: find.byType(TransmissionTorrentTile),
  );
  await tester.longPress(tiles.at(0));
  await tester.pump(const Duration(milliseconds: 100));
  final second = tiles.at(1);
  if (second.hitTestable().evaluate().isEmpty) {
    await Scrollable.ensureVisible(tester.element(second), alignment: 0.5);
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.tap(second);
  await tester.pump(const Duration(milliseconds: 100));
  expect(
    find.descendant(of: scene, matching: find.text('2 selected')),
    findsOneWidget,
  );
}

Widget _serviceQueue(
  ServiceKey service,
  Widget child, {
  ServiceTab tab = ServiceTab.queue,
}) => EmbyWorldScope(
  child: ServiceHomeScreen(
    service: service,
    trailingAction: serviceBarAction(service),
    child: ServiceTabScaffold(service: service, tab: tab, child: child),
  ),
);

Widget _serviceTab(ServiceKey service, ServiceTab tab, Widget child) =>
    EmbyWorldScope(
      child: ServiceHomeScreen(
        service: service,
        trailingAction: serviceBarAction(service),
        child: ServiceTabScaffold(service: service, tab: tab, child: child),
      ),
    );

/// Starts an NZBGet selection with the long press the screen listens for, then
/// adds the row below it with a tap: the two gestures that put two jobs in the
/// shared selection bar.
Future<void> _selectTwoJobs(WidgetTester tester, Finder scene) async {
  final tiles = find.descendant(
    of: scene,
    matching: find.byType(DownloadQueueTile),
  );
  await tester.longPress(tiles.at(0));
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tap(tiles.at(1));
  await tester.pump(const Duration(milliseconds: 100));
  expect(
    find.descendant(of: scene, matching: find.text('2 selected')),
    findsOneWidget,
  );
}

/// SABnzbd's selection, set through its selection provider rather than a
/// pointer gesture: its first job sits past the scene's clip on the long
/// sheet (its sections put a page of rows above it), where no gesture lands
/// in this harness. The long-press that sets exactly this state is proven in
/// the screen's own widget tests; this scene draws what it leads to.
Future<void> _selectTwoSabnzbdJobs(WidgetTester tester, Finder scene) async {
  final firstTile = find.descendant(
    of: scene,
    matching: find.byType(DownloadQueueTile),
  );
  final container = ProviderScope.containerOf(
    tester.element(firstTile.at(0)),
    listen: false,
  );
  final queue = await container.read(sabnzbdQueueProvider.future);
  final instanceId =
      container.read(activeInstanceProvider(ServiceKey.sabnzbd))?.id ?? '';
  container.read(selectedSabnzbdIdsProvider(instanceId).notifier).state = {
    for (final slot in queue.slots.take(2)) slot.nzoId,
  };
  await tester.pump(const Duration(milliseconds: 100));
  expect(
    find.descendant(of: scene, matching: find.text('2 selected')),
    findsOneWidget,
  );
}

/// Deluge's selection, set through its own provider for the reason SABnzbd's
/// is: the scene sits too far down the sheet for a long press.
Future<void> _selectTwoInDeluge(WidgetTester tester, Finder scene) async {
  final container = ProviderScope.containerOf(
    tester.element(
      find.descendant(of: scene, matching: find.byType(DelugeScreen)),
    ),
    listen: false,
  );
  final instanceId =
      container.read(activeInstanceProvider(ServiceKey.deluge))?.id ?? '';
  container.read(selectedDelugeHashesProvider(instanceId).notifier).state = {
    'torrent-1',
    'torrent-2',
  };
  await tester.pump(const Duration(milliseconds: 100));
  expect(
    find.descendant(of: scene, matching: find.text('2 selected')),
    findsOneWidget,
  );
}

/// One of Deluge's tabs, over the queue the Transmission scenes draw.
///
/// With [opens], the Add dialog stands over the page, inside the scene: the
/// navigator is the scene's own, under the world, so the dialog reads it too.
Widget _delugeTab(
  ServiceTab tab, {
  List<String>? labels = const ['movies', 'music', 'shows'],
  bool opens = false,
}) {
  final page = ServiceHomeScreen(
    service: ServiceKey.deluge,
    trailingAction: serviceBarAction(ServiceKey.deluge),
    child: ServiceTabScaffold(
      service: ServiceKey.deluge,
      tab: tab,
      child: switch (tab) {
        ServiceTab.labels => const DelugeLabelsScreen(
          topPadding: ServiceOverviewPage.hostedTopPadding,
        ),
        ServiceTab.session => const DelugeSessionScreen(
          topPadding: ServiceOverviewPage.hostedTopPadding,
        ),
        _ => const DelugeScreen(
          showAppBar: false,
          topPadding: ServiceOverviewPage.hostedTopPadding,
        ),
      },
    ),
  );
  return EmbyWorldScope(
    overrides: _delugeWorld(labels: labels),
    child: opens
        ? ClipRect(child: _withLocalNavigator(_DelugeAddOpen(child: page)))
        : page,
  );
}

class _DelugeAddOpen extends ConsumerStatefulWidget {
  const _DelugeAddOpen({required this.child});

  final Widget child;

  @override
  ConsumerState<_DelugeAddOpen> createState() => _DelugeAddOpenState();
}

class _DelugeAddOpenState extends ConsumerState<_DelugeAddOpen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // The dialog starts at the daemon's own folder, which it reads once.
      await ref.read(delugeSessionProvider.future);
      if (!mounted) return;
      await showDelugeAddTorrent(context, ref, useRootNavigator: false);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Deluge's torrent page, its Files and Trackers tabs opened in turn.
Widget _delugeTorrentPage() => EmbyWorldScope(
  overrides: [
    ..._delugeWorld(),
    delugeTorrentFilesProvider.overrideWith(
      (ref, hash) async => const [
        DelugeTorrentFile(
          index: 0,
          path: 'night-shift/night.shift.mkv',
          size: 1181000000,
          progress: 0.51,
          priority: DelugeFilePriority.high,
        ),
        DelugeTorrentFile(
          index: 1,
          path: 'night-shift/extras/sample.mkv',
          size: 392896,
          progress: 0,
          priority: DelugeFilePriority.skip,
        ),
      ],
    ),
    delugeTorrentTrackersProvider.overrideWith(
      (ref, hash) async => const [
        DelugeTracker(
          url: 'https://tracker.example.org/announce',
          message: 'connection timed out',
          fails: 3,
          verified: true,
          nextAnnounce: 1796893600,
          seeders: 124,
          leechers: 17,
          downloads: 412,
        ),
        DelugeTracker(url: 'https://backup.example.org/announce', tier: 1),
      ],
    ),
    delugeDetailPollingProvider.overrideWith((ref, hash) {}),
  ],
  child: const DelugeTorrentDetailScreen(hash: 'torrent-2'),
);

/// The same six torrents as [_queue], as `web.update_ui` tells them.
List<Override> _delugeWorld({
  List<String>? labels = const ['movies', 'music', 'shows'],
}) => [
  delugeSnapshotProvider.overrideWith(
    (ref) async => DelugeSnapshot(
      labels: labels,
      stats: const DelugeStats(
        downloadSpeed: 4718592,
        uploadSpeed: 2249682,
        hasIncomingConnections: true,
        freeSpace: 1979120929996,
      ),
      torrents: [
        _delugeTorrent(
          1,
          'Cosmos Laundromat',
          'Downloading',
          progress: 42,
          label: 'movies',
        ),
        _delugeTorrent(
          2,
          'Night Shift S02E04',
          'Downloading',
          progress: 40,
          rate: 3145728,
          label: 'shows',
        ),
        _delugeTorrent(
          3,
          'Tears of Steel',
          'Downloading',
          progress: 76,
          rate: 1572864,
          label: 'movies',
        ),
        _delugeTorrent(4, 'Spring', 'Queued', label: 'movies'),
        _delugeTorrent(5, 'Big Buck Bunny', 'Seeding', progress: 100),
        _delugeTorrent(6, 'Elephants Dream', 'Paused', progress: 55),
      ],
    ),
  ),
  delugeSessionProvider.overrideWith(
    (ref) async => const DelugeSession(
      version: '2.2.0',
      downloadLocation: '/mnt/tank/downloads',
      downloadLimitKb: 12000,
      activePort: 58291,
      upnp: true,
      natPmp: true,
      dht: true,
      peerExchange: true,
      localDiscovery: true,
      maxConnections: 200,
      maxConnectionsPerTorrent: 50,
      encryptionIn: DelugeEncryption.enabled,
      encryptionOut: DelugeEncryption.enabled,
      maxActiveDownloading: 3,
      maxActiveSeeding: 5,
      maxActive: 8,
      stopSeedAtRatio: true,
      stopSeedRatio: 2,
    ),
  ),
];

DelugeTorrent _delugeTorrent(
  int id,
  String name,
  String state, {
  double progress = 0,
  int rate = 0,
  String label = '',
}) => DelugeTorrent.fromJson('torrent-$id', {
  'name': name,
  'state': state,
  'message': 'OK',
  'progress': progress,
  'total_size': 1181392896,
  'total_wanted': 1181392896,
  'total_remaining': (1181392896 * (1 - progress / 100)).round(),
  'download_payload_rate': rate,
  'upload_payload_rate': state == 'Seeding' ? 2249682 : 0,
  'eta': rate == 0 ? 0 : (1181392896 * (1 - progress / 100) / rate).round(),
  'ratio': 1.42,
  'queue': id - 1,
  'is_finished': progress == 100,
  // Nothing for two hours, so the first one is stuck and not only slow.
  'time_since_transfer': id == 1 ? 7200 : 4,
  'active_time': 9000,
  'max_download_speed': -1,
  'max_upload_speed': -1,
  'num_peers': rate == 0 ? 0 : 12,
  'label': label,
}, readAt: DateTime.now().millisecondsSinceEpoch ~/ 1000);

Widget _queue() => EmbyWorldScope(
  overrides: [
    transmissionStatsProvider.overrideWith(
      (ref) async => TransmissionStats.fromJson({
        'downloadSpeed': 4718592,
        'uploadSpeed': 2249682,
        'torrentCount': 6,
        'activeTorrentCount': 4,
        'pausedTorrentCount': 1,
      }),
    ),
    transmissionTorrentsProvider.overrideWith(
      (ref) async => [
        _torrent(1, 'Cosmos Laundromat', 4, progress: 0.42, stalled: true),
        _torrent(2, 'Night Shift S02E04', 4, progress: 0.4, rate: 3145728),
        _torrent(3, 'Tears of Steel', 4, progress: 0.76, rate: 1572864),
        _torrent(4, 'Spring', 3),
        _torrent(5, 'Big Buck Bunny', 6, progress: 1),
        _torrent(6, 'Elephants Dream', 0, progress: 0.55),
      ],
    ),
  ],
  child: ServiceHomeScreen(
    service: ServiceKey.transmission,
    trailingAction: serviceBarAction(ServiceKey.transmission),
    child: const ServiceTabScaffold(
      service: ServiceKey.transmission,
      tab: ServiceTab.queue,
      child: TransmissionScreen(
        showAppBar: false,
        topPadding: ServiceOverviewPage.hostedTopPadding,
      ),
    ),
  ),
);

TransmissionTorrent _torrent(
  int id,
  String name,
  int status, {
  double progress = 0,
  int rate = 0,
  bool stalled = false,
}) => TransmissionTorrent.fromJson({
  'id': id,
  'hashString': 'torrent-$id',
  'name': name,
  'status': status,
  'queuePosition': id - 1,
  'percentDone': progress,
  'totalSize': 1181392896,
  'sizeWhenDone': 1181392896,
  'leftUntilDone': (1181392896 * (1 - progress)).round(),
  'eta': rate == 0 ? -1 : (1181392896 * (1 - progress) / rate).round(),
  'isStalled': stalled,
  'rateDownload': rate,
  'rateUpload': status == 6 ? 2249682 : 0,
  'uploadRatio': 1.42,
});
