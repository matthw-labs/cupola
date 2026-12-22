@Tags(['catalog'])
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/truenas/domain/truenas_view.dart';
import 'package:cupola/features/truenas/presentation/storage/truenas_storage_screen.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';

import 'catalog.dart';
import 'truenas_disk_world.dart';
import 'truenas_world.dart';

/// The server most scenes draw: a healthy pool and a degraded one.
final _sharedWorld = [
  truenasClientProvider.overrideWithValue(TrueNasCatalogBackend()),
];

void main() {
  catalogCard(
    'TrueNasStorage',
    width: 1328,
    overrides: trueNasSceneBase,
    scenes: [
      CatalogScene(
        'Storage · a sound pool and a degraded one: each reads its state in '
        "the lexicon's word, never ZFS's uppercase one",
        (_) => trueNasPhone(trueNasShell(const TrueNasStorageScreen())),
        width: 390,
        height: 844,
        overrides: _sharedWorld,
      ),
      CatalogScene(
        'Text at 200% · Storage: the two pools at twice the reading size; '
        "each state word stays whole beside its name, the bar's own labels "
        'clamp at 1.3×',
        (_) => trueNasPhone(trueNasShell(const TrueNasStorageScreen())),
        width: 390,
        height: 844,
        textScale: catalogTextScale,
        overrides: _sharedWorld,
      ),
      // The rows read in the 720 reading well on a wide window, and stand at
      // the gutter on a tablet's (`ServiceTabWell`), not across the page.
      CatalogScene(
        'Storage · pools on a desktop window: the rows read in the 720 well',
        (_) => trueNasWindowTab(
          ServiceTab.storage,
          TrueNasView.pools,
          const TrueNasStorageScreen(),
        ),
        width: 1280,
        height: 900,
        platform: CatalogPlatform.desktop,
        id: 'storage-desktop-1280',
        overrides: _sharedWorld,
      ),
      CatalogScene(
        'Storage · pools on a tablet window: the rows read in the 720 well',
        (_) => trueNasWindowTab(
          ServiceTab.storage,
          TrueNasView.pools,
          const TrueNasStorageScreen(),
        ),
        width: 1180,
        height: 900,
        id: 'storage-tablet-1180',
        overrides: _sharedWorld,
      ),
      CatalogScene(
        'Storage · a pool ZFS calls healthy with errors on one of its disks: '
        'Has errors in amber, as the Overview says it',
        (_) => trueNasPhone(trueNasShell(const TrueNasStorageScreen())),
        width: 390,
        height: 500,
        overrides: trueNasSceneWorld(diskWorld(checksumErrorsOnSdb: 8)),
      ),
    ],
  );
}
