/// One node: its settings, network, disks, services, certificates and power.
library;

import 'package:cupola/core/status/media_status.dart' show StatusTone;
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/utils/byte_format.dart';
import 'package:cupola/core/utils/percent_format.dart';
import 'package:cupola/features/proxmox/domain/pve_access.dart';
import 'package:cupola/features/proxmox/domain/pve_collection.dart';
import 'package:cupola/features/proxmox/domain/pve_form.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_sources.dart';

const _modify = PveNeed(['/nodes/{node}'], ['Sys.Modify']);
const _power = PveNeed(['/nodes/{node}'], ['Sys.PowerMgmt']);
const _root = PveNeed(['/'], ['Sys.Modify']);

// ─── Settings ───────────────────────────────────────────────────────────────

final pveNodeOptions = PveSettings(
  title: 'Node options',
  path: '/nodes/{node}/config',
  need: _root,
  form: PveForm(
    sections: [
      PveSection('Node', [
        const PveText('description', 'Notes', kind: PveTextKind.notes),
        const PveNumber(
          'startall-onboot-delay',
          'Wait before starting the guests',
          min: 0,
          max: 300,
          unit: 'seconds',
          hint: 'No wait',
        ),
        PveNumber(
          'ballooning-target',
          'Take memory back from',
          min: 0,
          max: 100,
          unit: '%',
          hint: formatPercent(80),
          help: 'How full the memory gets before the guests give some back.',
        ),
      ]),
      const PveSection('Wake-on-LAN', [
        PveText('wakeonlan', 'MAC address', part: 'mac'),
        PveText('wakeonlan', 'From interface', part: 'bind-interface'),
        PveText('wakeonlan', 'Broadcast address', part: 'broadcast-address'),
      ], note: 'So that another node can wake this one.'),
      const PveSection('Location', [
        PveNumber(
          'location',
          'Latitude',
          part: 'latitude',
          decimal: true,
          min: -90,
          max: 90,
        ),
        PveNumber(
          'location',
          'Longitude',
          part: 'longitude',
          decimal: true,
          min: -180,
          max: 180,
        ),
        PveText('location', 'Place', part: 'name'),
      ]),
      PveSection('ACME certificate', [
        const PveChoice(
          'acme',
          'Account',
          part: 'account',
          source: PveSource('/cluster/acme/account', value: 'name'),
          fallback: 'default',
        ),
        const PveText(
          'acme',
          'Names over port 80',
          part: 'domains',
          hint: 'pve.example.com;pve2.example.com',
        ),
        for (var index = 0; index < 6; index++) ...[
          PveText(
            'acmedomain$index',
            index == 0 ? 'Name' : 'Name ${index + 1}',
            part: 'domain',
            hint: 'pve.example.com',
            advanced: index > 0,
          ),
          PveChoice(
            'acmedomain$index',
            'Challenge',
            part: 'plugin',
            fallback: 'standalone',
            source: const PveSource(
              '/cluster/acme/plugins',
              value: 'plugin',
              detail: 'api',
            ),
            advanced: index > 0,
          ),
          PveText(
            'acmedomain$index',
            'Checked under',
            part: 'alias',
            advanced: true,
          ),
        ],
      ]),
    ],
  ),
);

const pveNodeDns = PveSettings(
  title: 'DNS',
  path: '/nodes/{node}/dns',
  need: _modify,
  form: PveForm(
    always: ['search', 'dns1', 'dns2', 'dns3'],
    clear: PveClear.empty,
    sections: [
      PveSection('DNS', [
        PveText('search', 'Search domain', required: true, hint: 'home.arpa'),
        PveText('dns1', 'First server', kind: PveTextKind.address),
        PveText('dns2', 'Second server', kind: PveTextKind.address),
        PveText('dns3', 'Third server', kind: PveTextKind.address),
      ]),
    ],
  ),
);

