@Tags(['catalog'])
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/capability/capability_scope.dart';
import 'package:cupola/core/widgets/app_bottom_sheet.dart';
import 'package:cupola/features/truenas/domain/models/data_protection.dart';
import 'package:cupola/core/widgets/service_overview.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/presentation/data_protection/truenas_data_protection_screen.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_section_scaffold.dart';

import '../test_helpers/capability_overrides.dart';
import '../test_helpers/settings_scope.dart';
import 'catalog.dart';
import 'truenas_protection_world.dart';
import 'truenas_world.dart';

/// The Protection tab mounted as the router mounts it: the tab's page under
/// the service's bar, with no views bar (Protection has no views).
Widget _protectionTab() => Scaffold(
  backgroundColor: Colors.transparent,
  body: TrueNasTabHost(
    tab: ServiceTab.protection,
    view: null,
    topPadding: ServiceOverviewPage.hostedTopPadding,
    child: const TrueNasDataProtectionScreen(),
  ),
);

/// The card's overrides: a configured connection and a key that may write. The
/// client is per scene (see [_backend]), so it is not set here: a provider
/// overridden twice in one container is an error.
Future<List<Override>> protectionCardOverrides() async => [
  ...await settingsScopeOverrides(configured: const [ServiceKey.truenas]),
  capabilityOverride({trueNasConnectionId: const CapabilityGrant.readWrite()}),
];

/// A sheet as the catalog frames it: the room behind it, the barrier, and the
/// sheet at the bottom, as the app's own sheet card draws it.
Widget _sheetFrame(Widget sheet) => Builder(
  builder: (context) => Stack(
    fit: StackFit.expand,
    children: [
      ColoredBox(color: Theme.of(context).colorScheme.surface),
      const ColoredBox(color: Colors.black54),
      Align(alignment: Alignment.bottomCenter, child: sheet),
    ],
  ),
);

List<Override> _backend(Map<String, Object?> world) => [
  truenasClientProvider.overrideWithValue(ProtectionCatalogBackend(world)),
];

