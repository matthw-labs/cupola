/// What Proxmox says and nobody edits: logs, versions, what the hardware is.
library;

import 'package:cupola/core/status/media_status.dart' show StatusTone;
import 'package:cupola/core/utils/byte_format.dart';
import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/utils/string_utils.dart';
import 'package:cupola/features/proxmox/domain/pve_access.dart';
import 'package:cupola/features/proxmox/domain/pve_collection.dart';
import 'package:cupola/features/proxmox/domain/pve_task_words.dart';

List<String> _text(Object? body) => switch (body) {
  final List<dynamic> list => [
    for (final entry in list) mapOrNull(entry)?['t']?.toString() ?? '$entry',
  ],
  null => const [],
  _ => '$body'.trimRight().split('\n'),
};

/// A row of a list one only looks at.
PveCollection _look({
  required String title,
  required String noun,
  required String path,
  required String idKey,
  required String Function(PveRow row) name,
  List<String> alsoBy = const [],
  String? plural,
  String? about,
  List<String?> Function(PveRow row)? detail,
  StatusTone? Function(PveRow row)? tone,
  String? Function(PveRow row)? stateWord,
  List<PveRow> Function(Object? body)? parse,
  Map<String, String> query = const {},
  String? empty,
  List<PveCommand> commands = const [],
  PveReport? log,
  List<(String, String?)> Function(PveRow row)? facts,
}) => PveCollection(
  title: title,
  noun: noun,
  plural: plural,
  about: about,
  path: path,
  idKey: idKey,
  alsoBy: alsoBy,
  name: name,
  detail: detail,
  tone: tone,
  stateWord: stateWord,
  parse: parse,
  query: query,
  empty: empty,
  canCreate: false,
  canEdit: false,
  canDelete: false,
  readsItem: false,
  commands: commands,
  log: log,
  facts: facts,
);

// ─── The cluster ────────────────────────────────────────────────────────────

/// The words of syslog's levels, 0 to 7.
const _priorities = [
  'Emergency',
  'Alert',
  'Critical',
  'Error',
  'Warning',
  'Notice',
  'Information',
  'Debug',
];

/// A moment Proxmox gives in seconds, as the app writes one.
String? pveMoment(Object? epoch) {
  final seconds = intOrNull(epoch);
  return seconds == null || seconds <= 0
      ? null
      : formatDateTimeStamp(
          DateTime.fromMillisecondsSinceEpoch(seconds * 1000),
        );
}

final pveClusterLog = _look(
  title: 'Cluster log',
  noun: 'entry',
  plural: 'entries',
  about: 'What was done on any node, and by whom.',
  path: '/cluster/log',
  idKey: 'id',
  query: const {'max': '200'},
  name: (row) => pveLogWords('${row['msg'] ?? ''}'),
  detail: (row) => [
    pveMoment(row['time']),
    stringOrNull(row['node']),
    stringOrNull(row['user']),
  ],
  tone: (row) => (intOrNull(row['pri']) ?? 6) <= 4 ? StatusTone.warning : null,
  stateWord: (row) {
    final level = intOrNull(row['pri']) ?? 6;
    return level <= 4 ? _priorities[level.clamp(0, 7)] : null;
  },
  empty: 'Nothing logged yet.',
);

final pveTwoFactorOverview = _look(
  title: 'Two-factor sign-in',
  noun: 'user',
  about:
      'Who has a second factor. Proxmox changes them only for somebody signed '
      'in with a password, so that is done in its own page.',
  path: '/access/tfa',
  idKey: 'userid',
  name: (row) => '${row['userid']}',
  detail: (row) => [
    if (row['entries'] case final List<dynamic> entries)
      countLabel(entries.length, 'factor'),
  ],
  tone: (row) => pveOn(row['totp-locked']) || row['tfa-locked-until'] != null
      ? StatusTone.warning
      : null,
  stateWord: (row) =>
      pveOn(row['totp-locked']) || row['tfa-locked-until'] != null
      ? 'Locked'
      : null,
  empty: 'Nobody has a second factor.',
  commands: [
    PveCommand(
      label: 'Unlock sign-in',
      verb: 'PUT',
      path: '/access/users/{userid}/unlock-tfa',
      need: const PveNeed(['/access/groups'], ['User.Modify']),
      when: (row) =>
          pveOn(row['totp-locked']) || row['tfa-locked-until'] != null,
      care: PveCare.ask,
      warning: 'Too many wrong codes locked it. Ask its owner first.',
      done: 'Sign-in unlocked',
    ),
  ],
);