const pveNodeTime = PveSettings(
  title: 'Time zone',
  path: '/nodes/{node}/time',
  need: _modify,
  form: PveForm(
    sections: [
      PveSection('Time', [
        PveText('timezone', 'Time zone', required: true, hint: 'Europe/Rome'),
      ]),
    ],
  ),
);

const pveNodeHosts = PveSettings(
  title: 'Hosts',
  path: '/nodes/{node}/hosts',
  verb: 'POST',
  need: _modify,
  about: 'The file /etc/hosts of the node.',
  form: PveForm(
    warning:
        'The node has to find its own name here. Without that line its '
        'services do not start.',
    sections: [
      PveSection('/etc/hosts', [
        PveText('data', 'Names', required: true, kind: PveTextKind.block),
      ]),
    ],
  ),
);

const pveSubscriptionCommands = [
  PveCommand(
    label: 'Enter a subscription key',
    verb: 'PUT',
    path: '/nodes/{node}/subscription',
    need: _modify,
    submit: 'Save key',
    done: 'Key saved',
    form: PveForm(
      sections: [
        PveSection('Subscription', [
          PveText('key', 'Key', required: true, hint: 'pve1c-…'),
        ]),
      ],
    ),
  ),
  PveCommand(
    label: 'Check subscription',
    path: '/nodes/{node}/subscription',
    body: {'force': true},
    need: _modify,
    done: 'Subscription checked',
  ),
  PveCommand(
    label: 'Remove key',
    verb: 'DELETE',
    path: '/nodes/{node}/subscription',
    need: _modify,
    care: PveCare.ask,
    warning: 'The node goes back to having no subscription.',
    done: 'Key removed',
  ),
];

// ─── Power and bulk commands ────────────────────────────────────────────────

const _bulk = PveChoice(
  'vms',
  'Only these guests',
  source: PveSource(
    '/cluster/resources',
    value: 'vmid',
    label: 'name',
    parameters: {'type': 'vm'},
    where: {
      'node': ['{node}'],
    },
  ),
  multiple: true,
  unset: 'All of them',
);
const _workers = PveNumber(
  'max-workers',
  'How many at once',
  min: 1,
  max: 64,
  hint: 'The datacenter\'s',
  advanced: true,
);
const _guests = PveNeed(['/vms'], ['VM.PowerMgmt']);

const pveNodeBulk = [
  PveCommand(
    label: 'Start guests',
    path: '/nodes/{node}/startall',
    need: _guests,
    follow: PveFollow.page,
    form: PveForm(
      sections: [
        PveSection('Start', [
          _bulk,
          PveFlag(
            'force',
            'Also the ones that do not start with the node',
            initial: '1',
          ),
          _workers,
        ]),
      ],
    ),
  ),
  PveCommand(
    label: 'Shut down guests',
    path: '/nodes/{node}/stopall',
    need: _guests,
    care: PveCare.ask,
    warning: 'Every guest picked shuts down.',
    follow: PveFollow.page,
    form: PveForm(
      sections: [
        PveSection('Shut down', [
          _bulk,
          PveNumber(
            'timeout',
            'Wait for each one',
            min: 0,
            max: 7200,
            unit: 'seconds',
            hint: '180',
          ),
          PveFlag(
            'force-stop',
            'Then cut the power',
            fallback: true,
            initial: '1',
            help: 'For the ones that did not shut down in time.',
          ),
          _workers,
        ]),
      ],
    ),
  ),
  PveCommand(
    label: 'Suspend VMs',
    path: '/nodes/{node}/suspendall',
    need: _guests,
    care: PveCare.ask,
    warning: 'The VMs picked stop where they are until they are resumed.',
    follow: PveFollow.page,
    form: PveForm(
      sections: [
        PveSection('Suspend', [_bulk, _workers]),
      ],
    ),
  ),
  PveCommand(
    label: 'Migrate guests',
    path: '/nodes/{node}/migrateall',
    need: PveNeed(['/vms'], ['VM.Migrate']),
    care: PveCare.ask,
    warning:
        'Running VMs move while they run. Containers stop and start again.',
    follow: PveFollow.page,
    form: PveForm(
      sections: [
        PveSection('Migrate', [
          PveChoice('target', 'To node', required: true, source: pveNodes),
          _bulk,
          PveFlag('with-local-disks', 'With their local disks'),
          _workers,
        ]),
      ],
    ),
  ),
];

