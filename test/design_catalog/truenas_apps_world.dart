import 'package:flutter_riverpod/misc.dart' show Override;

import 'package:cupola/features/truenas/domain/models/app.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_apps_providers.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';

/// A running app with a container, a published port, two folders (one of
/// them TrueNAS's own) and notes: the app page with every section but the
/// update.
const jellyfinApp = TrueNasApp(
  name: 'jellyfin',
  title: 'Jellyfin',
  state: 'RUNNING',
  humanVersion: '10.10.6',
  portals: {'Web UI': 'https://nas.home.arpa:8096'},
  notes: '# Transcoding\nHardware transcoding uses the GPU passed to the app.',
  containers: [
    TrueNasAppContainer(
      serviceName: 'jellyfin',
      image: 'jellyfin/jellyfin:10.10.6',
      state: 'running',
    ),
  ],
  ports: [
    TrueNasAppPort(hostPort: 30013, containerPort: 8096, protocol: 'TCP'),
  ],
  folders: [
    TrueNasAppFolder(
      source: '/mnt/data/media',
      destination: '/media',
      readOnly: true,
    ),
    TrueNasAppFolder(
      source: '/mnt/.ix-apps/app_mounts/jellyfin/config',
      destination: '/config',
      keptByTrueNas: true,
    ),
  ],
);

/// An app with an update waiting, a crashed container, and an earlier
/// version to go back to.
const radarrApp = TrueNasApp(
  name: 'radarr',
  title: 'Radarr',
  state: 'RUNNING',
  humanVersion: '6.0.4',
  upgradeAvailable: true,
  latestVersion: '6.1.0',
  containers: [
    TrueNasAppContainer(
      serviceName: 'radarr',
      image: 'linuxserver/radarr:6.0.4',
      state: 'running',
    ),
    TrueNasAppContainer(
      serviceName: 'vpn',
      image: 'qmcgaw/gluetun:v3.40',
      state: 'crashed',
    ),
  ],
);

const radarrChangelog = TrueNasUpgradeSummary(
  upgradeHumanVersion: '6.1.0',
  changelog:
      "<h2>What's new</h2><ul><li>Custom formats can match on release year.</li>"
      '<li>Faster queue refresh.</li><li>Fix for imports of multi-part movies.</li></ul>',
);

/// The app page's reads for one scene: the app, its changelog (null when the
/// read fails), and the versions it can go back to.
List<Override> trueNasAppWorldOverrides(
  TrueNasApp app, {
  TrueNasUpgradeSummary? summary,
  List<String> rollback = const [],
}) => [
  truenasAppProvider.overrideWith((ref, name) async => app),
  truenasAppUpgradeSummaryProvider.overrideWith((ref, name) async {
    if (summary == null) throw StateError('the changelog did not answer');
    return summary;
  }),
  truenasAppRollbackVersionsProvider.overrideWith(
    (ref, name) async => rollback,
  ),
  truenasVersionProvider.overrideWith((ref) async => null),
];