final pveSanStatus = PveReport(
  title: 'SAN',
  path: '/cluster/san/status',
  about: 'The disks the nodes reach over a storage network.',
  facts: (body) {
    final row = mapOrNull(body) ?? const {};
    final luns = mapRows(row['luns']);
    return [
      for (final node in (mapOrNull(row['nodes']) ?? const {}).entries)
        if (mapOrNull(node.value) case final said?)
          (
            node.key,
            stringOrNull(said['error']) ?? stringOrNull(said['state']),
          ),
      for (final lun in luns)
        (
          stringOrNull(lun['alias']) ?? '${lun['wwid'] ?? 'Disk'}',
          [
            if (intOrNull(lun['size']) case final size?) formatBytes(size),
            stringOrNull(lun['state']),
          ].nonNulls.join(dotSeparator),
        ),
    ];
  },
  empty: 'No node says anything about a SAN.',
);

// ─── A node ─────────────────────────────────────────────────────────────────

const pveSystemLog = PveReport.log(
  title: 'System log',
  path: '/nodes/{node}/syslog',
  empty: 'Nothing logged.',
);

const pveFirewallLog = PveReport.log(
  title: 'Firewall log',
  path: '/nodes/{node}/firewall/log',
  empty: 'Nothing logged.',
);

const pveGuestFirewallLog = PveReport.log(
  title: 'Firewall log',
  path: '/nodes/{node}/{kind}/{vmid}/firewall/log',
  empty: 'Nothing logged.',
);

const pveCephLog = PveReport.log(
  title: 'Ceph log',
  path: '/nodes/{node}/ceph/log',
  empty: 'Nothing logged.',
);

const pveReplicationLog = PveReport.log(
  title: 'Log',
  path: '/nodes/{node}/replication/{id}/log',
  empty: 'It has not run yet.',
);

final pveAccessLog = _look(
  title: 'Requests',
  noun: 'request',
  about: 'Who asked this node for what. Cupola is among them.',
  path: '/nodes/{node}/access-log',
  idKey: 'uri',
  alsoBy: const ['time', 'method', 'auth-id', 'client', 'status'],
  query: const {'limit': '200'},
  parse: (body) => mapRows(mapOrNull(body)?['entries']),
  name: (row) => '${row['method'] ?? ''} ${row['uri'] ?? ''}'.trim(),
  detail: (row) => [
    pveMoment(row['time']),
    stringOrNull(row['auth-id']),
    stringOrNull(row['client']),
  ],
  stateWord: (row) => stringOrNull(row['status']),
  tone: (row) => (intOrNull(row['status']) ?? 0) >= 400
      ? StatusTone.warning
      : StatusTone.neutral,
  empty: 'No requests.',
);

final pveVersions = _look(
  title: 'Package versions',
  noun: 'package',
  path: '/nodes/{node}/apt/versions',
  idKey: 'Package',
  name: (row) => '${row['Package']}',
  detail: (row) => [
    stringOrNull(row['OldVersion']) ?? 'Not installed',
    if (stringOrNull(row['RunningKernel']) case final kernel?)
      'Running kernel $kernel',
  ],
  empty: 'No packages.',
);