const pveNodePower = [
  PveCommand(
    label: 'Reboot node',
    path: '/nodes/{node}/status',
    body: {'command': 'reboot'},
    need: _power,
    care: PveCare.typed,
    warning:
        'Its guests shut down first. Those set to start with the node come '
        'back with it.',
    done: 'The node is rebooting',
  ),
  PveCommand(
    label: 'Shut down node',
    path: '/nodes/{node}/status',
    body: {'command': 'shutdown'},
    need: _power,
    care: PveCare.typed,
    warning:
        'Its guests shut down and the machine turns off. Turning it on again '
        'takes its power button, or Wake-on-LAN from another node.',
    done: 'The node is shutting down',
  ),
];

const pveNodeWake = PveCommand(
  label: 'Wake node',
  path: '/nodes/{node}/wakeonlan',
  need: _power,
  done: 'Wake-on-LAN sent',
);

const pveNodeMaintenance = [
  PveCommand(
    label: 'Start maintenance',
    verb: 'PUT',
    path: '/nodes/{node}/maintenance',
    body: {'maintenance-mode': 'enable'},
    need: _root,
    care: PveCare.ask,
    warning: 'High availability moves its guests to the other nodes.',
    done: 'Maintenance started',
  ),
  PveCommand(
    label: 'End maintenance',
    verb: 'PUT',
    path: '/nodes/{node}/maintenance',
    body: {'maintenance-mode': 'disable'},
    need: _root,
    done: 'Maintenance ended',
  ),
];

// ─── Services ───────────────────────────────────────────────────────────────

/// The services that carry Cupola's own connection.
const _carriers = {'pveproxy', 'pvedaemon'};

final pveServices = PveCollection(
  title: 'Services',
  noun: 'service',
  path: '/nodes/{node}/services',
  idKey: 'service',
  name: (row) => '${row['service']}',
  detail: (row) => [stringOrNull(row['desc'])],
  tone: (row) => switch (_serviceState(row)) {
    'running' => StatusTone.success,
    'failed' => StatusTone.warning,
    _ => StatusTone.neutral,
  },
  stateWord: (row) => switch (_serviceState(row)) {
    'running' => 'Running',
    'failed' => 'Failed',
    'absent' => 'Not installed',
    'masked' => 'Not used',
    _ => 'Stopped',
  },
  need: _modify,
  canCreate: false,
  canEdit: false,
  canDelete: false,
  commands: [
    PveCommand(
      label: 'Start service',
      path: '/nodes/{node}/services/{service}/start',
      need: _modify,
      follow: PveFollow.wait,
      doing: 'Starting',
      done: 'Service started',
      when: (row) => _serviceState(row) != 'running' && _installed(row),
    ),
    PveCommand(
      label: 'Restart service',
      path: '/nodes/{node}/services/{service}/restart',
      need: _modify,
      care: PveCare.ask,
      warning:
          'What it does stops for a moment. Restarting pveproxy or pvedaemon '
          'also cuts Cupola off for that moment.',
      follow: PveFollow.wait,
      doing: 'Restarting',
      done: 'Service restarted',
      when: _installed,
    ),
    PveCommand(
      label: 'Reload service',
      path: '/nodes/{node}/services/{service}/reload',
      need: _modify,
      follow: PveFollow.wait,
      doing: 'Reloading',
      done: 'Service reloaded',
      when: (row) => _serviceState(row) == 'running',
    ),
    PveCommand(
      label: 'Stop service',
      path: '/nodes/{node}/services/{service}/stop',
      need: _modify,
      care: PveCare.typed,
      warning: 'What it does stops until somebody starts it again.',
      follow: PveFollow.wait,
      doing: 'Stopping',
      done: 'Service stopped',
      // Stopping these leaves nothing to start them again with.
      when: (row) =>
          _serviceState(row) == 'running' &&
          !_carriers.contains(row['service']),
    ),
  ],
);

