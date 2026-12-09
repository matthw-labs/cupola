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
        'Hot disk · sdb reads 72 °C against the 70 °C limit the disk reports: '
        'the amber Now row and the amber sentence, with no remedy',
        (_) => trueNasPhone(
          trueNasShell(const TrueNasDiskScreen(diskName: 'sdb')),
        ),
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
            // A disk this hot has run hot all week: the range holds it.
            ranges: const {
              'sdb': {'min': 63, 'max': 72, 'avg': 68.2},
              'sdc': {'min': 31, 'max': 39, 'avg': 35.2},
              'sde': {'min': 28, 'max': 36, 'avg': 32.1},
              'nvme0n1': {'min': 36, 'max': 45, 'avg': 40.6},
              'sdd': {'min': 27, 'max': 31, 'avg': 29.0},
            },
          ),
        ),
      ),
      CatalogScene(
        'Errors and heat · sdb reports 1 uncorrectable error and is at 72 °C: '
        'both sentences in one card, the errors first, the remedy after them',
        (_) => trueNasPhone(
          trueNasShell(const TrueNasDiskScreen(diskName: 'sdb')),
        ),
        width: 390,
        height: 844,
        overrides: trueNasSceneWorld(
          diskWorld(
            alerts: [uncorrectableAlert('sdb', 1)],
            temperatures: const {
              'sdb': [72, 70],
              'sdc': 36,
              'sde': 33,
              'nvme0n1': 41,
              'sdd': 29,
            },
            // A disk this hot has run hot all week: the range holds it.
            ranges: const {
              'sdb': {'min': 63, 'max': 72, 'avg': 68.2},
              'sdc': {'min': 31, 'max': 39, 'avg': 35.2},
              'sde': {'min': 28, 'max': 36, 'avg': 32.1},
              'nvme0n1': {'min': 36, 'max': 45, 'avg': 40.6},
              'sdd': {'min': 27, 'max': 31, 'avg': 29.0},
            },
          ),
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