final pveUpdateHistory = _look(
  title: 'Update history',
  noun: 'change',
  path: '/nodes/{node}/apt/history',
  idKey: 'start-time',
  query: const {'limit': '100'},
  name: (row) => pveMoment(row['start-time']) ?? 'Some time ago',
  detail: (row) => [
    if (row['packages'] case final List<dynamic> packages)
      countLabel(packages.length, 'package'),
    stringOrNull(row['command-line']),
  ],
  empty: 'Nothing was installed or removed yet.',
);

final pvePciDevices = _look(
  title: 'PCI devices',
  noun: 'device',
  about: 'What can be given to a VM, with a mapping of the datacenter.',
  path: '/nodes/{node}/hardware/pci',
  idKey: 'id',
  name: (row) =>
      stringOrNull(row['device_name']) ?? stringOrNull(row['device']) ?? '—',
  detail: (row) => [
    stringOrNull(row['vendor_name']),
    stringOrNull(row['id']),
    switch (intOrNull(row['iommugroup'])) {
      final group? when group >= 0 => 'IOMMU group $group',
      _ => null,
    },
  ],
  empty: 'No PCI devices.',
);

final pveUsbDevices = _look(
  title: 'USB devices',
  noun: 'device',
  path: '/nodes/{node}/hardware/usb',
  idKey: 'devnum',
  alsoBy: const ['busnum'],
  name: (row) =>
      stringOrNull(row['product']) ??
      '${row['vendid'] ?? '?'}:${row['prodid'] ?? '?'}',
  detail: (row) => [
    stringOrNull(row['manufacturer']),
    '${row['vendid'] ?? '?'}:${row['prodid'] ?? '?'}',
    if (row['busnum'] != null) 'Bus ${row['busnum']}',
  ],
  empty: 'Nothing is plugged in.',
);

final pveNodeTraffic = _look(
  title: 'Guests\' traffic',
  noun: 'card',
  path: '/nodes/{node}/netstat',
  idKey: 'vmid',
  alsoBy: const ['dev'],
  name: (row) => 'Guest ${row['vmid']}\u00A0· ${row['dev']}',
  detail: (row) => [
    if (intOrNull(row['in']) case final amount?) '${formatBytes(amount)} in',
    if (intOrNull(row['out']) case final amount?) '${formatBytes(amount)} out',
  ],
  empty: 'No guest runs here.',
);

final pveIscsiTargets = _look(
  title: 'iSCSI sessions',
  noun: 'session',
  path: '/nodes/{node}/san/iscsi/target',
  idKey: 'target',
  alsoBy: const ['portal'],
  name: (row) => '${row['target'] ?? row['iqn'] ?? '—'}',
  detail: (row) => [stringOrNull(row['portal']), stringOrNull(row['state'])],
  empty: 'No iSCSI sessions.',
);

final pveSanDisks = _look(
  title: 'SAN disks',
  noun: 'disk',
  path: '/nodes/{node}/san/luns',
  idKey: 'wwid',
  name: (row) => '${row['alias'] ?? row['wwid'] ?? '—'}',
  detail: (row) => [
    if (intOrNull(row['size']) case final size?) formatBytes(size),
    stringOrNull(row['vendor']),
    stringOrNull(row['model']),
  ],
  stateWord: (row) => stringOrNull(row['state']),
  empty: 'No disks from a SAN.',
);

final pveNvmeControllers = _look(
  title: 'NVMe over fabrics',
  noun: 'controller',
  path: '/nodes/{node}/san/nvmeof/controller',
  idKey: 'controller',
  name: (row) => '${row['subsysnqn'] ?? row['controller']}',
  detail: (row) => [
    stringOrNull(row['controller']),
    stringOrNull(row['address']) ?? stringOrNull(row['traddr']),
  ],
  stateWord: (row) => stringOrNull(row['state']),
  commands: const [
    PveCommand(
      label: 'Detach',
      verb: 'DELETE',
      path: '/nodes/{node}/san/nvmeof/controller/{controller}',
      need: PveNeed(['/nodes/{node}'], ['Sys.Modify']),
      care: PveCare.typed,
      warning: 'Guests with a disk there stop reading and writing.',
      done: 'Controller detached',
    ),
  ],
  empty: 'No NVMe controllers over the network.',
);

