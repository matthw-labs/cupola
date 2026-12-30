/// The Proxmox rooms in the app itself, over a demo world that lives: from a
/// failed backup to its log, a guest stopped and started, a setting changed
/// and read back, and the two locks that hold a control back.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/router.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/features/proxmox/data/pve_client.dart';
import 'package:cupola/features/proxmox/domain/pve_access.dart';
import 'package:cupola/features/proxmox/presentation/pve_allowance_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';

import '../../test_helpers/profiles/profiles.dart';
import '../../test_helpers/tooltip_finders.dart';

class _Room {
  _Room(this.tester, this.harness, this.container, this.router);

  final WidgetTester tester;
  final ProfileHarness harness;
  final ProviderContainer container;
  final GoRouter router;

  static Future<_Room> open(
    WidgetTester tester,
    String location, {
    PveControl control = PveControl.full,
    Size size = const Size(390, 1600),
    ConnectionBehaviour? behaviour,
    void Function(ProfileNetwork network)? before,
  }) async {
    final house = Profiles.p1.withConnection(WorldConnections.proxmox);
    final harness = await ProfileHarness.start(
      behaviour == null
          ? house
          : house.withBehaviour(WorldIds.proxmox, behaviour),
    );
    harness.network
      ..live()
      ..followFakeTime(tester.binding);
    before?.call(harness.network);
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final container = harness.container(retry: (_, _) => null);
    await container
        .read(pveControlProvider(WorldIds.proxmox).notifier)
        .allow(control);
    final router = container.read(routerProvider)..go(location);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: AppTheme.darkTheme(),
          routerConfig: router,
        ),
      ),
    );
    final room = _Room(tester, harness, container, router);
    await room.settle();
    return room;
  }

  /// Turns fake time in steps, letting real isolates answer. Not until idle:
  /// an open room polls, and the shell animates.
  Future<void> settle([int steps = 20]) async {
    for (var i = 0; i < steps; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 2)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> tap(Finder finder) async {
    await tester.ensureVisible(finder.first);
    await tester.pump();
    await tester.tap(finder.first);
    await settle();
  }

  /// What was sent to the server that was not a read, `POST /nodes/…`.
  List<String> get writes => [
    for (final request in harness.network.requestsTo(WorldIds.proxmox))
      if (request.method != 'GET')
        '${request.method} ${request.path.replaceFirst('/api2/json', '')}',
  ];

  Iterable<NetworkRequest> sent(String verb) => harness.network
      .requestsTo(WorldIds.proxmox)
      .where((request) => request.method == verb);

  /// Something asked of the server behind the page's back.
  Future<T> elsewhere<T>(Future<T> Function(PveClient client) ask) async {
    late final T answer;
    await tester.runAsync(
      () async => answer = await ask(container.read(pveClientProvider)),
    );
    return answer;
  }

  /// What the rows of [list] hold under [key] now, in their order.
  Future<List<Object?>> held(String list, String key) => elsewhere(
    (client) async => [for (final row in await client.rows(list)) row[key]],
  );

  Future<void> close() async {
    expect(tester.takeException(), isNull);
    await harness.unmount(tester);
    await tester.pump(const Duration(seconds: 10));
  }
}

