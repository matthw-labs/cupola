@Tags(['catalog'])
library;

import 'package:flutter_test/flutter_test.dart';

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
        'Running · an app with a container, a port, two folders and notes; '
        'Stop is the action, Open Jellyfin the page',
        (_) => trueNasShell(const TrueNasAppDetailScreen(name: 'jellyfin')),
        width: 390,
        height: 1250,
        overrides: trueNasAppWorldOverrides(jellyfinApp),
      ),
      CatalogScene(
        'Update available · 6.0.4 to 6.1.0 with the changelog, the stop '
        'sentence and one update action; Go back to an earlier version below',
        (_) => trueNasShell(const TrueNasAppDetailScreen(name: 'radarr')),
        width: 390,
        height: 1250,
        overrides: trueNasAppWorldOverrides(
          radarrApp,
          summary: radarrChangelog,
          rollback: const ['6.0.2', '6.0.3'],
        ),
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
        'Update available, changelog unreadable · the card still offers the '
        'update with the versions it knows and no text',
        (_) => trueNasShell(const TrueNasAppDetailScreen(name: 'radarr')),
        width: 390,
        height: 1250,
        overrides: trueNasAppWorldOverrides(radarrApp),
      ),
    ],
  );
}