final pveNodeReport = PveReport(
  title: 'System report',
  path: '/nodes/{node}/report',
  about: 'Everything about the node, for whoever helps you with it.',
  lines: _text,
  wait: const Duration(minutes: 2),
);

final pveReplicationStatus = _look(
  title: 'Replication',
  noun: 'job',
  about: 'The jobs that copy the guests of this node to another.',
  path: '/nodes/{node}/replication',
  idKey: 'id',
  name: (row) => 'Guest ${row['guest']} to ${row['target']}',
  detail: (row) => [
    if (pveMoment(row['last_sync']) case final at?) 'Last $at',
    if (pveMoment(row['next_sync']) case final at?) 'Next $at',
    stringOrNull(row['error']),
  ],
  tone: (row) => (intOrNull(row['fail_count']) ?? 0) > 0
      ? StatusTone.warning
      : StatusTone.success,
  stateWord: (row) => (intOrNull(row['fail_count']) ?? 0) > 0 ? 'Failed' : 'OK',
  empty: 'Nothing is replicated from here.',
  log: pveReplicationLog,
  facts: (row) => [
    ('Job', stringOrNull(row['id'])),
    ('Schedule', stringOrNull(row['schedule'])),
    ('Last sync', pveMoment(row['last_sync'])),
    ('Next sync', pveMoment(row['next_sync'])),
    if ((intOrNull(row['fail_count']) ?? 0) > 0)
      ('Failed in a row', '${intOrNull(row['fail_count'])}'),
    if (stringOrNull(row['error']) case final error?) ('Error', error),
  ],
  commands: const [
    PveCommand(
      label: 'Replicate now',
      path: '/nodes/{node}/replication/{id}/schedule_now',
      need: PveNeed(['/vms/{guest}'], ['VM.Replicate']),
      done: 'It runs in a moment',
    ),
  ],
);

// ─── Ceph ───────────────────────────────────────────────────────────────────

final pveCephStatus = PveReport(
  title: 'Health',
  path: '/cluster/ceph/status',
  facts: (body) {
    final row = mapOrNull(body) ?? const {};
    final health = mapOrNull(row['health']) ?? const {};
    final placement = mapOrNull(row['pgmap']) ?? const {};
    final disks = mapOrNull(row['osdmap']) ?? const {};
    final monitors = mapOrNull(row['monmap']) ?? const {};
    return [
      (
        'Health',
        switch (health['status']) {
          'HEALTH_OK' => 'OK',
          'HEALTH_WARN' => 'Warning',
          'HEALTH_ERR' => 'Error',
          _ => null,
        },
      ),
      for (final check in (mapOrNull(health['checks']) ?? const {}).entries)
        (
          check.key,
          stringOrNull(
            mapOrNull(mapOrNull(check.value)?['summary'])?['message'],
          ),
        ),
      ('Monitors', stringOrNull(monitors['num_mons'])),
      (
        'OSDs',
        disks['num_osds'] == null
            ? null
            : '${disks['num_up_osds']} up and ${disks['num_in_osds']} in of '
                  '${disks['num_osds']}',
      ),
      ('Placement groups', stringOrNull(placement['num_pgs'])),
      if (intOrNull(placement['bytes_total']) case final total?)
        (
          'Used',
          formatBytesOfTotal(intOrNull(placement['bytes_used']) ?? 0, total),
        ),
      ('Reading', _perSecond(placement['read_bytes_sec'])),
      ('Writing', _perSecond(placement['write_bytes_sec'])),
    ];
  },
);

String? _perSecond(Object? wire) {
  final amount = intOrNull(wire);
  return amount == null ? null : '${formatBytes(amount)}/s';
}

