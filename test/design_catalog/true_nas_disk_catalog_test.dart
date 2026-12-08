@Tags(['catalog'])
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/truenas/presentation/storage/truenas_disk_screen.dart';

import 'catalog.dart';
import 'truenas_disk_world.dart';
import 'truenas_world.dart';

void main() {
  catalogCard(
    'TrueNasDisk',
    width: 1328,
    overrides: trueNasSceneBase,
    scenes: [
      CatalogScene(
        'Errors reported, ZFS none · sdb reports 1 uncorrectable error and '
        'ZFS has counted none: the amber sentence, the counts, and the one '
        'remedy, Scrub pool tank',
        (_) => trueNasPhone(
          trueNasShell(const TrueNasDiskScreen(diskName: 'sdb')),
        ),
        width: 390,
        height: 844,
        overrides: trueNasSceneWorld(
          diskWorld(alerts: [uncorrectableAlert('sdb', 1)]),
        ),
      ),
      CatalogScene(
        'Healthy SSD · nvme0n1 is unused, reports no errors, never spins '
        'down, and reads 41 °C now; no ZFS rows and no remedy',
        (_) => trueNasPhone(
          trueNasShell(const TrueNasDiskScreen(diskName: 'nvme0n1')),
        ),
        width: 390,
        height: 844,
        overrides: trueNasSceneWorld(diskWorld()),
      ),
      CatalogScene(
        'Temperature unknown · sdc has no reading now and no range: each '
        'reads the em dash, never 0',
        (_) => trueNasPhone(
          trueNasShell(const TrueNasDiskScreen(diskName: 'sdc')),
        ),
        width: 390,
        height: 844,
        overrides: trueNasSceneWorld(
          diskWorld(temperatures: const {'sdc': null}, ranges: const {}),
        ),
      ),
      CatalogScene(
        'Text at 200% · sdb with its reported error: the sentence and the '
        'remedy at twice the reading size',
        (_) => trueNasPhone(
          trueNasShell(const TrueNasDiskScreen(diskName: 'sdb')),
        ),
        width: 390,
        height: 844,
        textScale: catalogTextScale,
        overrides: trueNasSceneWorld(
          diskWorld(alerts: [uncorrectableAlert('sdb', 1)]),
        ),
      ),
    ],
  );
}