bool _installed(PveRow row) =>
    row['unit-state'] != 'not-found' && row['unit-state'] != 'masked';

String _serviceState(PveRow row) => switch (row) {
  {'unit-state': 'not-found'} => 'absent',
  {'unit-state': 'masked'} => 'masked',
  {'active-state': 'active'} || {'state': 'running'} => 'running',
  {'active-state': 'failed'} => 'failed',
  _ => 'stopped',
};

// ─── Network ────────────────────────────────────────────────────────────────

const _ipTypes = [
  'bridge',
  'bond',
  'eth',
  'alias',
  'vlan',
  'OVSBridge',
  'OVSIntPort',
];

const pveInterfaceTypes = [
  PveType('bridge', 'Bridge', 'What the guests attach to'),
  PveType('bond', 'Bond', 'Several ports used as one'),
  PveType('vlan', 'VLAN', 'One VLAN of another interface'),
  PveType('OVSBridge', 'OVS bridge', 'A bridge of Open vSwitch'),
  PveType('OVSBond', 'OVS bond', 'Several ports of an OVS bridge'),
  PveType('OVSIntPort', 'OVS internal port', 'An address on an OVS bridge'),
];

const _bondModes = [
  PveOption('balance-rr', 'Round robin'),
  PveOption('active-backup', 'One works, the others wait'),
  PveOption('balance-xor', 'Balanced by address'),
  PveOption('broadcast', 'On all of them'),
  PveOption('802.3ad', 'LACP (802.3ad)'),
  PveOption('balance-tlb', 'Balanced, sending'),
  PveOption('balance-alb', 'Balanced, both ways'),
];