final pveCephMutes = _look(
  title: 'Health warnings',
  noun: 'warning',
  path: '/cluster/ceph/health-mute',
  idKey: 'code',
  name: (row) => '${row['code'] ?? row['name'] ?? '—'}',
  detail: (row) => [stringOrNull(row['summary'])],
  stateWord: (row) =>
      pveOn(row['muted']) || row['ttl'] != null ? 'Muted' : null,
  empty: 'Nothing is muted.',
  commands: const [
    PveCommand(
      label: 'Unmute',
      verb: 'PUT',
      path: '/cluster/ceph/health-mute/{code}',
      body: {'value': false},
      need: PveNeed(['/'], ['Sys.Modify']),
      done: 'Warning unmuted',
    ),
  ],
);

final pveCephConfiguration = PveReport(
  title: 'Configuration',
  path: '/nodes/{node}/ceph/cfg/raw',
  lines: _text,
);

final pveCephSettings = _look(
  title: 'Settings in its database',
  noun: 'setting',
  path: '/nodes/{node}/ceph/cfg/db',
  idKey: 'name',
  alsoBy: const ['section', 'mask'],
  name: (row) => '${row['name']}',
  detail: (row) => [stringOrNull(row['value']), stringOrNull(row['section'])],
  empty: 'Nothing changed from its defaults.',
);

final pveCephCrush = PveReport(
  title: 'CRUSH map',
  path: '/nodes/{node}/ceph/crush',
  lines: _text,
);

final pveCephRules = _look(
  title: 'CRUSH rules',
  noun: 'rule',
  path: '/nodes/{node}/ceph/rules',
  idKey: 'name',
  name: (row) => '${row['name']}',
  empty: 'No rules.',
);

// ─── A guest ────────────────────────────────────────────────────────────────

/// What a VM's agent says of the system inside.
final pveAgentReports = [
  PveReport(
    title: 'System',
    path: '/nodes/{node}/qemu/{vmid}/agent/get-osinfo',
    facts: (body) {
      final row = mapOrNull(mapOrNull(body)?['result']) ?? const {};
      return [
        ('System', stringOrNull(row['pretty-name'] ?? row['name'])),
        ('Version', stringOrNull(row['version'])),
        ('Kernel', stringOrNull(row['kernel-release'])),
        ('Machine', stringOrNull(row['machine'])),
      ];
    },
  ),
  PveReport(
    title: 'File systems',
    path: '/nodes/{node}/qemu/{vmid}/agent/get-fsinfo',
    facts: (body) => [
      for (final row in mapRows(mapOrNull(body)?['result']))
        (
          '${row['mountpoint'] ?? row['name'] ?? '—'}',
          [
            stringOrNull(row['type']),
            if (intOrNull(row['total-bytes']) case final total?)
              formatBytesOfTotal(intOrNull(row['used-bytes']) ?? 0, total),
          ].nonNulls.join(dotSeparator),
        ),
    ],
    empty: 'It named no file systems.',
  ),
  PveReport(
    title: 'Signed-in users',
    path: '/nodes/{node}/qemu/{vmid}/agent/get-users',
    facts: (body) => [
      for (final row in mapRows(mapOrNull(body)?['result']))
        ('${row['user'] ?? '—'}', pveMoment(row['login-time'])),
    ],
    empty: 'Nobody is signed in.',
  ),
  PveReport(
    title: 'Clock',
    path: '/nodes/{node}/qemu/{vmid}/agent/get-timezone',
    facts: (body) {
      final row = mapOrNull(mapOrNull(body)?['result']) ?? const {};
      return [('Time zone', stringOrNull(row['zone']))];
    },
  ),
  PveReport(
    title: 'Agent',
    path: '/nodes/{node}/qemu/{vmid}/agent/info',
    facts: (body) {
      final row = mapOrNull(mapOrNull(body)?['result']) ?? const {};
      final commands = mapRows(row['supported_commands']);
      return [
        ('Version', stringOrNull(row['version'])),
        (
          'Can do',
          commands.isEmpty
              ? null
              : [
                  for (final command in commands)
                    if (pveOn(command['enabled'])) '${command['name']}',
                ].join(', '),
        ),
      ];
    },
  ),
];
