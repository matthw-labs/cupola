import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/proxmox/domain/specs/pve_guest_specs.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_access_specs.dart';
import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/domain/pve_form.dart';

/// The engine behind every Proxmox form: what a save sends, and what it leaves
/// alone.
void main() {
  const card = PveForm(
    always: ['type'],
    sections: [
      PveSection('Card', [
        PveChoice(
          'net0',
          'Model',
          part: 'model',
          options: [PveOption('virtio'), PveOption('e1000')],
        ),
        PveText('net0', 'Bridge', part: 'bridge', required: true),
        PveNumber('net0', 'VLAN', part: 'tag', min: 1, max: 4094),
        PveFlag('net0', 'Firewall', part: 'firewall'),
      ]),
      PveSection('Rest', [
        PveText('name', 'Name'),
        PveFlag('onboot', 'Start with the node'),
        PveText('dns', 'DNS', list: true),
        PveChoice(
          'bios',
          'Firmware',
          fallback: 'seabios',
          options: [PveOption('seabios', 'BIOS'), PveOption('ovmf', 'UEFI')],
        ),
        PveText('secret', 'Secret', kind: PveTextKind.secret),
        PveNumber('delay', 'Delay', when: PveWhen('onboot', ['1'])),
      ]),
    ],
  );
  const row = <String, Object?>{
    'type': 'lab',
    'net0': 'virtio=BC:24:11:2E:6F:01,bridge=vmbr0,queues=4',
    'name': 'docker',
    'digest': 'abc123',
  };

  Map<String, Object?> save(PveValues changed) => pveSaveBody(
    form: card,
    row: row,
    values: {...pveHeld(card, row), ...changed},
  );

  test('nothing changed sends nothing', () {
    expect(save({}), isEmpty);
    // The default said aloud, and an empty text, are still what stands.
    expect(save({'bios': 'seabios', 'onboot': '0', 'dns': ''}), isEmpty);
  });

  test('one part of a setting goes with the rest of it as it was, the parts '
      'Cupola does not know included', () {
    expect(save({'net0.tag': '20'}), {
      'net0': 'virtio=BC:24:11:2E:6F:01,bridge=vmbr0,queues=4,tag=20',
      'type': 'lab',
      'digest': 'abc123',
    });
  });

  test('a comma typed in a part cannot add another one', () {
    expect(
      save({'net0.bridge': 'vmbr1,firewall=0'})['net0'],
      'virtio=BC:24:11:2E:6F:01,bridge=vmbr1;firewall=0,queues=4',
    );
  });

  test('a cleared setting goes back to not being set', () {
    expect(save({'name': ''}), {
      'delete': 'name',
      'type': 'lab',
      'digest': 'abc123',
    });
  });

  test('a list goes line by line', () {
    expect(save({'dns': '1.1.1.1\n\n 9.9.9.9 '})['dns'], [
      '1.1.1.1',
      '9.9.9.9',
    ]);
  });

  test('a field that is not shown is neither asked nor sent', () {
    final values = {...pveHeld(card, row), 'delay': 'soon'};
    expect(pveProblems(form: card, values: values, creating: false), isEmpty);
    expect(save({'delay': '30'}), isEmpty);
    expect(save({'onboot': '1', 'delay': '30'}), {
      'onboot': '1',
      'delay': '30',
      'type': 'lab',
      'digest': 'abc123',
    });
  });

  test('a problem is said under its own field', () {
    expect(
      pveProblems(
        form: card,
        values: {'net0.bridge': '', 'net0.tag': '5000'},
        creating: true,
      ),
      {
        'net0.bridge': 'Required',
        'net0.tag': 'Enter a whole number from 1 to 4094',
      },
    );
  });

  test('a new one sends what was given a value', () {
    expect(
      pveCreateBody(
        form: card,
        values: {'net0.model': 'e1000', 'net0.bridge': 'vmbr0', 'name': null},
      ),
      {'net0': 'e1000,bridge=vmbr0'},
    );
  });

  test('a secret is never shown, and its silence is not a change that was '
      'lost', () {
    final values = {...pveHeld(card, row), 'secret': 'hunter2', 'name': 'web'};
    final sent = pveChanges(
      form: card,
      held: pveHeld(card, row),
      values: values,
    );
    final secret = sent.firstWhere((change) => change.field.key == 'secret');
    expect(secret.field.shown(secret.after), 'A new value');
    // Read back: the server kept the old name, and never says the secret.
    expect(pveKept(sent: sent, readBack: pveHeld(card, row)), {
      'name': 'docker',
    });
  });

  test('a path waits for every name in it, and a value cannot leave it', () {
    expect(pvePath('/nodes/{node}/storage', {'node': null}), isNull);
    expect(
      pvePath('/access/users/{userid}', {'userid': 'a/../b@pve'}),
      '/access/users/a%2F..%2Fb%40pve',
    );
    expect(
      pveBodyFor('/access/users/{userid}', {'userid': 'a', 'comment': 'x'}),
      {'comment': 'x'},
    );
  });

  test('a switch that says the opposite of its parameter', () {
    const enabled = PveFlag('disable', 'Enabled', inverted: true);
    expect(enabled.isOn(null), isTrue);
    expect(enabled.isOn('1'), isFalse);
    expect(enabled.textFor(on: false), '1');
  });

  test('a day that ends is whole, and 0 is never', () {
    const expires = PveDay('expire', 'Ends');
    expect(expires.shown('0'), 'Never');
    expect(
      expires.day(expires.textFor(DateTime(2027, 3, 1))),
      DateTime(2027, 3, 1, 23, 59, 59),
    );
  });

  group('a disk that is not there yet', () {
    test('a mount point keeps where it goes', () {
      expect(
        pveCreateBody(
          form: pveAddMountForm('mp0'),
          values: {
            ':mp0.storage': 'local-lvm',
            ':mp0.size': '8',
            'mp0.mp': '/d',
          },
        ),
        {'mp0': 'local-lvm:8,mp=/d'},
      );
    });

    test('one attached again keeps it too', () {
      expect(
        pveCreateBody(
          form: pveAttachForm(PveGuestKind.container, 'local-lvm:vm-1-disk-1', [
            'unused0',
          ]),
          values: {'mp0.mp': '/d'},
        ),
        {'mp0': 'local-lvm:vm-1-disk-1,mp=/d'},
      );
    });

    test('a TPM says its version', () {
      final tpm = pveVmDevices.firstWhere((d) => d.family == 'tpmstate');
      expect(
        pveCreateBody(
          form: pveAddDeviceForm(tpm, 'tpmstate0'),
          values: {
            ':tpmstate0.storage': 'local-lvm',
            'tpmstate0.version': 'v2.0',
          },
        ),
        {'tpmstate0': 'local-lvm:1,version=v2.0'},
      );
    });
  });

  test('restoring over a guest says which', () {
    for (final kind in PveGuestKind.values) {
      final body = pveFilled(pveRestoreCommand(kind, over: true).body, {
        'volid': 'nas:backup/x',
        'vmid': '100',
      });
      expect(body['vmid'], '100');
      expect(body['force'], true);
    }
    expect(
      pveRestoreCommand(PveGuestKind.vm, over: false).body.keys,
      isNot(contains('vmid')),
    );
  });

  test('a name nobody gave leaves its parameter out', () {
    expect(
      pveFilled({'cidr': '{cidr}', 'comment': '{comment}'}, {'cidr': '::1'}),
      {'cidr': '::1'},
    );
  });

  test('a source fills what it asks and what it keeps, and waits for it', () {
    const source = PveSource(
      '/nodes/{node}/scan/nfs',
      value: 'path',
      where: {
        'node': ['{node}'],
      },
      parameters: {'server': '{server}'},
    );
    expect(source.waitsFor, ['node', 'server']);
    final filled = source.filledFrom({'node': 'pve', 'server': '10.0.0.2'});
    expect(filled.parameters, {'server': '10.0.0.2'});
    expect(filled.where, {
      'node': ['pve'],
    });
  });

  test('a text that was tidied on its way is not one that was refused', () {
    const comment = PveText('comment', 'Comment');
    const hosts = PveText('hosts', 'Hosts', list: true);
    const secrets = PveText('secret', 'S', list: true, readsBack: false);
    expect(
      pveKept(
        sent: const [
          PveChange(comment, before: null, after: 'mine '),
          PveChange(hosts, before: null, after: 'a\nb\n'),
          PveChange(secrets, before: null, after: 'token=abc'),
        ],
        readBack: {'comment': 'mine', 'hosts': 'a\nb', 'secret': 'token'},
      ),
      isEmpty,
    );
  });

  test('two permissions on one path are two rows', () {
    const a = {'path': '/', 'type': 'user', 'ugid': 'a@pve', 'roleid': 'Admin'};
    const b = {'path': '/', 'type': 'user', 'ugid': 'b@pve', 'roleid': 'Admin'};
    expect(pvePermissionRows.isSame(a, {...a, 'propagate': 1}), isTrue);
    expect(pvePermissionRows.isSame(a, b), isFalse);
  });
}
