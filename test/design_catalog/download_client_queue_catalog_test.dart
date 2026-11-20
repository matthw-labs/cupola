@Tags(['catalog'])
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/widgets/service_overview.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/qbittorrent/presentation/qbittorrent_screen.dart';
import 'package:cupola/features/sabnzbd/presentation/sabnzbd_screen.dart';
import 'package:cupola/features/nzbget/presentation/nzbget_screen.dart';
import 'package:cupola/features/services/presentation/service_bar_action.dart';
import 'package:cupola/features/services/presentation/service_home_screen.dart';
import 'package:cupola/features/services/presentation/service_tab_scaffold.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/transmission/domain/models/transmission_models.dart';
import 'package:cupola/features/transmission/presentation/transmission_provider.dart';
import 'package:cupola/features/transmission/presentation/transmission_screen.dart';

import '../test_helpers/profiles/profiles.dart';
import 'catalog.dart';
import 'emby_world.dart';

void main() {
  catalogCard(
    'DownloadClientQueue',
    width: 1328,
    overrides: () => startEmbyWorld(
      Profiles.p4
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
        'Transmission Queue at 200%',
        (_) => _queue(),
        width: 390,
        height: 950,
        textScale: catalogTextScale,
        act: _openSort,
      ),
    ],
  );
}

Future<void> _openSort(WidgetTester tester, Finder scene) async {
  final sort = find.descendant(of: scene, matching: find.text('Sort'));
  if (sort.evaluate().isNotEmpty) await tester.tap(sort);
}

Widget _serviceQueue(ServiceKey service, Widget child) => EmbyWorldScope(
  child: ServiceHomeScreen(
    service: service,
    trailingAction: serviceBarAction(service),
    child: ServiceTabScaffold(
      service: service,
      tab: ServiceTab.queue,
      child: child,
    ),
  ),
);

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
  child: const ServiceHomeScreen(
    service: ServiceKey.transmission,
    child: ServiceTabScaffold(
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
