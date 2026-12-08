@Tags(['catalog'])
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/truenas/domain/truenas_view.dart';
import 'package:cupola/features/truenas/presentation/storage/truenas_disks_screen.dart';

import 'catalog.dart';
import 'truenas_disk_world.dart';
import 'truenas_world.dart';

void main() {
  catalogCard(
    'TrueNasDisks',
    width: 1328,
    overrides: trueNasSceneBase,
    scenes: [
      CatalogScene(
        'Disks · two disks in the pool tank and two in none, each with its '
        "temperature; the unused rows read unused, in the neutral ink",
        (_) => trueNasPhone(trueNasShell(const TrueNasDisksScreen())),
        width: 390,
        height: 844,
        overrides: trueNasSceneWorld(diskWorld()),
      ),
      CatalogScene(
        'Hot disk · sdb reads 72 °C against the 70 °C limit it reports: its '
        'temperature is amber in the pool section, the rest stays neutral',
        (_) => trueNasPhone(trueNasShell(const TrueNasDisksScreen())),
        width: 390,
        height: 844,
        overrides: trueNasSceneWorld(
          diskWorld(
            temperatures: const {
              'sdb': [72, 70],
              'sdc': 36,
              'sde': 33,
              'nvme0n1': 41,
              'sdd': 29,
            },
          ),
        ),
      ),
      CatalogScene(
        'Disks · a disk that reported an uncorrectable error: only its '
        'clause, reported 1 error, is amber; the rest of the row is plain',
        (_) => trueNasPhone(trueNasShell(const TrueNasDisksScreen())),
        width: 390,
        height: 844,
        overrides: trueNasSceneWorld(
          diskWorld(alerts: [uncorrectableAlert('sdb', 1)]),
        ),
      ),
      CatalogScene(
        'Text at 200% · Disks: the rows at twice the reading size; each '
        'disk name and its clause stay whole',
        (_) => trueNasPhone(trueNasShell(const TrueNasDisksScreen())),
        width: 390,
        height: 844,
        textScale: catalogTextScale,
        overrides: trueNasSceneWorld(
          diskWorld(alerts: [uncorrectableAlert('sdb', 1)]),
        ),
      ),
      CatalogScene(
        'Disks · on a desktop window: the rows read in the 720 well',
        (_) => trueNasWindowTab(
          ServiceTab.storage,
          TrueNasView.disks,
          const TrueNasDisksScreen(),
        ),
        width: 1280,
        height: 900,
        platform: CatalogPlatform.desktop,
        id: 'disks-desktop-1280',
        overrides: trueNasSceneWorld(diskWorld()),
      ),
    ],
  );
}