final pveInterfaces = PveCollection(
  title: 'Network',
  noun: 'interface',
  about: 'A change here waits until you apply it.',
  path: '/nodes/{node}/network',
  idKey: 'iface',
  name: (row) => '${row['iface']}',
  detail: (row) => [
    pveInterfaceTypes
            .where((type) => type.value == row['type'])
            .firstOrNull
            ?.label ??
        (row['type'] == 'eth' ? 'Port' : stringOrNull(row['type'])),
    stringOrNull(row['cidr']),
    stringOrNull(row['cidr6']),
    if (stringOrNull(row['bridge_ports']) case final ports?
        when ports.isNotEmpty)
      'Over $ports',
    if (stringOrNull(row['slaves']) case final ports? when ports.isNotEmpty)
      'Over $ports',
    stringOrNull(row['comments'])?.trim(),
  ],
  tone: (row) => pveOn(row['active']) ? StatusTone.success : StatusTone.neutral,
  stateWord: (row) => pveOn(row['active']) ? 'Active' : 'Not active',
  need: _modify,
  adapt: (row) => {
    ...row,
    for (final key in const ['comments', 'comments6'])
      if (row[key] case final String text) key: text.trimRight(),
  },
  after: 'Saved. Apply the network changes to use it.',
  deleteWarning: 'It goes when the changes are applied.',
  commands: const [],
  form: const PveForm(
    always: ['type'],
    types: pveInterfaceTypes,
    sections: [
      PveSection('Interface', [
        PveText(
          'iface',
          'Name',
          required: true,
          on: PveOn.create,
          hint: 'vmbr1',
          help: 'vmbr and a number for a bridge, bond0, eno1.40 for a VLAN.',
        ),
        PveFlag('autostart', 'Bring it up with the node', initial: '1'),
        PveText('comments', 'Comment'),
      ]),
      PveSection('Address', [
        PveText(
          'cidr',
          'IPv4 address',
          types: _ipTypes,
          hint: '192.168.1.10/24',
          kind: PveTextKind.address,
          consequence: _address,
        ),
        PveText(
          'gateway',
          'IPv4 gateway',
          types: _ipTypes,
          kind: PveTextKind.address,
          consequence: _address,
        ),
        PveText(
          'cidr6',
          'IPv6 address',
          types: _ipTypes,
          kind: PveTextKind.address,
          consequence: _address,
        ),
        PveText(
          'gateway6',
          'IPv6 gateway',
          types: _ipTypes,
          kind: PveTextKind.address,
          consequence: _address,
        ),
        PveNumber('mtu', 'MTU', min: 1280, max: 65520, hint: '1500'),
        PveFlag('ip-forward', 'Forward packets', advanced: true),
        PveText('vrf', 'VRF', advanced: true),
        PveText('comments6', 'IPv6 comment', advanced: true),
      ]),
      PveSection('Bridge', [
        PveText(
          'bridge_ports',
          'Ports',
          types: ['bridge'],
          hint: 'eno1',
          consequence: _address,
        ),
        PveFlag('bridge_vlan_aware', 'Let guests use VLANs', types: ['bridge']),
        PveText(
          'bridge_vids',
          'VLANs it lets through',
          types: ['bridge'],
          hint: '2-4094',
          when: PveWhen('bridge_vlan_aware', ['1']),
        ),
        PveText('ovs_ports', 'Ports', types: ['OVSBridge']),
      ]),
      PveSection('Bond', [
        PveText(
          'slaves',
          'Ports',
          types: ['bond'],
          required: true,
          hint: 'eno1 eno2',
        ),
        PveText(
          'ovs_bonds',
          'Ports',
          types: ['OVSBond'],
          required: true,
          hint: 'eno1 eno2',
        ),
        PveChoice(
          'bond_mode',
          'Mode',
          types: ['bond'],
          fallback: 'balance-rr',
          initial: 'active-backup',
          options: _bondModes,
        ),
        PveChoice(
          'bond_mode',
          'Mode',
          types: ['OVSBond'],
          initial: 'active-backup',
          options: [
            PveOption('active-backup', 'One works, the others wait'),
            PveOption('balance-slb', 'Balanced by address'),
            PveOption('lacp-balance-slb', 'LACP, balanced by address'),
            PveOption('lacp-balance-tcp', 'LACP, balanced by connection'),
          ],
        ),
        PveText(
          'bond-primary',
          'The one that works',
          types: ['bond'],
          when: PveWhen('bond_mode', ['active-backup']),
        ),
        PveChoice(
          'bond_xmit_hash_policy',
          'Balanced by',
          types: ['bond'],
          when: PveWhen('bond_mode', ['802.3ad', 'balance-xor']),
          options: [
            PveOption('layer2', 'Layer 2'),
            PveOption('layer2+3', 'Layers 2 and 3'),
            PveOption('layer3+4', 'Layers 3 and 4'),
          ],
        ),
      ]),
      PveSection('VLAN', [
        PveText(
          'vlan-raw-device',
          'Of interface',
          types: ['vlan'],
          hint: 'eno1',
          help: 'Not needed when the name says it, as in eno1.40.',
        ),
        PveNumber('vlan-id', 'VLAN', types: ['vlan'], min: 1, max: 4094),
      ]),
      PveSection('Open vSwitch', [
        PveText(
          'ovs_bridge',
          'Bridge',
          types: ['OVSBond', 'OVSIntPort', 'OVSPort'],
          required: true,
        ),
        PveNumber(
          'ovs_tag',
          'VLAN',
          types: ['OVSBond', 'OVSIntPort', 'OVSPort'],
          min: 1,
          max: 4094,
        ),
        PveText(
          'ovs_options',
          'Options',
          types: ['OVSBridge', 'OVSBond', 'OVSIntPort', 'OVSPort'],
        ),
      ]),
    ],
  ),
);

const _address =
    'If this is the interface Cupola reaches the node through, applying a '
    'wrong address cuts you off until somebody stands at the machine.';

const pveApplyNetwork = PveCommand(
  label: 'Apply network changes',
  verb: 'PUT',
  path: '/nodes/{node}/network',
  need: _modify,
  care: PveCare.typed,
  warning:
      'The new settings start at once. A mistake in the address or the bridge '
      'of the node cuts it off, and only somebody at the machine can put it '
      'right.',
  follow: PveFollow.page,
);