void main() {
  testWidgets('a backup that failed leads from the Overview to the line of '
      'the log that explains it', (tester) async {
    final room = await _Room.open(tester, ServiceRoutes.proxmoxOverview);
    expect(find.text('Needs you'), findsOneWidget);
    await room.tap(find.text('vaultwarden'));
    expect(find.text('Failed'), findsWidgets);
    expect(find.textContaining("command 'mount -o"), findsOneWidget);
    await room.close();
  });

  testWidgets('a replication that failed leads to its log', (tester) async {
    Object lines(List<String> said) => {
      'data': [
        for (final (index, line) in said.indexed) {'n': index + 1, 't': line},
      ],
      'total': said.length,
    };
    final room = await _Room.open(
      tester,
      ServiceRoutes.proxmoxNode('pve'),
      before: (network) => network
        ..on(
          WorldIds.proxmox,
          'GET',
          '/api2/json/nodes/pve/replication',
          (_) => NetworkReply.json({
            'data': [
              {
                'id': '100-0',
                'guest': 100,
                'target': 'pve2',
                'fail_count': 2,
                'error': 'No route to host',
              },
            ],
          }),
        )
        ..on(
          WorldIds.proxmox,
          'GET',
          '/api2/json/nodes/pve/replication/100-0/log',
          (_) => NetworkReply.json(
            lines(const [
              '100-0: start replication job',
              '100-0: end replication job with error: No route to host',
            ]),
          ),
        ),
    );
    // The area, not the heading over the node's guests.
    await room.tap(
      find.text('Templates, replication, and commands for all of them'),
    );
    await room.tap(find.text('Replication'));
    await room.tap(find.text('Guest 100 to pve2'));
    await room.tap(find.text('Log'));
    expect(find.text('100-0: start replication job'), findsOneWidget);
    expect(room.writes, isEmpty);
    await room.close();
    // Without semantics for the reason the loop below gives.
  }, semanticsEnabled: false);

  testWidgets('a guest is shut down after it is asked, and the row says so', (
    tester,
  ) async {
    final room = await _Room.open(tester, ServiceRoutes.proxmoxGuest(100));
    await room.tap(find.text('Shut down'));
    expect(find.text('Shut down VM?'), findsOneWidget);
    expect(room.writes, isEmpty);
    await room.tap(find.text('Shut down VM'));
    await room.settle(40);
    expect(room.writes, ['POST /nodes/pve/qemu/100/status/shutdown']);
    expect(find.text('Stopped'), findsWidgets);
    expect(find.text('Start'), findsOneWidget);
    await room.close();
  });

  testWidgets('a connection that only looks sends nothing, and says where '
      'that changes', (tester) async {
    final room = await _Room.open(
      tester,
      ServiceRoutes.proxmoxGuest(100),
      control: PveControl.look,
    );
    await room.tap(find.text('Shut down'));
    expect(find.text('Cupola only looks at this Proxmox'), findsOneWidget);
    await room.tap(find.text('Choose how far it goes'));
    expect(find.byType(PveAllowancePage), findsOneWidget);
    expect(room.writes, isEmpty);
    await room.close();
  });

  testWidgets('everyday commands stop short of a console', (tester) async {
    final room = await _Room.open(
      tester,
      ServiceRoutes.proxmoxGuest(100),
      control: PveControl.operate,
    );
    await room.tap(find.text('Console'));
    expect(find.text('Cupola stops at everyday commands here'), findsOneWidget);
    expect(room.writes, isEmpty);
    await room.close();
  });

  testWidgets('a token without the privilege is told apart from Cupola\'s own '
      'lock, with the command that gives it', (tester) async {
    final room = await _Room.open(
      tester,
      ServiceRoutes.proxmoxGuest(100),
      before: (network) => network.on(
        WorldIds.proxmox,
        'GET',
        '/api2/json/access/permissions',
        (_) => NetworkReply.json({
          'data': {
            '/': {'VM.Audit': 1, 'Sys.Audit': 1},
          },
        }),
      ),
    );
    await room.tap(find.text('Shut down'));
    expect(find.text('The token may not do this'), findsOneWidget);
    await room.tap(find.text('See what it may do'));
    expect(
      find.textContaining('pveum acl modify /vms/100 --tokens'),
      findsOneWidget,
    );
    expect(room.writes, isEmpty);
    await room.close();
  });

  testWidgets('a setting is reviewed before it goes, sent alone, and read '
      'back', (tester) async {
    final room = await _Room.open(tester, ServiceRoutes.proxmoxGuest(100));
    await room.tap(find.text('Options'));
    await room.tap(find.text('Edit'));
    await tester.enterText(
      find.widgetWithText(TextField, 'home-assistant'),
      'hassio',
    );
    await room.settle(3);
    await room.tap(find.widgetWithText(FilledButton, 'Review 1 change'));
    expect(room.writes, isEmpty);
    expect(find.textContaining('home-assistant'), findsWidgets);
    await room.tap(find.widgetWithText(FilledButton, 'Apply 1 change'));
    await room.settle(40);
    expect(room.writes, ['PUT /nodes/pve/qemu/100/config']);
    final sent = room.harness.network
        .requestsTo(WorldIds.proxmox)
        .where((request) => request.method == 'PUT')
        .single;
    expect(sent.body, contains('name=hassio'));
    expect(sent.body, isNot(contains('cores=')));
    expect(find.text('hassio'), findsWidgets);
    await room.close();
  });

  testWidgets('a VM is deleted only once its name is typed', (tester) async {
    final room = await _Room.open(tester, ServiceRoutes.proxmoxGuest(105));
    await room.tap(find.byUiTooltip('More for windows-11'));
    await room.tap(find.text('Delete VM'));
    expect(find.text('Delete VM?'), findsOneWidget);
    await room.tap(find.text('Go on'));
    expect(room.writes, isEmpty);
    final confirm = find.widgetWithText(FilledButton, 'Delete VM');
    await tester.tap(confirm, warnIfMissed: false);
    await room.settle(3);
    expect(room.writes, isEmpty);
    await tester.enterText(find.byType(TextField).last, 'windows-11');
    await room.settle(3);
    await room.tap(confirm);
    await room.settle(40);
    expect(room.writes, ['DELETE /nodes/pve/qemu/105']);
    await room.close();
  });

  group('a backup of a number that was used again', () {
    // Guest 102 is `docker` now; the backup was made of whatever held the
    // number before.
    Future<_Room> open(WidgetTester tester, Map<String, Object?> backup) =>
        _Room.open(
          tester,
          ServiceRoutes.proxmoxStore('nas', node: 'pve'),
          before: (network) => network
            ..on(
              WorldIds.proxmox,
              'GET',
              '/api2/json/nodes/pve/storage/nas/content',
              (request) => NetworkReply.json({
                'data': [
                  if (request.query['content'] == 'backup')
                    {
                      'volid':
                          'nas:backup/vzdump-qemu-102-2024_03_02-02_00_08.'
                          'vma.zst',
                      'content': 'backup',
                      'subtype': 'qemu',
                      'format': 'vma.zst',
                      'vmid': 102,
                      'size': 4000000000,
                      'ctime': 1709344808,
                      ...backup,
                    },
                ],
              }),
            )
            ..on(
              WorldIds.proxmox,
              'GET',
              '/api2/json/nodes/pve/storage/nas/prunebackups',
              (_) => NetworkReply.json({
                'data': [
                  {
                    'volid':
                        'nas:backup/vzdump-qemu-102-2024_03_02-02_00_08.'
                        'vma.zst',
                    'vmid': 102,
                    'type': 'qemu',
                    'ctime': 1709344808,
                    'mark': 'remove',
                  },
                ],
              }),
            ),
        );

    testWidgets('is named by its notes, and restoring it over the guest of '
        'now says they differ', (tester) async {
      final room = await open(tester, const {'notes': 'old-mail'});
      expect(find.text('docker'), findsNothing);
      await room.tap(find.text('old-mail'));
      await room.tap(find.text('Restore over docker'));
      await room.tap(find.text('Restore').last);
      expect(
        find.textContaining(
          'The notes of this backup say "old-mail", and VM 102 is docker now.',
        ),
        findsOneWidget,
      );
      expect(room.writes, isEmpty);
      await room.close();
    }, semanticsEnabled: false);

    testWidgets('and has no notes, so no name is claimed', (tester) async {
      final room = await open(tester, const {});
      expect(find.text('docker'), findsNothing);
      await room.tap(find.text('VM 102'));
      await room.tap(find.text('Restore over docker'));
      await room.tap(find.text('Restore').last);
      expect(
        find.textContaining(
          'This backup has no notes, so Cupola cannot tell whether it was '
          'made of docker.',
        ),
        findsOneWidget,
      );
      expect(room.writes, isEmpty);
      await room.close();
    }, semanticsEnabled: false);

    testWidgets('is named the same way where room is made', (tester) async {
      final room = await open(tester, const {'notes': 'old-mail'});
      await room.tap(find.text('Make room'));
      expect(find.text('old-mail'), findsOneWidget);
      expect(find.text('docker'), findsNothing);
      await room.close();
    }, semanticsEnabled: false);
  });

  testWidgets('a backup whose notes name the guest of now asks nothing more', (
    tester,
  ) async {
    final room = await _Room.open(
      tester,
      ServiceRoutes.proxmoxStore('nas', node: 'pve'),
    );
    await room.tap(find.text('docker'));
    await room.tap(find.text('Restore over docker'));
    await room.tap(find.text('Restore').last);
    expect(
      find.textContaining('and the backup takes its place. Type docker'),
      findsOneWidget,
    );
    await room.close();
  }, semanticsEnabled: false);

  group('a command inside a VM', () {
    Future<_Room> run(
      WidgetTester tester, {
      NetworkReply Function(NetworkRequest)? exec,
      NetworkReply Function(NetworkRequest)? status,
    }) async {
      final room = await _Room.open(
        tester,
        ServiceRoutes.proxmoxGuest(102),
        before: (network) {
          const agent = '/api2/json/nodes/pve/qemu/102/agent';
          if (exec != null) {
            network.on(WorldIds.proxmox, 'POST', '$agent/exec', exec);
          }
          if (status != null) {
            network.on(WorldIds.proxmox, 'GET', '$agent/exec-status', status);
          }
        },
      );
      await room.tap(find.text('Inside the VM'));
      await room.tap(find.text('Run a command'));
      await tester.enterText(find.byType(TextField).last, 'reboot');
      await room.tap(find.text('Run command'));
      // Past every time limit a request has.
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(seconds: 5));
      }
      await room.settle();
      return room;
    }

    testWidgets('that Proxmox did not answer for may have run, and is not '
        'offered again', (tester) async {
      final room = await run(tester, exec: (_) => const NetworkReply.hang());
      expect(find.textContaining('did not run'), findsNothing);
      expect(find.text('The command may have run'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
      expect(room.writes, hasLength(1));
      await room.close();
    }, semanticsEnabled: false);

    testWidgets('that the agent took too long over may have run too', (
      tester,
    ) async {
      final room = await run(
        tester,
        exec: (_) => NetworkReply.json({
          'data': null,
          'message': "VM 102 qga command 'guest-exec' failed - got timeout\n",
        }, status: 500),
      );
      expect(find.text('The command may have run'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
      await room.close();
    }, semanticsEnabled: false);

    testWidgets('that started is not said to have failed when its end is not '
        'known', (tester) async {
      final room = await run(tester, status: (_) => const NetworkReply.hang());
      expect(find.textContaining('did not run'), findsNothing);
      expect(find.text('The command started'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
      expect(room.writes, hasLength(1));
      await room.close();
    }, semanticsEnabled: false);

    testWidgets('that Proxmox refused did not run, and can be sent again', (
      tester,
    ) async {
      final room = await run(
        tester,
        exec: (_) => NetworkReply.json({
          'data': null,
          'message': 'QEMU guest agent is not running\n',
        }, status: 500),
      );
      expect(find.textContaining('The command did not run.'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      await room.close();
    }, semanticsEnabled: false);
  });

  group('a firewall rule is named by its place in the list', () {
    const rules = '/cluster/firewall/rules';

    Future<_Room> atWebRule(WidgetTester tester) async {
      final room = await _Room.open(tester, ServiceRoutes.proxmoxSystem);
      await room.tap(find.text('Firewall'));
      await room.tap(find.text('Rules'));
      await room.tap(find.textContaining('The web interface'));
      return room;
    }

    /// Another person, on Proxmox's own pages: Cupola is not told.
    Future<void> somebodyAddsOne(_Room room) => room.elsewhere(
      (client) =>
          client.post(rules, {'type': 'in', 'action': 'DROP', 'enable': 1}),
    );

    testWidgets('and is deleted while the list is the one on screen', (
      tester,
    ) async {
      final room = await atWebRule(tester);
      await room.tap(find.text('Delete rule'));
      await room.tap(find.widgetWithText(FilledButton, 'Delete rule'));
      final sent = room.sent('DELETE').single;
      expect(sent.path, endsWith('$rules/1'));
      expect(sent.query['digest'], isNotEmpty);
      expect(await room.held(rules, 'comment'), ['From inside the house only']);
      await room.close();
    });

    testWidgets('so one that has another place now is not mistaken', (
      tester,
    ) async {
      final room = await atWebRule(tester);
      await somebodyAddsOne(room);
      await room.tap(find.text('Delete rule'));
      await room.tap(find.widgetWithText(FilledButton, 'Delete rule'));
      expect(room.sent('DELETE').single.query['digest'], isNotEmpty);
      expect(find.textContaining('changed by other user'), findsOneWidget);
      expect(await room.held(rules, 'comment'), [
        null,
        'From inside the house only',
        'The web interface',
      ]);
      await room.close();
    });

    testWidgets('and is moved only in the list on screen', (tester) async {
      final room = await atWebRule(tester);
      await room.tap(find.text('Move up'));
      expect(room.sent('PUT').single.form['digest'], isNotEmpty);
      expect(await room.held(rules, 'comment'), [
        'The web interface',
        'From inside the house only',
      ]);
      await somebodyAddsOne(room);
      // The sentence about the first move goes before the next one comes.
      await room.settle(60);
      await room.tap(find.text('Move down'));
      expect(room.sent('PUT'), hasLength(2));
      expect(find.textContaining('changed by other user'), findsOneWidget);
      expect(await room.held(rules, 'comment'), [
        null,
        'The web interface',
        'From inside the house only',
      ]);
      await room.close();
    });
  });

  testWidgets('a switch Proxmox takes for on is sent when it is off', (
    tester,
  ) async {
    final room = await _Room.open(tester, ServiceRoutes.proxmoxSystem);
    await room.elsewhere(
      (client) => client.post('/cluster/ha/resources', {'sid': 'vm:100'}),
    );
    await room.tap(find.text('High availability'));
    await room.tap(find.text('HA guests'));
    await room.tap(find.textContaining('100'));
    await room.tap(find.text('Delete HA guest'));
    await room.tap(find.text('Take it out of the rules too'));
    await room.tap(find.byType(FilledButton).last);
    expect(room.sent('DELETE').single.query, {'purge': '0'});
    await room.close();
  });

  for (final (name, page) in [
    ('Overview', ServiceRoutes.proxmoxOverview),
    ('Guests', ServiceRoutes.proxmoxGuests),
    ('Storage', ServiceRoutes.proxmoxStorage),
    ('Backups', ServiceRoutes.proxmoxBackups),
    ('Tasks', ServiceRoutes.proxmoxTasks),
    ('System', ServiceRoutes.proxmoxSystem),
    ('a guest', ServiceRoutes.proxmoxGuest(100)),
    ('a node', ServiceRoutes.proxmoxNode('pve')),
  ]) {
    // Without semantics: Flutter 3.50.2 can trip over itself on one frame of a
    // nested route opening (`_updateSemanticsNodeGeometry`, a geometry it has
    // cleared and not set again), and at this size the Tasks tab hits it.
    testWidgets('$name: twice the text on a small phone breaks nothing', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final room = await _Room.open(tester, page, size: const Size(320, 640));
      await room.close();
    }, semanticsEnabled: false);

    testWidgets('$name: a server that does not answer says so', (tester) async {
      final room = await _Room.open(
        tester,
        page,
        behaviour: ConnectionBehaviour.didNotAnswer,
      );
      expect(find.textContaining('Proxmox'), findsWidgets);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await room.close();
    });
  }
}
