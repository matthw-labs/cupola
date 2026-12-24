@Tags(['catalog'])
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/truenas/domain/models/app.dart';
import 'package:cupola/features/truenas/domain/models/dataset.dart';
import 'package:cupola/features/truenas/domain/truenas_dataset_words.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_apps_providers.dart';
import 'package:cupola/features/truenas/presentation/datasets/truenas_dataset_detail_screen.dart';
import 'package:cupola/features/truenas/presentation/datasets/truenas_dataset_providers.dart';
import 'package:cupola/features/truenas/data/dataset_api.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';
import 'package:material_ui/material_ui.dart';

import 'catalog.dart';
import 'truenas_world.dart';

/// The snapshots of tank/media for the scene that shows the list. The names
/// are given scrambled, as the server lists them; the page orders them by name.
///
/// Dates in the current year come from [catalogNow], so they show no year
/// whatever the machine's date (`formatShortDay` reads `DateTime.now()`, not
/// the catalog clock, so a fixed 2026 date would show its year once the
/// machine is in 2027). 2025 always shows its year.
TrueNasSnapshotCatalogBackend _snapshotsBackend() {
  final year = catalogNow.year;
  Map<String, Object?> listedRow(String name) => {
    'pool': 'tank',
    'name': 'tank/media@$name',
    'type': 'SNAPSHOT',
    'snapshot_name': name,
    'dataset': 'tank/media',
    'id': 'tank/media@$name',
  };
  Map<String, Object?> detailRow(String name, int used, DateTime created) => {
    'id': 'tank/media@$name',
    'name': 'tank/media@$name',
    'snapshot_name': name,
    'dataset': 'tank/media',
    'properties': {
      'used': {'parsed': used},
      'creation': {
        'parsed': {r'$date': created.millisecondsSinceEpoch},
      },
    },
  };
  final rows = {
    'auto-2026-12-08_02-00': detailRow(
      'auto-2026-12-08_02-00',
      3 * 1024 * 1024,
      DateTime(year, 12, 8, 2),
    ),
    'auto-2026-12-06_02-00': detailRow(
      'auto-2026-12-06_02-00',
      412 * 1024,
      DateTime(year, 12, 6, 2),
    ),
    'pre-upgrade': detailRow('pre-upgrade', 0, DateTime(year, 12, 8, 9)),
    'auto-2026-12-07_02-00': detailRow(
      'auto-2026-12-07_02-00',
      2 * 1024 * 1024,
      DateTime(year, 12, 7, 2),
    ),
    'manual-2025-11-30': detailRow(
      'manual-2025-11-30',
      640 * 1024 * 1024,
      DateTime(2025, 11, 30, 15),
    ),
  };
  return TrueNasSnapshotCatalogBackend(
    listed: [for (final name in rows.keys) listedRow(name)],
    details: {
      for (final entry in rows.entries) 'tank/media@${entry.key}': entry.value,
    },
  );
}

const _media = TrueNasDataset(
  id: 'tank/media',
  name: 'tank/media',
  pool: 'tank',
  type: 'FILESYSTEM',
);

void main() {
  catalogCard(
    'TrueNasDataset',
    width: 1328,
    overrides: trueNasCatalogOverrides,
    scenes: [
      CatalogScene(
        'Dataset · tank/media used by an SMB share and two apps: the owner, '
        'the access in words for mode 770, not encrypted',
        (_) => trueNasPhone(
          trueNasShell(
            const TrueNasDatasetDetailScreen(datasetId: 'tank/media'),
          ),
        ),
        width: 390,
        height: 844,
      ),
      CatalogScene(
        'Dataset · tank/media used by an SMB share, by the pool that holds '
        'containers and VMs (one sentence), and by an app read by its title, '
        'Jellyfin',
        (_) => trueNasPhone(
          trueNasShell(
            const TrueNasDatasetDetailScreen(datasetId: 'tank/media'),
          ),
        ),
        width: 390,
        height: 844,
        overrides: [
          truenasDatasetAttachmentsProvider.overrideWith(
            (ref, id) async => const [
              TrueNasDatasetAttachment(
                type: 'SMB Share',
                service: 'cifs',
                names: ['media'],
              ),
              TrueNasDatasetAttachment(
                type: 'Virtualization',
                service: 'virt',
                names: ['tank'],
              ),
              TrueNasDatasetAttachment(type: 'Apps', names: ['jellyfin']),
            ],
          ),
          truenasAppsProvider.overrideWith(
            (ref) async => const [
              TrueNasApp(name: 'jellyfin', title: 'Jellyfin', state: 'RUNNING'),
            ],
          ),
        ],
      ),
      CatalogScene(
        'Snapshots · listed by name, newest name first, as TrueNAS lists them; '
        "each row's used space and date read on their own, 0 B when nothing "
        'changed, the year only when it is another',
        (_) => trueNasPhone(
          trueNasShell(
            const TrueNasDatasetDetailScreen(datasetId: 'tank/media'),
          ),
        ),
        width: 390,
        height: 844,
        // The API, not the client: the card already overrides the client, and
        // a provider may be overridden once per container.
        overrides: [
          truenasDatasetApiProvider.overrideWithValue(
            TrueNasDatasetApi(_snapshotsBackend()),
          ),
        ],
        act: (tester, scene) async {
          await tester.dragUntilVisible(
            find.descendant(of: scene, matching: find.text('pre-upgrade')),
            find.descendant(of: scene, matching: find.byType(CustomScrollView)),
            const Offset(0, -300),
          );
          await tester.pump();
          await tester.pump();
        },
      ),
      CatalogScene(
        'Deleting tank/media · one question, no option: its snapshots go with '
        'it, the shares and tasks on it are deleted, the apps are stopped',
        (_) => trueNasQuestion(
          datasetDeleteQuestion(
            _media,
            hasChildren: false,
            attachments: const [
              TrueNasDatasetAttachment(type: 'SMB Share', names: ['media']),
              TrueNasDatasetAttachment(
                type: 'Snapshot Task',
                names: ['tank/media'],
              ),
              TrueNasDatasetAttachment(
                type: 'Apps',
                names: ['jellyfin', 'plex'],
              ),
            ],
            appTitles: const {'jellyfin': 'Jellyfin', 'plex': 'Plex'},
          ),
        ),
        width: 390,
        height: 520,
        id: 'dataset-delete-question',
      ),
      CatalogScene(
        'Deleting tank/media with datasets under it, while the server did not '
        'say what uses it',
        (_) => trueNasQuestion(
          datasetDeleteQuestion(_media, hasChildren: true, attachments: null),
        ),
        width: 390,
        height: 520,
        id: 'dataset-delete-children',
      ),
      CatalogScene(
        'Text at 200% · Dataset: the used-by sentences, the owner and the '
        'access words at twice the reading size; the rows keep their '
        'sentence whole and the page scrolls',
        (_) => trueNasPhone(
          trueNasShell(
            const TrueNasDatasetDetailScreen(datasetId: 'tank/media'),
          ),
        ),
        width: 390,
        height: 844,
        textScale: catalogTextScale,
      ),
    ],
  );
}