const pveRevertNetwork = PveCommand(
  label: 'Discard network changes',
  verb: 'DELETE',
  path: '/nodes/{node}/network',
  need: _modify,
  care: PveCare.ask,
  warning: 'The changes that were not applied are lost.',
  done: 'Network changes discarded',
);

// ─── Disks ──────────────────────────────────────────────────────────────────

const _freeDisks = PveSource(
  '/nodes/{node}/disks/list',
  value: 'devpath',
  label: 'devpath',
  detail: 'model',
  parameters: {'type': 'unused'},
);
const _addStorage = PveFlag(
  'add_storage',
  'Add it as a storage too',
  initial: '1',
);
const _erases = 'Everything on the disks you picked is lost.';

const pveInitDisk = PveCommand(
  label: 'Initialize disk',
  path: '/nodes/{node}/disks/initgpt',
  body: {'disk': '{devpath}'},
  need: _root,
  care: PveCare.typed,
  warning: 'It gets a new, empty partition table.',
  follow: PveFollow.wait,
  done: 'Disk initialized',
);

const _cleanup = [
  PveConfirmSwitch(
    'cleanup-config',
    'Remove the storage that uses it',
    detail: 'Otherwise it stays, and answers with an error.',
    on: true,
  ),
  PveConfirmSwitch(
    'cleanup-disks',
    'Wipe the disks too',
    detail: 'So that they can be used again.',
  ),
];

final pveLvmGroups = PveCollection(
  title: 'LVM',
  noun: 'volume group',
  path: '/nodes/{node}/disks/lvm',
  idKey: 'name',
  // A tree: the groups, each with its disks under it.
  parse: (body) => mapRows(mapOrNull(body)?['children']),
  item: '/nodes/{node}/disks/lvm/{name}',
  name: (row) => '${row['name']}',
  detail: (row) => [
    '${formatBytes(_left(row['free']))} free of '
        '${formatBytes(_left(row['size']))}',
  ],
  need: _root,
  canEdit: false,
  follow: PveFollow.page,
  deleteFollow: PveFollow.page,
  deleteCare: PveCare.typed,
  deleteWarning: 'Every disk of a guest that is on it is lost.',
  deleteOptions: _cleanup,
  empty: 'No volume groups.',
  form: const PveForm(
    warning: _erases,
    sections: [
      PveSection('Volume group', [
        PveText('name', 'Name', required: true),
        PveChoice('device', 'Disk', required: true, source: _freeDisks),
        _addStorage,
      ]),
    ],
  ),
);

int _left(Object? value) => intOrNull(value) ?? 0;

final pveThinPools = PveCollection(
  title: 'LVM-thin',
  noun: 'thin pool',
  path: '/nodes/{node}/disks/lvmthin',
  idKey: 'lv',
  alsoBy: const ['vg'],
  item: '/nodes/{node}/disks/lvmthin/{lv}',
  deleteBody: const {'volume-group': '{vg}'},
  name: (row) => '${row['lv']}',
  detail: (row) => [
    'In ${row['vg']}',
    '${formatBytes(_left(row['used']))} of '
        '${formatBytes(_left(row['lv_size']))}',
  ],
  need: _root,
  canEdit: false,
  follow: PveFollow.page,
  deleteFollow: PveFollow.page,
  deleteCare: PveCare.typed,
  deleteWarning: 'Every disk of a guest that is on it is lost.',
  deleteOptions: _cleanup,
  empty: 'No thin pools.',
  form: const PveForm(
    warning: _erases,
    sections: [
      PveSection('Thin pool', [
        PveText('name', 'Name', required: true),
        PveChoice('device', 'Disk', required: true, source: _freeDisks),
        _addStorage,
      ]),
    ],
  ),
);

