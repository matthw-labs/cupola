@Tags(['catalog'])
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/deluge/presentation/deluge_overview_screen.dart';
import 'package:cupola/features/nzbget/presentation/nzbget_overview_screen.dart';
import 'package:cupola/features/qbittorrent/presentation/qbittorrent_overview_screen.dart';
import 'package:cupola/features/sabnzbd/domain/models/sabnzbd_models.dart';
import 'package:cupola/features/sabnzbd/presentation/sabnzbd_overview_screen.dart';
import 'package:cupola/features/sabnzbd/presentation/sabnzbd_provider.dart';
import 'package:cupola/features/transmission/domain/models/transmission_models.dart';
import 'package:cupola/features/transmission/presentation/transmission_provider.dart';
import 'package:cupola/features/transmission/presentation/transmission_overview_screen.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/services/presentation/service_home_screen.dart';
import 'package:cupola/features/services/presentation/service_tab_scaffold.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../test_helpers/profiles/profiles.dart';
import 'catalog.dart';
import 'emby_world.dart';

void main() {
  catalogCard(
    'DownloadServiceReadout',
    width: 1328,
    overrides: () => startEmbyWorld(
      Profiles.p1
          .withConnection(WorldConnections.qbittorrent)
          .withConnection(WorldConnections.transmission)
          .withConnection(WorldConnections.deluge)
          .withConnection(WorldConnections.sabnzbd)
          .withConnection(WorldConnections.nzbget),
    ),
    scenes: [
      CatalogScene(
        'qBittorrent Overview',
        (_) => _room(ServiceKey.qbittorrent, const QbittorrentOverviewScreen()),
        width: 390,
        height: 650,
      ),
      CatalogScene(
        'Transmission Overview',
        (_) =>
            _room(ServiceKey.transmission, const TransmissionOverviewScreen()),
        width: 390,
        height: 650,
      ),
      CatalogScene(
        'SABnzbd Overview',
        (_) => _room(ServiceKey.sabnzbd, const SabnzbdOverviewScreen()),
        width: 390,
        height: 650,
      ),
      CatalogScene(
        'NZBGet Overview',
        (_) => _room(ServiceKey.nzbget, const NzbgetOverviewScreen()),
        width: 390,
        height: 650,
      ),
      CatalogScene(
        'Transmission Overview at 200%',
        (_) =>
            _room(ServiceKey.transmission, const TransmissionOverviewScreen()),
        width: 390,
        height: 950,
        textScale: catalogTextScale,
      ),
      CatalogScene(
        'NZBGet Overview at 200%',
        (_) => _room(ServiceKey.nzbget, const NzbgetOverviewScreen()),
        width: 390,
        height: 740,
        textScale: catalogTextScale,
      ),
      CatalogScene(
        'Transmission Overview · the session totals and what finished today',
        (_) =>
            _room(ServiceKey.transmission, const TransmissionOverviewScreen()),
        width: 390,
        height: 1150,
        id: 'transmission-overview-session',
      ),
      CatalogScene(
        'qBittorrent Overview · what landed today',
        (_) => _room(ServiceKey.qbittorrent, const QbittorrentOverviewScreen()),
        width: 390,
        height: 1700,
        id: 'qbittorrent-overview-finished-today',
      ),
      CatalogScene(
        'SABnzbd Overview · the disk the next grab fills',
        (_) => _room(ServiceKey.sabnzbd, const SabnzbdOverviewScreen()),
        width: 390,
        height: 900,
        id: 'sabnzbd-overview-disk',
      ),
      CatalogScene(
        'SABnzbd Overview · a download SABnzbd gave no percentage',
        (_) => _room(
          ServiceKey.sabnzbd,
          const SabnzbdOverviewScreen(),
          overrides: [
            sabnzbdQueueProvider.overrideWith(
              (ref) async => SabnzbdQueue(
                paused: false,
                status: 'Downloading',
                kbPerSec: 2048,
                mbLeft: 1500,
                mb: 3000,
                timeLeft: '0:12:30',
                reportedSlots: 1,
                slots: const [
                  SabnzbdQueueSlot(
                    nzoId: 'SABnzbd_nzo_unmeasured',
                    filename: 'Unmeasured.Release.2026',
                    status: 'Downloading',
                    percentage: 0,
                    hasReportedPercentage: false,
                    category: 'movies',
                    timeLeft: '0:12:30',
                    mbLeft: 1500,
                    mb: 3000,
                  ),
                ],
              ),
            ),
          ],
        ),
        width: 390,
        height: 650,
        id: 'sabnzbd-overview-unmeasured',
      ),
      CatalogScene(
        'Transmission Overview · stalled a moment, not stuck',
        (_) => _room(
          ServiceKey.transmission,
          const TransmissionOverviewScreen(),
          overrides: [
            transmissionTorrentsProvider.overrideWith(
              (ref) async => [
                TransmissionTorrent.fromJson({
                  'id': 1,
                  'hashString': 'abcdef0123456789',
                  'name': 'JustStalled.Release',
                  'status': 4,
                  'percentDone': 0.4,
                  'totalSize': 1073741824,
                  'sizeWhenDone': 1073741824,
                  'leftUntilDone': 536870912,
                  'rateDownload': 0,
                  'rateUpload': 0,
                  'eta': 512,
                  'isStalled': true,
                  'activityDate': DateTime.now().millisecondsSinceEpoch ~/ 1000,
                  'addedDate': 1730000000,
                }),
              ],
            ),
          ],
        ),
        width: 390,
        height: 650,
        id: 'transmission-overview-just-stalled',
      ),
      CatalogScene(
        'NZBGet Overview · the disk the next grab fills',
        (_) => _room(ServiceKey.nzbget, const NzbgetOverviewScreen()),
        width: 390,
        height: 960,
        id: 'nzbget-overview-disk',
      ),
      CatalogScene(
        'Deluge Overview',
        (_) => _room(ServiceKey.deluge, const DelugeOverviewScreen()),
        width: 390,
        height: 650,
      ),
      CatalogScene(
        'Deluge Overview · labels, the session totals and what finished today',
        (_) => _room(ServiceKey.deluge, const DelugeOverviewScreen()),
        width: 390,
        height: 1500,
        id: 'deluge-overview-session',
      ),
    ],
  );
}

Widget _room(
  ServiceKey service,
  Widget page, {
  List<Override> overrides = const [],
}) => EmbyWorldScope(
  overrides: overrides,
  child: ServiceHomeScreen(
    service: service,
    child: ServiceTabScaffold(
      service: service,
      tab: ServiceTab.overview,
      child: page,
    ),
  ),
);
