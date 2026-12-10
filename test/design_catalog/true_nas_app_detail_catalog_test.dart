@Tags(['catalog'])
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/truenas/domain/models/app_live.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_app_detail_screen.dart';

import 'catalog.dart';
import 'truenas_apps_world.dart';
import 'truenas_world.dart';

void main() {
  catalogCard(
    'TrueNasAppDetail',
    width: 1328,
    overrides: trueNasCatalogOverrides,
    scenes: [
      CatalogScene(
        'Running · an app with a container, a port, five folders (two long '
        'paths that differ only at the end, an anonymous Docker volume) and '
        'notes; Stop is the action, '
        'Open Jellyfin the page; Go back to 1.12.3 reads Now 1.12.4 under it',
        (_) => trueNasShell(const TrueNasAppDetailScreen(name: 'jellyfin')),
        width: 390,
        height: 1250,
        overrides: trueNasAppWorldOverrides(
          jellyfinApp,
          rollback: const ['1.12.3'],
        ),
      ),
      CatalogScene(
        'Running, live figures · the resource line under the state, in the '
        'data voice: CPU 3%, Memory 612 MB, Network 1.2 MB/s',
        (_) => trueNasShell(const TrueNasAppDetailScreen(name: 'jellyfin')),
        width: 390,
        height: 1250,
        overrides: trueNasAppWorldOverrides(
          jellyfinApp,
          rollback: const ['1.12.3'],
          stats: const TrueNasAppStats(
            appName: 'jellyfin',
            cpuPercent: 3.4,
            memoryBytes: 642252800,
            rxBytesPerSecond: 1000000,
            txBytesPerSecond: 200000,
          ),
        ),
      ),
      CatalogScene(
        'Running, a figure missing · the resource line under the state: '
        'CPU 3%, Memory —, Network —; a figure the event lacks is a dash, '
        'never 0 B',
        (_) => trueNasShell(const TrueNasAppDetailScreen(name: 'jellyfin')),
        width: 390,
        height: 1250,
        overrides: trueNasAppWorldOverrides(
          jellyfinApp,
          rollback: const ['1.12.3'],
          stats: const TrueNasAppStats(appName: 'jellyfin', cpuPercent: 3.4),
        ),
      ),
      CatalogScene(
        'Update available · the app moves, 6.0.4 to 6.1.0 with its package '
        '(2.4.1 to 2.5.0) under the changelog; one update action, Update to '
        '6.1.0; Go back to package 2.4.0 below',
        (_) => trueNasShell(const TrueNasAppDetailScreen(name: 'radarr')),
        width: 390,
        height: 1250,
        overrides: trueNasAppWorldOverrides(
          radarrApp,
          summary: radarrChangelog,
          rollback: const ['2.3.0', '2.4.0'],
        ),
      ),
      CatalogScene(
        'Update available, package only · Package 1.6.58 to 1.6.59 with a '
        'line that the app stays at 1.37.5; Update package to 1.6.59',
        (_) => trueNasShell(const TrueNasAppDetailScreen(name: 'plex')),
        width: 390,
        height: 1250,
        overrides: trueNasAppWorldOverrides(
          plexApp,
          summary: plexPackageSummary,
        ),
      ),
      CatalogScene(
        'Update available, summary loading · the versions are a placeholder '
        'until TrueNAS answers, never a version that can still change; the '
        'button reads Update',
        (_) => trueNasShell(const TrueNasAppDetailScreen(name: 'plex')),
        width: 390,
        height: 1250,
        overrides: trueNasAppWorldOverrides(plexApp, summaryLoading: true),
      ),
      CatalogScene(
        'Text at 200% · the running app at twice the reading size; each row '
        'grows to fit its line',
        (_) => trueNasShell(const TrueNasAppDetailScreen(name: 'jellyfin')),
        width: 390,
        height: 1250,
        textScale: catalogTextScale,
        overrides: trueNasAppWorldOverrides(jellyfinApp),
      ),
      CatalogScene(
        'Two containers on one folder · Vaultwarden: postgres and a stopped '
        'permissions helper mount PostgresData; each folder line starts with '
        'its container name',
        (_) => trueNasShell(const TrueNasAppDetailScreen(name: 'vaultwarden')),
        width: 390,
        height: 1250,
        overrides: trueNasAppWorldOverrides(vaultwardenApp),
      ),
      CatalogScene(
        'Update available, changelog unreadable · the card still offers the '
        'update with the package versions the app row knows and no text',
        (_) => trueNasShell(const TrueNasAppDetailScreen(name: 'radarr')),
        width: 390,
        height: 1250,
        overrides: trueNasAppWorldOverrides(radarrApp),
      ),
    ],
  );
}