final pveDirectories = PveCollection(
  title: 'Directories',
  noun: 'directory',
  plural: 'directories',
  path: '/nodes/{node}/disks/directory',
  idKey: 'path',
  item: '/nodes/{node}/disks/directory/{name}',
  name: (row) => '${row['path']}',
  detail: (row) => [stringOrNull(row['type']), stringOrNull(row['device'])],
  scopeOf: (row) => {'name': '${row['path']}'.split('/').last},
  need: _root,
  canEdit: false,
  follow: PveFollow.page,
  deleteFollow: PveFollow.page,
  deleteCare: PveCare.typed,
  deleteWarning: 'The node stops mounting it.',
  deleteOptions: _cleanup,
  empty: 'No directories made by Proxmox.',
  form: const PveForm(
    warning: _erases,
    sections: [
      PveSection('Directory', [
        PveText('name', 'Name', required: true),
        PveChoice('device', 'Disk', required: true, source: _freeDisks),
        PveChoice(
          'filesystem',
          'File system',
          initial: 'ext4',
          options: [PveOption('ext4'), PveOption('xfs', 'XFS')],
        ),
        _addStorage,
      ]),
    ],
  ),
);

final pveZfsPools = PveCollection(
  title: 'ZFS',
  noun: 'ZFS pool',
  path: '/nodes/{node}/disks/zfs',
  idKey: 'name',
  name: (row) => '${row['name']}',
  detail: (row) => [
    '${formatBytes(_left(row['free']))} free of '
        '${formatBytes(_left(row['size']))}',
    if (_left(row['frag']) > 0)
      '${formatPercent(_left(row['frag']))} fragmented',
  ],
  tone: (row) => switch ('${row['health']}') {
    'ONLINE' => StatusTone.success,
    '' || 'null' => StatusTone.neutral,
    _ => StatusTone.warning,
  },
  stateWord: (row) => switch ('${row['health']}') {
    'ONLINE' => 'Healthy',
    'DEGRADED' => 'Degraded',
    'FAULTED' => 'Faulted',
    'OFFLINE' => 'Switched off',
    'UNAVAIL' => 'Unavailable',
    'null' || '' => null,
    final other => other,
  },
  need: _root,
  canEdit: false,
  follow: PveFollow.page,
  deleteFollow: PveFollow.page,
  deleteCare: PveCare.typed,
  deleteWarning: 'Every disk of a guest that is on it is lost.',
  deleteOptions: _cleanup,
  empty: 'No ZFS pools.',
  form: const PveForm(
    warning: _erases,
    sections: [
      PveSection('ZFS pool', [
        PveText('name', 'Name', required: true),
        PveChoice(
          'devices',
          'Disks',
          required: true,
          source: _freeDisks,
          multiple: true,
        ),
        PveChoice(
          'raidlevel',
          'Layout',
          required: true,
          initial: 'mirror',
          options: [
            PveOption('single', 'One disk'),
            PveOption('mirror', 'Mirror'),
            PveOption('raid10', 'RAID10', 'Mirrors, striped'),
            PveOption('raidz', 'RAIDZ', 'One disk can fail'),
            PveOption('raidz2', 'RAIDZ2', 'Two disks can fail'),
            PveOption('raidz3', 'RAIDZ3', 'Three disks can fail'),
            PveOption('draid', 'dRAID', 'One disk can fail'),
            PveOption('draid2', 'dRAID2', 'Two disks can fail'),
            PveOption('draid3', 'dRAID3', 'Three disks can fail'),
          ],
        ),
        PveNumber(
          'draid-config',
          'Data disks for each group',
          part: 'data',
          min: 1,
          when: PveWhen('raidlevel', ['draid', 'draid2', 'draid3']),
        ),
        PveNumber(
          'draid-config',
          'Spares',
          part: 'spares',
          min: 0,
          when: PveWhen('raidlevel', ['draid', 'draid2', 'draid3']),
        ),
        PveChoice(
          'compression',
          'Compression',
          initial: 'on',
          options: [
            PveOption('on', 'On'),
            PveOption('off', 'Off'),
            PveOption('lz4', 'LZ4'),
            PveOption('zstd', 'Zstandard'),
            PveOption('gzip', 'gzip'),
            PveOption('lzjb', 'LZJB'),
            PveOption('zle', 'ZLE'),
          ],
        ),
        PveNumber(
          'ashift',
          'Sector size',
          min: 9,
          max: 16,
          hint: '12',
          help: '12 is 4\u00A0KiB, right for nearly every disk.',
        ),
        _addStorage,
      ]),
    ],
  ),
);

