@Tags(['catalog'])
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/nzbget/presentation/nzbget_overview_screen.dart';
import 'package:cupola/features/qbittorrent/presentation/qbittorrent_overview_screen.dart';
import 'package:cupola/features/sabnzbd/presentation/sabnzbd_overview_screen.dart';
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
        'NZBGet Overview at 200%',
        (_) => _room(ServiceKey.nzbget, const NzbgetOverviewScreen()),
        width: 390,
        height: 740,
        textScale: catalogTextScale,
      ),
    ],
  );
}

Widget _room(ServiceKey service, Widget page) => EmbyWorldScope(
  child: ServiceHomeScreen(
    service: service,
    child: ServiceTabScaffold(
      service: service,
      tab: ServiceTab.overview,
      child: page,
    ),
  ),
);
