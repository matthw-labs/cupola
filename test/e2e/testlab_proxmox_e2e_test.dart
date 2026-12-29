@Tags(['e2e'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/proxmox/data/console/pve_console_session.dart';
import 'package:cupola/features/proxmox/data/pve_client.dart';
import 'package:cupola/features/proxmox/data/pve_failures.dart';
import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/domain/pve_access.dart';
import 'package:cupola/features/proxmox/domain/pve_collection.dart';
import 'package:cupola/features/proxmox/domain/pve_form.dart';
import 'package:cupola/features/proxmox/domain/pve_version.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_administration.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_cluster_specs.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_guest_specs.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_node_specs.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_storage_specs.dart';
import 'package:cupola/features/settings/data/service_verification.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../test_helpers/testlab_host.dart';

/// Proxmox VE 9.3 for real: the `homelab` house of the testlab
/// (`test/e2e/testlab/homelab_pve.py`), which this runs in by
/// `testlab.py --house homelab e2e proxmox`.
///
/// `test/features/proxmox/pve_contract_test.dart` holds every form against the
/// description Proxmox ships of its API. This asks the server itself: every
/// page of the administration is read, every list its forms choose from, and
/// the commands a person gives from day to day are carried out and read back.
/// What a test makes it takes away.
void main() {
  final lab = _credentials();
  final url = 'https://$labHost:8006';

  PveClient open({
    PveControl control = PveControl.full,
    String account = 'PROXMOX',
  }) {
    final client = PveClient(
      baseUrl: url,
      tokenId: lab['${account}_USERNAME']!,
      secret: lab['${account}_PASSWORD']!,
      certFingerprint: lab['PROXMOX_CERT_FINGERPRINT'],
      control: control,
      followEvery: const Duration(milliseconds: 400),
    );
    addTearDown(client.close);
    return client;
  }

  const running = PveGuestRef(kind: PveGuestKind.vm, node: 'pve', vmid: 100);
  const container = PveGuestRef(
    kind: PveGuestKind.container,
    node: 'pve',
    vmid: 200,
  );
  const stopped = PveGuestRef(
    kind: PveGuestKind.container,
    node: 'pve',
    vmid: 201,
  );
  const template = PveGuestRef(kind: PveGuestKind.vm, node: 'pve', vmid: 9000);

  Future<String> stateOf(PveClient client, PveGuestRef guest) async {
    final row = await client.read('${guest.path}/status/current');
    return (row! as Map)['status'] as String;
  }

  test('passes the connection test, with its own certificate', () async {
    final diagnosis = await diagnoseCredentials(
      ServiceKey.proxmox,
      url: url,
      username: lab['PROXMOX_USERNAME']!,
      password: lab['PROXMOX_PASSWORD']!,
      certFingerprint: lab['PROXMOX_CERT_FINGERPRINT']!,
    );
    expect(
      diagnosis.isConnected,
      isTrue,
      reason: diagnosis.messageFor(ServiceKey.proxmox),
    );
    expect(await open().getVersion(), startsWith('9.3'));
  });

  test('the cluster as the rooms draw it', () async {
    final reading = await open(control: PveControl.look).getReading();
    final node = reading.nodes.single;
    expect((node.name, node.online), ('pve', true));
    expect(node.memory, greaterThan(0));
    expect(
      {for (final guest in reading.guests) guest.vmid: guest.state.isUp},
      {100: true, 101: false, 102: false, 200: true, 201: false, 9000: false},
    );
    expect(reading.guest(9000)!.isTemplate, isTrue);
    expect(reading.guest(100)!.tags, unorderedEquals(['home', 'important']));
    expect(reading.guest(200)!.pool, 'household');
    expect(reading.guest(200)!.kind, PveGuestKind.container);
    expect({
      for (final storage in reading.storages) storage.name,
    }, containsAll(['local', 'tank']));
    final failed = reading.tasks.singleWhere(
      (task) => task.failed && task.type == 'qmstart',
    );
    expect(failed.vmid, 102);
    final log = await open().getTaskLog(failed);
    expect(log.join('\n'), contains('old-nas-installer.iso'));
  });

  test('every page of the administration reads what Proxmox says', () async {
    final client = open();
    final wrong = <String>[];
    var read = 0;

    Future<Object?> ask(
      String title,
      String template,
      Map<String, String?> scope, [
      Map<String, String> query = const {},
    ]) async {
      final path = pvePath(template, scope);
      if (path == null) {
        wrong.add('$title: nothing fills $template');
        return null;
      }
      try {
        final body = await client.read(
          path,
          query: pveFilled(query, scope),
          receiveTimeout: const Duration(seconds: 60),
        );
        read++;
        return body;
      } catch (error) {
        wrong.add('$title: $path: ${_said(error)}');
        return null;
      }
    }

    Future<void> choices(
      String title,
      PveForm? form,
      Map<String, String?> scope,
    ) async {
      for (final field in form?.fields ?? const <PveField>[]) {
        if (field case PveChoice(:final source?)) {
          // The ones that wait for another field are read once it is chosen.
          if (pvePath(source.path, scope) == null) continue;
          // The field says it is for Proxmox VE 8, which had them.
          if (source.path == '/cluster/ha/groups') continue;
          final body = await ask(
            '$title, ${field.label}',
            source.path,
            scope,
            source.parameters,
          );
          if (source.volumes != null) continue;
          for (final row in pveRows(body)) {
            if (!row.containsKey(source.value)) {
              wrong.add('$title, ${field.label}: no ${source.value} in $row');
              break;
            }
          }
        }
      }
    }

    Future<void> walk(PveEntry entry, Map<String, String> scope) async {
      switch (entry) {
        case final PveCollection list:
          await choices(list.title, list.form, scope);
          final body = await ask(list.title, list.path, scope, list.query);
          for (final row in list.rowsOf(body).take(3)) {
            try {
              expect(list.name(row), isNotEmpty);
              list.detail?.call(row);
              list.tone?.call(row);
              list.stateWord?.call(row);
              list.facts?.call(row);
            } catch (error) {
              wrong.add('${list.title}: $row: $error');
            }
            final inside = list.scopeWith(scope, row);
            if (list.readsItem && (list.canEdit || list.facts != null)) {
              await ask('${list.title}, one', list.itemPath, inside);
            }
            for (final child in list.children) {
              await walk(child, inside);
            }
          }
        case final PveSettings settings:
          await choices(settings.title, settings.form, scope);
          settings.read(await ask(settings.title, settings.path, scope));
        case final PveReport report:
          final body = await ask(
            report.title,
            report.path,
            scope,
            report.isLog ? const {'start': '0', 'limit': '50'} : report.query,
          );
          if (body == null) return;
          try {
            report.facts?.call(body);
            report.lines?.call(body);
          } catch (error) {
            wrong.add('${report.title}: $error');
          }
        case final PveCommand command:
          await choices(command.label, command.form, scope);
        case PvePageEntry():
          break;
      }
    }

    Future<void> all(List<PveArea> areas, Map<String, String> scope) async {
      for (final area in areas) {
        // This machine has no cluster of disks and no shared ones.
        if (area.title == 'Ceph' || area.title == 'SAN') continue;
        for (final entry in area.entriesFor(9)) {
          // Nor the kernel ZFS lives in, which is another machine's.
          if (entry != pveZfsPools) await walk(entry, scope);
        }
      }
    }

    await all(pveDatacenter, const {});
    await all(pveNodeAreas, const {'node': 'pve'});
    for (final entry in <PveEntry>[
      pveStorages,
      pveBackupJobs,
      pveNewVm,
      pveNewContainer,
    ]) {
      await walk(entry, const {'node': 'pve'});
    }
    for (final guest in [running, container]) {
      await all(pveGuestAreas(guest.kind), {
        'node': guest.node,
        'kind': guest.kind.wire,
        'vmid': '${guest.vmid}',
      });
    }
    expect(wrong.join('\n'), isEmpty);
    expect(read, greaterThan(100));
  }, timeout: const Timeout(Duration(minutes: 4)));

  test('a token that may only look is told what it lacks', () async {
    final viewer = open(account: 'PROXMOX_VIEWER');
    expect((await viewer.getReading()).guests, hasLength(6));
    final permissions = await viewer.getPermissions();
    final all = await open().getPermissions();
    expect(permissions, isNot(all));
    await expectLater(
      viewer.post('${stopped.path}/status/start'),
      throwsA(isA<PveRefused>().having((e) => e.status, 'status', 403)),
    );
    expect(await stateOf(viewer, stopped), 'stopped');
  });

  test('a connection that may only look sends nothing else', () async {
    final careful = open(control: PveControl.look);
    await expectLater(
      careful.post('${stopped.path}/status/start'),
      throwsA(isA<PveHeldBack>()),
    );
    expect(await stateOf(careful, stopped), 'stopped');
  });

  test('starts a container, shuts it down, and says why it cannot', () async {
    final client = open(control: PveControl.operate);
    addTearDown(() async {
      if (await stateOf(client, stopped) == 'running') {
        await client.carryOut(() => client.post('${stopped.path}/status/stop'));
      }
    });
    await client.carryOut(() => client.post('${stopped.path}/status/start'));
    expect(await stateOf(client, stopped), 'running');
    await client.carryOut(() => client.post('${stopped.path}/status/shutdown'));
    expect(await stateOf(client, stopped), 'stopped');

    // Taken on with a 200, and failed on its own afterwards.
    await expectLater(
      client.carryOut(() => client.post('/nodes/pve/qemu/102/status/start')),
      throwsA(isA<PveTaskFailed>()),
    );
  });

  test('a snapshot is taken, gone back to and deleted', () async {
    final client = open();
    const name = 'cupola-e2e';
    Future<Set<String>> held() async => {
      for (final row in await client.rows('${running.path}/snapshot'))
        '${row['name']}',
    };
    addTearDown(() async {
      if ((await held()).contains(name)) {
        await client.carryOut(
          () => client.delete('${running.path}/snapshot/$name'),
        );
      }
      if (await stateOf(client, running) != 'running') {
        await client.carryOut(
          () => client.post('${running.path}/status/start'),
        );
      }
    });
    await client.carryOut(
      () => client.post('${running.path}/snapshot', {'snapname': name}),
    );
    expect(await held(), containsAll([name, 'before-upgrade']));
    await client.carryOut(
      () => client.post('${running.path}/snapshot/$name/rollback'),
    );
    await client.carryOut(
      () => client.delete('${running.path}/snapshot/$name'),
    );
    expect(await held(), isNot(contains(name)));
  });

  test('a clone is made from the template and destroyed', () async {
    final client = open();
    const copy = PveGuestRef(kind: PveGuestKind.vm, node: 'pve', vmid: 333);
    Future<bool> there() async =>
        (await client.getReading()).guest(copy.vmid) != null;
    addTearDown(() async {
      if (await there()) {
        await client.carryOut(() => client.delete(copy.path, {'purge': true}));
      }
    });
    await client.carryOut(
      () => client.post('${template.path}/clone', {
        'newid': copy.vmid,
        'name': 'cupola-e2e',
        'full': false,
      }),
    );
    expect(await there(), isTrue);
    await client.put('${copy.path}/config', {'memory': 256, 'tags': 'e2e'});
    final config = await client.read('${copy.path}/config');
    expect('${(config! as Map)['memory']}', '256');
    await client.carryOut(() => client.delete(copy.path, {'purge': true}));
  });

  test('a rule is touched only in the list it was read in', () async {
    final client = open();
    final rules = '${stopped.path}/firewall/rules';
    Future<List<String>> said() async => [
      for (final row in await client.rows(rules)) '${row['comment']}',
    ];
    Future<void> add(String comment) => client.post(rules, {
      'type': 'in',
      'action': 'ACCEPT',
      'enable': false,
      'comment': comment,
    });
    addTearDown(() async {
      for (final _ in await said()) {
        await client.delete('$rules/0');
      }
    });
    await add('cupola-1');
    await add('cupola-2');
    // A new rule goes on top.
    expect(await said(), ['cupola-2', 'cupola-1']);
    final read = await client.rows(rules);
    final digest = read.first['digest'];
    expect(digest, isA<String>());
    expect(read.last['digest'], digest);

    await add('somebody else');
    final changed = throwsA(
      isA<PveRefused>().having(
        (e) => e.failureDetail,
        'reason',
        contains('modified configuration'),
      ),
    );
    await expectLater(client.delete('$rules/0', {'digest': digest}), changed);
    await expectLater(
      client.put('$rules/1', {'moveto': 0, 'digest': digest}),
      changed,
    );
    expect(await said(), ['somebody else', 'cupola-2', 'cupola-1']);

    final now = (await client.rows(rules)).first['digest'];
    await client.put('$rules/1', {'moveto': 0, 'digest': now});
    expect(await said(), ['cupola-2', 'somebody else', 'cupola-1']);
    final moved = (await client.rows(rules)).first['digest'];
    await client.delete('$rules/1', {'digest': moved});
    expect(await said(), ['cupola-2', 'cupola-1']);
  });

  test(
    'a guest leaves high availability and stays in its rules when asked',
    () async {
      final client = open();
      const guest = 'ct:201';
      const rule = 'cupola-e2e';
      Future<Set<String>> held(String list, String key) async => {
        for (final row in await client.rows('/cluster/ha/$list')) '${row[key]}',
      };
      Future<void> leave({required bool purge}) async => client.delete(
        '/cluster/ha/resources/$guest',
        pveSwitched(pveHaResources.deleteOptions, {
          'purge': purge,
        }, PveVersion.parse(await client.getVersion())),
      );
      Future<void> join() => client.post('/cluster/ha/resources', {
        'sid': guest,
        'state': 'disabled',
      });
      addTearDown(() async {
        if ((await held('resources', 'sid')).contains(guest)) {
          await leave(purge: true);
        }
        if ((await held('rules', 'rule')).contains(rule)) {
          await client.delete('/cluster/ha/rules/$rule');
        }
      });
      await join();
      await client.post('/cluster/ha/rules', {
        'rule': rule,
        'type': 'node-affinity',
        'resources': guest,
        'nodes': 'pve',
      });
      await leave(purge: false);
      expect(await held('resources', 'sid'), isNot(contains(guest)));
      expect(await held('rules', 'rule'), contains(rule));
      await join();
      await leave(purge: true);
      expect(await held('rules', 'rule'), isNot(contains(rule)));
    },
  );

  test('a backup is made, read and deleted', () async {
    final client = open();
    Future<List<String>> kept() async => [
      for (final row in await client.rows(
        '/nodes/pve/storage/local/content',
        query: {'content': 'backup', 'vmid': stopped.vmid},
      ))
        '${row['volid']}',
    ];
    addTearDown(() async {
      for (final volume in await kept()) {
        await client.carryOut(
          () => client.delete(
            '/nodes/pve/storage/local/content/${pveSegment(volume)}',
          ),
        );
      }
    });
    final task = await client.begin(
      () => client.post('/nodes/pve/vzdump', {
        'vmid': stopped.vmid,
        'storage': 'local',
        'mode': 'stop',
        'compress': 'zstd',
      }),
    );
    expect((await client.follow(task!)).succeeded, isTrue);
    expect(await client.getTaskLog(task), isNotEmpty);
    expect(await kept(), hasLength(1));
  });

  test('a file goes from this device to a storage', () async {
    final client = open();
    final bytes = utf8.encode('a very small disk image\n' * 200);
    const volume = 'local:iso/cupola-e2e.iso';
    var sent = 0;
    final task = await client.upload(
      node: 'pve',
      storage: 'local',
      content: 'iso',
      fileName: 'cupola-e2e.iso',
      length: bytes.length,
      open: () => Stream.value(bytes),
      onProgress: (now, _) => sent = now,
    );
    if (task != null) await client.follow(task);
    expect(sent, greaterThanOrEqualTo(bytes.length));
    final held = await client.rows('/nodes/pve/storage/local/content');
    expect(held.map((row) => row['volid']), contains(volume));
    await client.carryOut(
      () => client.delete(
        '/nodes/pve/storage/local/content/${pveSegment(volume)}',
      ),
    );
  });

  test('the guest agent answers for the machine', () async {
    final client = open();
    // A machine that has just started again answers a few seconds later.
    Object? answer;
    final waited = Stopwatch()..start();
    while (answer == null) {
      try {
        answer = await client.read('${running.path}/agent/get-osinfo');
      } on PveRefused {
        if (waited.elapsed > const Duration(seconds: 25)) rethrow;
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }
    expect('$answer', contains('Homelab guest'));
    final cards = await client.read(
      '${running.path}/agent/network-get-interfaces',
    );
    expect('$cards', contains('10.88.0.'));
  });

  test('the shell of a container takes a command and answers', () async {
    final session = PveTerminalSession(client: open(), path: container.path);
    addTearDown(session.dispose);
    await session.open();
    await _until(() => session.state == PveConsoleState.open);
    session.resize(80, 24);
    await _until(() {
      session.type('\r');
      return session.terminal.text.contains('login:');
    });
    session.type('root\r');
    await _until(() => session.terminal.text.contains('Password:'));
    session.type('cupola-lab-pass\r');
    await _until(() => session.terminal.text.contains('#'));
    session.type('echo cupola-\$((40 + 2))\r');
    await _until(() => session.terminal.text.contains('cupola-42'));
    expect(session.failure, isNull);
  });

  test('the screen of a virtual machine is drawn', () async {
    final session = PveScreenSession(client: open(), path: running.path);
    addTearDown(session.dispose);
    await session.open();
    await _until(() => session.state == PveConsoleState.open);
    await _until(() => (session.screen?.width ?? 0) > 0);
    expect(session.failure, isNull);
  });
}

String _said(Object error) => switch (error) {
  PveRefused(:final status, :final failureDetail) => '$status $failureDetail',
  _ => '$error',
};

Future<void> _until(bool Function() holds) async {
  final waited = Stopwatch()..start();
  while (!holds()) {
    if (waited.elapsed > const Duration(seconds: 25)) fail('it never happened');
    await Future<void>.delayed(const Duration(milliseconds: 400));
  }
}

/// The house's secrets, by their name without the lab's prefix.
Map<String, String> _credentials() {
  final path = Platform.environment['CUPOLA_TESTLAB_CREDENTIALS_FILE'] ?? '';
  final file = File(path);
  if (path.isEmpty || !file.existsSync()) {
    fail('run it with test/e2e/testlab/testlab.py --house homelab e2e');
  }
  const prefix = 'CUPOLA_TESTLAB_';
  return {
    for (final line in file.readAsLinesSync())
      if (line.startsWith(prefix) && line.contains('='))
        line.substring(prefix.length, line.indexOf('=')): line.substring(
          line.indexOf('=') + 1,
        ),
  };
}