// ─── Certificates ───────────────────────────────────────────────────────────

const _certificates = PveNeed(
  ['/nodes/{node}/certificates', '/nodes/{node}'],
  ['Sys.Modify'],
);

const pveCertificateCommands = [
  PveCommand(
    label: 'Upload certificate',
    path: '/nodes/{node}/certificates/custom',
    need: _certificates,
    care: PveCare.ask,
    warning:
        'The web page and the API restart with the new certificate. Cupola '
        'asks you to trust it if nobody known signed it.',
    submit: 'Upload certificate',
    done: 'Certificate uploaded',
    form: PveForm(
      sections: [
        PveSection('Certificate', [
          PveText(
            'certificates',
            'Certificate chain',
            required: true,
            kind: PveTextKind.block,
            hint: '-----BEGIN CERTIFICATE-----',
          ),
          PveText(
            'key',
            'Private key',
            kind: PveTextKind.block,
            hint: '-----BEGIN PRIVATE KEY-----',
          ),
          PveFlag('force', 'Replace the one there is', initial: '1'),
          PveFlag('restart', 'Use it at once', initial: '1'),
        ]),
      ],
    ),
  ),
  PveCommand(
    label: 'Delete uploaded certificate',
    verb: 'DELETE',
    path: '/nodes/{node}/certificates/custom',
    body: {'restart': true},
    need: _certificates,
    care: PveCare.ask,
    warning: 'The node goes back to the certificate it made for itself.',
    done: 'Certificate deleted',
  ),
  PveCommand(
    label: 'Order ACME certificate',
    path: '/nodes/{node}/certificates/acme/certificate',
    need: _certificates,
    follow: PveFollow.page,
    form: PveForm(
      sections: [
        PveSection('Order', [
          PveFlag('force', 'Replace the one there is', initial: '1'),
        ], note: 'For the names in Node options, with the account there.'),
      ],
    ),
  ),
  PveCommand(
    label: 'Renew ACME certificate',
    verb: 'PUT',
    path: '/nodes/{node}/certificates/acme/certificate',
    need: _certificates,
    follow: PveFollow.page,
    form: PveForm(
      sections: [
        PveSection('Renew', [
          PveFlag('force', 'Even if it lasts more than 30 days'),
        ]),
      ],
    ),
  ),
  PveCommand(
    label: 'Revoke ACME certificate',
    verb: 'DELETE',
    path: '/nodes/{node}/certificates/acme/certificate',
    need: _certificates,
    care: PveCare.typed,
    warning:
        'The authority declares it no longer good, and the node goes back to '
        'the certificate it made for itself.',
    follow: PveFollow.page,
  ),
];

// ─── Updates ────────────────────────────────────────────────────────────────

const pveRefreshUpdates = PveCommand(
  label: 'Check for updates',
  path: '/nodes/{node}/apt/update',
  need: _modify,
  follow: PveFollow.page,
);

const pveAddRepository = PveCommand(
  label: 'Add repository',
  verb: 'PUT',
  path: '/nodes/{node}/apt/repositories',
  need: _modify,
  submit: 'Add repository',
  done: 'Repository added',
  form: PveForm(
    sections: [
      PveSection('Repository', [
        PveChoice(
          'handle',
          'Repository',
          required: true,
          open: true,
          options: [
            PveOption('enterprise', 'Enterprise', 'Needs a subscription'),
            PveOption('no-subscription', 'No subscription'),
            PveOption('test', 'Test', 'Not for a server you need'),
          ],
        ),
      ]),
    ],
  ),
);
