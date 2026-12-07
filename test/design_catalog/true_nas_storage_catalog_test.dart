@Tags(['catalog'])
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/truenas/domain/truenas_view.dart';
import 'package:cupola/features/truenas/presentation/storage/truenas_storage_screen.dart';

import 'catalog.dart';
import 'truenas_world.dart';

void main() {
  catalogCard(
    'TrueNasStorage',
    width: 1328,
    overrides: trueNasCatalogOverrides,
    scenes: [
      CatalogScene(
        'Storage · a sound pool and a degraded one: each reads its state in '
        "the lexicon's word, never ZFS's uppercase one",
        (_) => trueNasPhone(trueNasShell(const TrueNasStorageScreen())),
        width: 390,
        height: 844,
      ),
      CatalogScene(
        'Text at 200% · Storage: the two pools at twice the reading size; '
        "each state word stays whole beside its name, the bar's own labels "
        'clamp at 1.3×',
        (_) => trueNasPhone(trueNasShell(const TrueNasStorageScreen())),
        width: 390,
        height: 844,
        textScale: catalogTextScale,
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
      ),
    ],
  );
}
