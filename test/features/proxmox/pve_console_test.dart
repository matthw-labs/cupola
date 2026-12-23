import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/proxmox/data/console/pve_console_session.dart';
import 'package:cupola/features/proxmox/data/pve_client.dart';
import 'package:cupola/features/proxmox/data/pve_failures.dart';
import 'package:cupola/features/proxmox/domain/pve_access.dart';

import '../../test_helpers/profiles/profiles.dart';

/// The consoles from the ticket to the last byte, over the demo world's socket:
/// the app's own client, handshake and framing.
void main() {
  final house = Profiles.p1.withConnection(WorldConnections.proxmox);

  Future<PveClient> client({
    PveControl control = PveControl.full,
    ProfileHarness? harness,
  }) async {
    harness ??= await ProfileHarness.start(house);
    final server = house.settings.instances.firstWhere(
      (instance) => instance.id == WorldIds.proxmox,
    );
    final client = PveClient(
      baseUrl: server.url,
      tokenId: server.username,
      secret: server.credential,
      control: control,
    );
    addTearDown(client.close);
    return client;
  }

  Future<void> until(bool Function() holds) async {
    for (var i = 0; i < 200 && !holds(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(holds(), isTrue);
  }

  String screenOf(PveTerminalSession session) =>
      session.terminal.text.trimRight();

  test('a container\'s shell answers what is typed', () async {
    final session = PveTerminalSession(
      client: await client(),
      path: '/nodes/pve/lxc/101',
    );
    addTearDown(session.dispose);
    await session.open();
    await until(() => screenOf(session).endsWith('root@adguard:~#'));
    session.type('whoami\r');
    await until(() => screenOf(session).contains('whoami\nroot\n'));
    expect(session.state, PveConsoleState.open);
  });

  test('a node asks who is there, and never shows the password', () async {
    final session = PveTerminalSession(
      client: await client(),
      path: '/nodes/pve',
    );
    addTearDown(session.dispose);
    await session.open();
    await until(() => screenOf(session).endsWith('pve login:'));
    session.type('root\r');
    await until(() => screenOf(session).endsWith('Password:'));
    session.type('hunter2\r');
    await until(() => screenOf(session).endsWith('root@pve:~#'));
    expect(screenOf(session), isNot(contains('hunter2')));
  });

  test('a VM\'s screen is drawn', () async {
    final session = PveScreenSession(
      client: await client(),
      path: '/nodes/pve/qemu/100',
    );
    addTearDown(session.dispose);
    await session.open();
    await until(() => session.state == PveConsoleState.open);
    expect((session.screen!.width, session.screen!.height), (720, 400));
  });

  test('nothing is asked short of full control', () async {
    final harness = await ProfileHarness.start(house);
    final session = PveTerminalSession(
      client: await client(control: PveControl.operate, harness: harness),
      path: '/nodes/pve',
    );
    addTearDown(session.dispose);
    await session.open();
    expect(session.state, PveConsoleState.closed);
    expect(session.failure, isA<PveHeldBack>());
    expect(harness.network.requestsTo(WorldIds.proxmox), isEmpty);
  });

  test('a refused upgrade says so, without the ticket', () async {
    final harness = await ProfileHarness.start(house);
    final session = PveTerminalSession(
      client: _Refusing(harness),
      path: '/nodes/pve',
    );
    addTearDown(session.dispose);
    await session.open();
    expect(session.state, PveConsoleState.closed);
    expect(session.failure, isA<PveConsoleRefused>());
    expect('${session.failure}', isNot(contains('vncticket')));
  });
}

/// A proxy in front that does not let the upgrade through. `dart:io` puts the
/// whole address in what it throws.
class _Refusing extends PveClient {
  _Refusing(ProfileHarness harness)
    : super(
        baseUrl: 'https://pve.home.arpa:8006',
        tokenId: 'cupola@pve!phone',
        secret: 'a-secret',
        control: PveControl.full,
      );

  @override
  Future<WebSocket> dial(Uri address, HttpClient client) =>
      throw WebSocketException("Connection to '$address' was not upgraded");
}
