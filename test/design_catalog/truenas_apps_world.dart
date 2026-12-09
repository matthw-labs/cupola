import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;

import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/domain/models/app.dart';
import 'package:cupola/features/truenas/domain/models/app_live.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_apps_providers.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';

/// A running app with a container, a published port, five folders (two long
/// paths that differ only at the end, one read only, one of them TrueNAS's
/// own, one an anonymous Docker volume) and notes: the app page with every section but the update. Its catalog
/// version is `1.12.4`, the number an earlier version is listed by.
const jellyfinApp = TrueNasApp(
  name: 'jellyfin',
  title: 'Jellyfin',
  state: 'RUNNING',
  humanVersion: '10.10.6_1.12.4',
  version: '1.12.4',
  portals: {'Web UI': 'https://nas.home.arpa:8096'},
  notes: '# Transcoding\nHardware transcoding uses the GPU passed to the app.',
  containers: [
    TrueNasAppContainer(
      serviceName: 'jellyfin',
      image: 'jellyfin/jellyfin:10.10.6',
      state: 'running',
      id: 'c1f0',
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
      source:
          '/mnt/data/AppsData/Jellyfin/Library/Metadata/Images/Collections/Posters/Thumbnails',
      destination: '/config/metadata/thumbs',
    ),
    TrueNasAppFolder(
      source:
          '/mnt/data/AppsData/Jellyfin/Library/Metadata/Images/Collections/Posters/Originals',
      destination: '/config/metadata/originals',
    ),
    TrueNasAppFolder(
      source: '/mnt/.ix-apps/app_mounts/jellyfin/config',
      destination: '/config',
      keptByTrueNas: true,
    ),
    TrueNasAppFolder(
      source:
          '/mnt/.ix-apps/docker/volumes/'
          'f5615c76b9d722d8018c31aff93f20f2b5e29086a15d0a8f96a163b04d910706/_data',
      destination: '/cache',
      dockerVolume:
          'f5615c76b9d722d8018c31aff93f20f2b5e29086a15d0a8f96a163b04d910706',
    ),
  ],
);

/// An app with an update waiting, a crashed container, and an earlier
/// version to go back to.
const radarrApp = TrueNasApp(
  name: 'radarr',
  title: 'Radarr',
  state: 'RUNNING',
  humanVersion: '6.0.4_2.4.1',
  version: '2.4.1',
  upgradeAvailable: true,
  latestVersion: '2.5.0',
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

/// Two containers on one host folder: Postgres keeps its data at its own path,
/// and a stopped `permissions` helper mounts the same folder at another, so
/// each folder line names the container that mounts it.
const vaultwardenApp = TrueNasApp(
  name: 'vaultwarden',
  title: 'Vaultwarden',
  state: 'RUNNING',
  containers: [
    TrueNasAppContainer(
      serviceName: 'postgres',
      image: 'postgres:17',
      state: 'running',
    ),
    TrueNasAppContainer(
      serviceName: 'permissions',
      image: 'busybox:1.37',
      state: 'exited',
    ),
  ],
  folders: [
    TrueNasAppFolder(
      source: '/mnt/data/AppsData/VaultWarden/PostgresData',
      destination: '/var/lib/postgresql',
      containers: ['postgres'],
    ),
    TrueNasAppFolder(
      source: '/mnt/data/AppsData/VaultWarden/PostgresData',
      destination: '/mnt/permission/postgres_postgres_data',
      readOnly: true,
      containers: ['permissions'],
    ),
  ],
);

/// An app version change with its package: 6.0.4 to 6.1.0, in package 2.5.0.
const radarrChangelog = TrueNasUpgradeSummary(
  upgradeHumanVersion: '6.1.0_2.5.0',
  upgradeVersion: '2.5.0',
  changelog:
      "<h2>What's new</h2><ul><li>Custom formats can match on release year.</li>"
      '<li>Faster queue refresh.</li><li>Fix for imports of multi-part movies.</li></ul>',
);

/// Plex with a package-only update: TrueNAS moves the package from 1.6.58 to
/// 1.6.59 and the app stays at 1.37.5.
const plexApp = TrueNasApp(
  name: 'plex',
  title: 'Plex',
  state: 'RUNNING',
  humanVersion: '1.37.5_1.6.58',
  version: '1.6.58',
  upgradeAvailable: true,
  latestVersion: '1.6.59',
);

final plexPackageSummary = TrueNasUpgradeSummary.fromJson(const {
  'upgrade_human_version': '1.37.5_1.6.59',
  'upgrade_version': '1.6.59',
  'changelog': 'Fix for a library scan that stalled on large folders.',
});

/// The app page's reads for one scene: the app, its changelog (null when the
/// read fails, or [summaryLoading] while it is still in flight), and the
/// package versions it can go back to.
List<Override> trueNasAppWorldOverrides(
  TrueNasApp app, {
  TrueNasUpgradeSummary? summary,
  List<String> rollback = const [],
  bool summaryLoading = false,
  TrueNasAppStats? stats,
}) => [
  truenasAppProvider.overrideWith((ref, name) async => app),
  // The live line shows only where a scene gives it figures; elsewhere the
  // stream has no answer and the line is absent, as it is on a failed read.
  truenasAppStatsProvider.overrideWith(
    (ref, name) => stats == null
        ? Stream<TrueNasAppStats?>.error(
            const TrueNasException('no figures in this scene'),
          )
        : Stream.value(stats),
  ),
  truenasAppUpgradeSummaryProvider.overrideWith((ref, name) async {
    // Never answers: the card shows its loading placeholder.
    if (summaryLoading) return Completer<TrueNasUpgradeSummary>().future;
    if (summary == null) throw StateError('the changelog did not answer');
    return summary;
  }),
  truenasAppRollbackVersionsProvider.overrideWith(
    (ref, name) async => rollback,
  ),
  truenasVersionProvider.overrideWith((ref) async => null),
];
