@Tags(['catalog'])
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/domain/pve_access.dart';
import 'package:cupola/features/proxmox/domain/pve_form.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_reports.dart';
import 'package:cupola/features/proxmox/presentation/console/pve_screen_page.dart';
import 'package:cupola/features/proxmox/presentation/console/pve_terminal_page.dart';
import 'package:cupola/features/proxmox/presentation/pages/pve_guest_page.dart';
import 'package:cupola/features/proxmox/presentation/pages/pve_hardware_page.dart';
import 'package:cupola/features/proxmox/presentation/pages/pve_node_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_allowance_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_collection_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_form_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/proxmox/presentation/rooms/pve_backups_screen.dart';
import 'package:cupola/features/proxmox/presentation/rooms/pve_guests_screen.dart';
import 'package:cupola/features/proxmox/presentation/rooms/pve_overview_screen.dart';
import 'package:cupola/features/proxmox/presentation/rooms/pve_system_screen.dart';
import 'package:cupola/features/proxmox/presentation/rooms/pve_tasks_screen.dart';

import '../test_helpers/profiles/profiles.dart';
import 'catalog.dart';

/// The demo world's Proxmox, answering at its own address inside the test: the
/// app's own client and parsers draw what comes back.
late ProfileHarness _world;

/// How far the connection goes in a scene, without the token it is kept with.
class _Allowed extends PveControlSetting {
  _Allowed(this.control) : super(WorldIds.proxmox);

  final PveControl control;

  @override
  PveControl build() => control;
}

/// A page as the app mounts it, over a container of its own.
class _Room extends StatefulWidget {
  const _Room(
    this.page, {
    this.control = PveControl.full,
    this.overrides = const [],
  });

  final Widget page;
  final PveControl control;

  /// What the demo world does not hold, for one scene.
  final List<Override> overrides;

  @override
  State<_Room> createState() => _RoomState();
}

class _RoomState extends State<_Room> {
  late final ProviderContainer _container = ProviderContainer(
    overrides: [
      ..._world.overrides,
      pveControlProvider(
        WorldIds.proxmox,
      ).overrideWith(() => _Allowed(widget.control)),
      ...widget.overrides,
    ],
    retry: (_, _) => null,
  );

  @override
  void dispose() {
    _container.dispose();
    super.dispose();
  }

  // A navigator of its own, so a question is asked over this scene alone.
  @override
  Widget build(BuildContext context) => UncontrolledProviderScope(
    container: _container,
    child: Navigator(
      onGenerateRoute: (_) =>
          PageRouteBuilder<void>(pageBuilder: (_, _, _) => widget.page),
    ),
  );
}

/// A replication that failed: the demo world replicates nothing.
const _replication = <String, Object?>{
  'id': '100-0',
  'guest': 100,
  'target': 'pve2',
  'schedule': '*/15',
  'last_sync': 1798095600,
  'next_sync': 1798099200,
  'fail_count': 2,
  'error': 'No route to host',
};

const _dockerRef = PveGuestRef(kind: PveGuestKind.vm, node: 'pve', vmid: 102);

const _docker = PveGuest(
  ref: _dockerRef,
  name: 'docker',
  state: PveGuestState.running,
);

