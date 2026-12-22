@Tags(['catalog'])
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/truenas/presentation/storage/truenas_pool_detail_screen.dart';

import 'catalog.dart';
import 'truenas_disk_world.dart';
import 'truenas_world.dart';

void main() {
  catalogCard(
    'TrueNasPool',
    width: 1328,
    overrides: trueNasSceneBase,
    scenes: [
      CatalogScene(
        'Scrubbing 42% · a running scrub: a determinate bar, about 2 h left '
        'with no errors so far, and the two controls, Pause and Cancel scrub; the '
        'start icon is not offered over it',
        (_) => trueNasPhone(
          trueNasShell(const TrueNasPoolDetailScreen(poolName: 'tank')),
        ),
        width: 390,
        height: 844,
        overrides: trueNasSceneWorld(diskWorld(scan: scrubbingScan)),
      ),
      CatalogScene(
        'Text at 200% · the scrub card at twice the reading size; the bar and '
        'both controls stay whole',
        (_) => trueNasPhone(
          trueNasShell(const TrueNasPoolDetailScreen(poolName: 'tank')),
        ),
        width: 390,
        height: 844,
        textScale: catalogTextScale,
        overrides: trueNasSceneWorld(diskWorld(scan: scrubbingScan)),
      ),
      CatalogScene(
        'Scrub stopped at 42% · the same bar, kept where it stopped, with the '
        'dim line The scrub waits until you start it again; Start again and '
        'Cancel scrub',
        (_) => trueNasPhone(
          trueNasShell(const TrueNasPoolDetailScreen(poolName: 'tank')),
        ),
        width: 390,
        height: 844,
        overrides: trueNasSceneWorld(diskWorld(scan: pausedScan)),
      ),
      CatalogScene(
        'Finished scrub · the last scan ended Sun 7 Dec 2025 and TrueNAS '
        'reports it at 101%: the row reads Finished with the date, and no '
        'percentage',
        (_) => trueNasPhone(
          trueNasShell(const TrueNasPoolDetailScreen(poolName: 'tank')),
        ),
        width: 390,
        height: 844,
        overrides: trueNasSceneWorld(diskWorld(scan: finishedScan)),
      ),
      CatalogScene(
        'State unknown vdev · the vdev carries no status: State unknown in '
        'the neutral tone, never amber',
        (_) => trueNasPhone(
          trueNasShell(const TrueNasPoolDetailScreen(poolName: 'tank')),
        ),
        width: 390,
        height: 844,
        overrides: trueNasSceneWorld(diskWorld(vdevStatus: 'UNKNOWN')),
      ),
      CatalogScene(
        'Disks with temperatures · a healthy pool with no scan: each disk row '
        'names its size, type and state, with its temperature, and opens the '
        'disk’s page',
        (_) => trueNasPhone(
          trueNasShell(const TrueNasPoolDetailScreen(poolName: 'tank')),
        ),
        width: 390,
        height: 844,
        overrides: trueNasSceneWorld(diskWorld()),
      ),
      CatalogScene(
        'Errors on one disk · ZFS still calls the pool healthy; the page says '
        'Has errors, over the disk that has them',
        (_) => trueNasPhone(
          trueNasShell(const TrueNasPoolDetailScreen(poolName: 'tank')),
        ),
        width: 390,
        height: 844,
        overrides: trueNasSceneWorld(diskWorld(checksumErrorsOnSdb: 8)),
      ),
    ],
  );
}