void main() {
  final now = DateTime.now();

  // Scene 1: all ran. Three replications succeeded, two snapshot tasks (one
  // off), two pools scrubbed and scheduled, no cloud sync or rsync.
  final allRan = protectionWorld(
    pools: [
      protectionPool(
        id: 1,
        name: 'tank',
        scanEnded: now.subtract(const Duration(days: 4)),
      ),
      protectionPool(
        id: 2,
        name: 'backup',
        scanEnded: now.subtract(const Duration(days: 9)),
      ),
    ],
    replication: [
      protectionReplication(
        id: 1,
        name: 'flash-to-data',
        state: 'FINISHED',
        at: now.subtract(const Duration(hours: 3)),
        schedule: const {
          'minute': '0',
          'hour': '3',
          'dom': '*',
          'month': '*',
          'dow': '*',
        },
      ),
      protectionReplication(
        id: 2,
        name: 'media-to-backup',
        state: 'FINISHED',
        at: now.subtract(const Duration(days: 1)),
        schedule: const {
          'minute': '0',
          'hour': '0',
          'dom': '*',
          'month': '*',
          'dow': '0',
        },
      ),
      protectionReplication(
        id: 3,
        name: 'photos-to-offsite',
        state: 'FINISHED',
        at: now.subtract(const Duration(hours: 5)),
        schedule: const {
          'minute': '15',
          'hour': '*',
          'dom': '*',
          'month': '*',
          'dow': '*',
        },
      ),
    ],
    snapshots: [
      protectionSnapshot(
        id: 1,
        dataset: 'tank/media',
        recursive: true,
        schedule: const {
          'minute': '0',
          'hour': '*/2',
          'dom': '*',
          'month': '*',
          'dow': '*',
        },
        state: 'FINISHED',
        at: now.subtract(const Duration(hours: 1)),
      ),
      protectionSnapshot(
        id: 2,
        dataset: 'tank/photos',
        enabled: false,
        schedule: const {
          'minute': '30',
          'hour': '1',
          'dom': '*',
          'month': '*',
          'dow': '*',
        },
      ),
    ],
    scrubs: [
      protectionScrub(
        id: 1,
        pool: 'tank',
        schedule: const {
          'minute': '0',
          'hour': '0',
          'dom': '1',
          'month': '*',
          'dow': '*',
        },
      ),
      protectionScrub(
        id: 2,
        pool: 'backup',
        schedule: const {
          'minute': '0',
          'hour': '0',
          'dom': '15',
          'month': '*',
          'dow': '*',
        },
      ),
    ],
  );

  // Scene 2: a failure and an overdue pool. One replication failed with a
  // real-looking TrueNAS error, one pool was not scrubbed for 41 days and has
  // no task, one replication is running.
  final failedJson = protectionReplication(
    id: 1,
    name: 'flash-to-other',
    state: 'ERROR',
    at: now.subtract(const Duration(hours: 2)),
    error:
        "[EFAULT] Failed connecting to remote host 'nas2.lan': "
        'ssh: connect to host nas2.lan port 22: Connection refused',
    schedule: const {
      'minute': '0',
      'hour': '4',
      'dom': '*',
      'month': '*',
      'dow': '*',
    },
  );
  final failedTask = TrueNasProtectionTask.fromJson(
    TrueNasTaskKind.replication,
    Map<String, dynamic>.from(failedJson),
  );

  final failure = protectionWorld(
    pools: [
      protectionPool(
        id: 1,
        name: 'tank',
        scanEnded: now.subtract(const Duration(days: 2)),
      ),
      protectionPool(
        id: 2,
        name: 'archive',
        scanEnded: now.subtract(const Duration(days: 41)),
      ),
    ],
    replication: [
      failedJson,
      protectionReplication(
        id: 2,
        name: 'flash-to-data',
        state: 'RUNNING',
        schedule: const {
          'minute': '0',
          'hour': '3',
          'dom': '*',
          'month': '*',
          'dow': '*',
        },
      ),
    ],
    scrubs: [
      protectionScrub(
        id: 1,
        pool: 'tank',
        schedule: const {
          'minute': '0',
          'hour': '0',
          'dom': '1',
          'month': '*',
          'dow': '*',
        },
      ),
    ],
  );

  // Scene 3: no tasks at all. Pools are present and none was ever scrubbed.
  final noTasks = protectionWorld(
    pools: [
      protectionPool(id: 1, name: 'tank'),
      protectionPool(id: 2, name: 'backup'),
    ],
  );

  // A paused scrub and a finished scrub with no reported error count: the
  // paused one reads stopped (and can be run again), the finished one reads
  // Finished neutral, never green Clean.
  final pausedAndUnreported = protectionWorld(
    pools: [
      protectionPool(
        id: 1,
        name: 'tank',
        scan: const {
          'function': 'SCRUB',
          'state': 'SCANNING',
          'percentage': 42.0,
          'pause': true,
        },
      ),
      protectionPool(
        id: 2,
        name: 'backup',
        scan: {
          'function': 'SCRUB',
          'state': 'FINISHED',
          'end_time': truenasDate(now.subtract(const Duration(days: 2))),
        },
      ),
    ],
    scrubs: [
      protectionScrub(id: 1, pool: 'tank'),
      protectionScrub(id: 2, pool: 'backup'),
    ],
  );

  catalogCard(
    'TrueNasProtection',
    width: 1328,
    overrides: protectionCardOverrides,
    scenes: [
      CatalogScene(
        'Protection · all ran: three replications succeeded, two snapshot '
        'tasks (one off), two pools scrubbed and scheduled',
        (_) => trueNasPhone(_protectionTab()),
        width: 390,
        height: 844,
        overrides: _backend(allRan),
      ),
      CatalogScene(
        'Protection · a failure and an overdue pool: one replication failed, '
        'one pool not scrubbed for 41 days with no task, one replication '
        'running',
        (_) => trueNasPhone(_protectionTab()),
        width: 390,
        height: 844,
        overrides: _backend(failure),
      ),
      CatalogScene(
        'Protection · a paused scrub reads Scrub stopped at 42% neutral '
        'with Run now offered, and a finished scrub with no reported error '
        'count reads Finished neutral, not Clean',
        (_) => trueNasPhone(_protectionTab()),
        width: 390,
        height: 844,
        overrides: _backend(pausedAndUnreported),
      ),
      CatalogScene(
        'Protection · no tasks at all: the pools are present and never '
        'scrubbed',
        (_) => trueNasPhone(_protectionTab()),
        width: 390,
        height: 844,
        overrides: _backend(noTasks),
      ),
      CatalogScene(
        'Protection · the sheet of the failed replication: the failure in '
        'full, the facts, and Delete behind a question',
        (_) => _sheetFrame(
          AppBottomSheet(
            title: failedTask.title,
            child: TrueNasTaskSheet(task: failedTask, pool: null),
          ),
        ),
        width: 390,
        height: 844,
        overrides: _backend(failure),
      ),
      CatalogScene(
        'Text at 200% · Protection: the failure and the overdue pool at twice '
        'the reading size',
        (_) => trueNasPhone(_protectionTab()),
        width: 390,
        height: 844,
        textScale: catalogTextScale,
        overrides: _backend(failure),
      ),
      CatalogScene(
        'Protection · all ran on a desktop window: the rows read in the 720 '
        'well',
        (_) => _protectionTab(),
        width: 1328,
        height: 900,
        platform: CatalogPlatform.desktop,
        id: 'protection-desktop-1328',
        overrides: _backend(allRan),
      ),
    ],
  );
}