Future<void> _wait(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Lets a console reach its first words. A socket gives the other end five
/// seconds to close, so the test lets them pass once the sheet is taken down.
Future<void> _console(WidgetTester tester, Finder _) async {
  await _wait(tester);
  addTearDown(() => tester.pump(const Duration(seconds: 6)));
}

void main() {
  catalogCard(
    'ProxmoxRooms',
    width: 470,
    overrides: () async {
      _world = await ProfileHarness.start(
        Profiles.p1.withConnection(WorldConnections.proxmox),
      );
      return const [];
    },
    scenes: [
      CatalogScene(
        'Overview · what needs you first, then the guests, the nodes, the '
        'latest tasks and the storages',
        (_) => const _Room(PveOverviewScreen(topPadding: 0)),
        width: 390,
        height: 1240,
      ),
      CatalogScene(
        'Guests · VMs and containers in one list, a command at the end of '
        'each row, a template with none',
        (_) => const _Room(PveGuestsScreen()),
        width: 390,
        height: 844,
      ),
      CatalogScene(
        'Backups · the jobs, how the last ones went, and what is kept where',
        (_) => const _Room(PveBackupsScreen()),
        width: 390,
        height: 980,
      ),
      CatalogScene(
        'Tasks · what the cluster did, whoever asked for it',
        (_) => const _Room(PveTasksScreen()),
        width: 390,
        height: 844,
      ),
      CatalogScene(
        'System · what Cupola may do, the nodes, and each part of the '
        'datacenter as one line that opens its page',
        (_) => const _Room(PveSystemScreen()),
        width: 390,
        height: 1240,
      ),
      CatalogScene(
        'A VM · its state, its commands and its figures, then its doors',
        (_) => const _Room(PveGuestPage(vmid: 100)),
        width: 390,
        height: 1240,
      ),
      CatalogScene(
        'A VM while Cupola only looks · the commands are dimmed and still '
        'take a tap',
        (_) => const _Room(PveGuestPage(vmid: 100), control: PveControl.look),
        width: 390,
        height: 640,
      ),
      CatalogScene(
        'Hardware · each device with the two or three parts that tell it from '
        'the others',
        (_) => const _Room(PveHardwarePage(guest: _docker)),
        width: 390,
        height: 1240,
      ),
      CatalogScene(
        'What is about to change · old and new side by side, and what it does '
        'beyond the setting',
        (_) => Material(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: PveReviewSheet(
              changes: const [
                PveChange(PveNumber('cores', 'Cores'), before: '2', after: '4'),
                PveChange(
                  PveFlag(
                    'onboot',
                    'Start with the node',
                    consequence: 'It starts by itself the next time.',
                  ),
                  before: null,
                  after: '1',
                ),
              ],
              onApply: () {},
              onKeep: () {},
            ),
          ),
        ),
        width: 390,
        height: 330,
      ),
      CatalogScene(
        'What Cupola may do · how far it goes, what the token holds, and the '
        'commands that make one',
        (_) => const _Room(PveAllowancePage(), control: PveControl.operate),
        width: 390,
        height: 1500,
      ),
      CatalogScene(
        'A node · its shell, its figures, its guests and its administration',
        (_) => const _Room(PveNodePage(node: 'pve')),
        width: 390,
        height: 1240,
      ),
      CatalogScene(
        'A replication that failed · what it said last, what can be done, and '
        'its log',
        (_) => _Room(
          PveRowPage(
            list: pveReplicationStatus,
            scope: const {'node': 'pve'},
            row: _replication,
          ),
          overrides: [
            pveReadProvider(
              const PveQuery('/nodes/pve/replication'),
            ).overrideWith((_) => const [_replication]),
          ],
        ),
        width: 390,
        height: 640,
        id: 'replication-failed',
      ),
      CatalogScene(
        'A container\'s console',
        (_) => const _Room(
          PveTerminalPage(
            title: 'adguard',
            subject: 'Console',
            path: '/nodes/pve/lxc/101',
            hint: 'If nothing shows, press Enter.',
          ),
        ),
        width: 390,
        height: 640,
        act: _console,
      ),
      CatalogScene(
        'A VM\'s screen, with the keys a phone does not have',
        (_) => const _Room(PveScreenPage(guest: _dockerRef, name: 'docker')),
        width: 390,
        height: 640,
        act: _console,
      ),
      CatalogScene(
        'Text at 200% · a guest\'s line wraps and its command keeps its place',
        (_) => const _Room(PveGuestsScreen()),
        width: 390,
        height: 1240,
        textScale: catalogTextScale,
      ),
    ],
  );
}
