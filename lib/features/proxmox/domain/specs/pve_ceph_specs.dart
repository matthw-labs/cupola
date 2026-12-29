/// Ceph, for the clusters that run it. A node without it says so, and none of
/// this is offered.
library;

import 'package:cupola/core/status/media_status.dart' show StatusTone;
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/utils/percent_format.dart';
import 'package:cupola/features/proxmox/domain/pve_access.dart';
import 'package:cupola/features/proxmox/domain/pve_collection.dart';
import 'package:cupola/features/proxmox/domain/pve_form.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_sources.dart';

const _root = PveNeed(['/'], ['Sys.Modify']);

const _autoscale = [
  PveOption('on', 'On its own'),
  PveOption('warn', 'Only say so'),
  PveOption('off', 'By hand'),
];

final pveCephPools = PveCollection(
  title: 'Pools',
  noun: 'pool',
  path: '/nodes/{node}/ceph/pool',
  idKey: 'pool_name',
  item: '/nodes/{node}/ceph/pool/{pool_name}',
  readsItem: false,
  name: (row) => '${row['pool_name']}',
  detail: (row) => [
    '${row['size']} copies, ${row['min_size']} at least',
    if (doubleOrNull(row['percent_used']) case final used?)
      '${formatPercent(used * 100, decimals: 1)} used',
  ],
  need: _root,
  follow: PveFollow.wait,
  deleteFollow: PveFollow.page,
  deleteCare: PveCare.typed,
  deleteWarning: 'Every disk of a guest that is in it is lost.',
  deleteOptions: const [
    PveConfirmSwitch('remove_storages', 'Remove its storages', on: true),
    PveConfirmSwitch(
      'remove_ecprofile',
      'Remove its erasure code',
      on: true,
      assumed: true,
    ),
    PveConfirmSwitch('force', 'Even while it is in use'),
  ],
  adapt: (row) => {
    ...row,
    'crush_rule': row['crush_rule_name'] ?? row['crush_rule'],
  },
  empty: 'No pools.',
  form: const PveForm(
    clear: PveClear.empty,
    sections: [
      PveSection('Pool', [
        PveText('name', 'Name', required: true, on: PveOn.create),
        PveNumber('size', 'Copies', min: 1, max: 7, initial: '3', hint: '3'),
        PveNumber(
          'min_size',
          'Copies it needs to work',
          min: 1,
          max: 7,
          initial: '2',
          hint: '2',
        ),
        PveChoice(
          'crush_rule',
          'CRUSH rule',
          source: PveSource('/nodes/{node}/ceph/rules', value: 'name'),
          unset: 'The usual',
        ),
        PveChoice(
          'pg_autoscale_mode',
          'Placement groups',
          options: _autoscale,
          fallback: 'warn',
          initial: 'on',
        ),
        PveNumber(
          'pg_num',
          'How many',
          min: 1,
          max: 32768,
          hint: '128',
          when: PveWhen('pg_autoscale_mode', [null, 'warn', 'off']),
        ),
        PveNumber('pg_num_min', 'At least', min: 1, max: 32768, advanced: true),
        PveText('target_size', 'Expected size', hint: '2T', advanced: true),
        PveNumber(
          'target_size_ratio',
          'Expected share',
          decimal: true,
          min: 0,
          advanced: true,
        ),
        PveChoice(
          'application',
          'Used for',
          fallback: 'rbd',
          options: [
            PveOption('rbd', 'Disks (RBD)'),
            PveOption('cephfs', 'Files (CephFS)'),
            PveOption('rgw', 'Objects (RGW)'),
          ],
          advanced: true,
        ),
        PveFlag(
          'add_storages',
          'Add it as a storage too',
          on: PveOn.create,
          initial: '1',
        ),
        PveNumber(
          'erasure-coding',
          'Erasure code, data parts',
          part: 'k',
          on: PveOn.create,
          min: 2,
          advanced: true,
        ),
        PveNumber(
          'erasure-coding',
          'Erasure code, spare parts',
          part: 'm',
          on: PveOn.create,
          min: 1,
          advanced: true,
        ),
        PveText(
          'erasure-coding',
          'Erasure code spread over',
          part: 'failure-domain',
          on: PveOn.create,
          hint: 'host',
          advanced: true,
        ),
        PveText(
          'erasure-coding',
          'Erasure code on disks of class',
          part: 'device-class',
          on: PveOn.create,
          hint: 'ssd',
          advanced: true,
        ),
        PveText(
          'erasure-coding',
          'Erasure code profile',
          part: 'profile',
          on: PveOn.create,
          advanced: true,
        ),
      ]),
    ],
  ),
);

/// The disks of Ceph, out of the tree it draws them in.
List<PveRow> pveCephOsdRows(Object? body) {
  final out = <PveRow>[];
  void walk(PveRow at, String? host) {
    if (at['type'] == 'osd') out.add({...at, 'host': host ?? at['host']});
    for (final child in mapRows(at['children'])) {
      walk(child, at['type'] == 'host' ? '${at['name']}' : host);
    }
  }

  final root = mapOrNull(mapOrNull(body)?['root']);
  if (root != null) walk(root, null);
  return out;
}

final pveCephOsds = PveCollection(
  title: 'OSDs',
  noun: 'OSD',
  about:
      'The disks of Ceph. Proxmox lets only root@pam make or destroy one, so '
      'Cupola gives you the command.',
  path: '/nodes/{node}/ceph/osd',
  idKey: 'id',
  parse: pveCephOsdRows,
  // Commands go to the node the disk is in.
  scopeOf: (row) => {if (row['host'] != null) 'node': '${row['host']}'},
  name: (row) => '${row['name']}',
  detail: (row) => [
    stringOrNull(row['host']),
    stringOrNull(row['device_class'])?.toUpperCase(),
    if (doubleOrNull(row['percent_used']) case final used?)
      '${formatPercent(used)} used',
  ],
  tone: (row) => row['status'] == 'up' && pveOn(row['in'])
      ? StatusTone.success
      : StatusTone.warning,
  stateWord: (row) => [
    row['status'] == 'up' ? 'Running' : 'Stopped',
    if (!pveOn(row['in'])) 'out',
  ].join(', '),
  canCreate: false,
  canEdit: false,
  canDelete: false,
  commands: [
    PveCommand(
      label: 'Put in',
      path: '/nodes/{node}/ceph/osd/{id}/in',
      need: _root,
      done: 'OSD is in',
      when: (row) => !pveOn(row['in']),
    ),
    PveCommand(
      label: 'Take out',
      path: '/nodes/{node}/ceph/osd/{id}/out',
      need: _root,
      care: PveCare.ask,
      warning: 'Ceph copies its data to the other disks, which takes a while.',
      done: 'OSD is out',
      when: (row) => pveOn(row['in']),
    ),
    const PveCommand(
      label: 'Scrub',
      path: '/nodes/{node}/ceph/osd/{id}/scrub',
      need: _root,
      done: 'Scrub started',
    ),
    const PveCommand(
      label: 'Deep scrub',
      path: '/nodes/{node}/ceph/osd/{id}/scrub',
      body: {'deep': true},
      need: _root,
      done: 'Deep scrub started',
    ),
    ..._cephService('osd.{id}'),
  ],
  empty: 'No OSDs.',
);

List<PveCommand> _cephService(String service) => [
  PveCommand(
    label: 'Start',
    path: '/nodes/{node}/ceph/start',
    body: {'service': service},
    need: _root,
    follow: PveFollow.wait,
    doing: 'Starting',
    done: 'Started',
  ),
  PveCommand(
    label: 'Restart',
    path: '/nodes/{node}/ceph/restart',
    body: {'service': service},
    need: _root,
    care: PveCare.ask,
    warning: 'Wait for Ceph to be healthy before the next one.',
    follow: PveFollow.wait,
    doing: 'Restarting',
    done: 'Restarted',
  ),
  PveCommand(
    label: 'Stop',
    path: '/nodes/{node}/ceph/stop',
    body: {'service': service},
    need: _root,
    care: PveCare.typed,
    warning: 'With too many stopped, every disk on Ceph stops answering.',
    follow: PveFollow.wait,
    doing: 'Stopping',
    done: 'Stopped',
  ),
];

PveCollection _daemons({
  required String title,
  required String noun,
  required String kind,
  required String id,
  required String about,
  List<PveField> more = const [],
}) => PveCollection(
  title: title,
  noun: noun,
  about: about,
  path: '/nodes/{node}/ceph/$kind',
  idKey: 'name',
  item: '/nodes/{node}/ceph/$kind/{name}',
  create: '/nodes/{:on}/ceph/$kind/{$id}',
  scopeOf: (row) => {if (row['host'] != null) 'node': '${row['host']}'},
  name: (row) => '${row['name']}',
  detail: (row) => [
    stringOrNull(row['host']),
    stringOrNull(row['addr'])?.split('/').first,
    stringOrNull(row['ceph_version_short']),
  ],
  tone: (row) => switch ('${row['state']}') {
    'stopped' || 'unknown' => StatusTone.warning,
    _ => StatusTone.success,
  },
  stateWord: (row) {
    final state = '${row['state'] ?? 'unknown'}';
    return '${state[0].toUpperCase()}${state.substring(1)}';
  },
  need: _root,
  canEdit: false,
  follow: PveFollow.page,
  deleteFollow: PveFollow.page,
  deleteCare: PveCare.typed,
  deleteWarning: 'Ceph needs more than half of its monitors to work.',
  commands: _cephService('$kind.{name}'),
  form: PveForm(
    sections: [
      PveSection(title, [
        const PveChoice(':on', 'On node', required: true, source: pveNodes),
        PveText(id, 'Name', required: true, help: 'Usually that of the node.'),
        ...more,
      ]),
    ],
  ),
);

final pveCephMonitors = _daemons(
  title: 'Monitors',
  noun: 'monitor',
  kind: 'mon',
  id: 'monid',
  about: 'They agree on the state of Ceph. Have three, on three nodes.',
  more: const [PveText('mon-address', 'Address', kind: PveTextKind.address)],
);
final pveCephManagers = _daemons(
  title: 'Managers',
  noun: 'manager',
  kind: 'mgr',
  id: 'id',
  about: 'One works and the others wait.',
);
final pveCephMetadata = _daemons(
  title: 'Metadata servers',
  noun: 'metadata server',
  kind: 'mds',
  id: 'name',
  about: 'CephFS needs at least one.',
  more: const [PveFlag('hotstandby', 'Ready to take over at once')],
);

final pveCephFileSystems = PveCollection(
  title: 'File systems',
  noun: 'file system',
  path: '/nodes/{node}/ceph/fs',
  idKey: 'name',
  create: '/nodes/{node}/ceph/fs/{name}',
  name: (row) => '${row['name']}',
  detail: (row) => [
    'Data in ${row['data_pool']}',
    'metadata in ${row['metadata_pool']}',
  ],
  need: _root,
  canEdit: false,
  follow: PveFollow.page,
  deleteFollow: PveFollow.page,
  deleteCare: PveCare.typed,
  deleteWarning: 'Every file in it is lost.',
  deleteOptions: const [
    PveConfirmSwitch('remove-storages', 'Remove its storages', on: true),
    PveConfirmSwitch('remove-pools', 'Remove its pools', on: true),
  ],
  empty: 'No file systems.',
  form: const PveForm(
    sections: [
      PveSection('File system', [
        PveText('name', 'Name', required: true, initial: 'cephfs'),
        PveNumber(
          'pg_num',
          'Placement groups',
          min: 8,
          max: 32768,
          hint: '128',
        ),
        PveFlag('add-storage', 'Add it as a storage too', initial: '1'),
      ]),
    ],
  ),
);

/// The switches that hold Ceph back while somebody works on it.
const pveCephFlags = PveSettings(
  title: 'Flags',
  path: '/cluster/ceph/flags',
  about: 'They hold Ceph back while somebody works on it.',
  need: _root,
  rowOf: _cephFlagsRow,
  form: PveForm(
    sections: [
      PveSection('While you work on it', [
        PveFlag('noout', 'Do not move data off a disk that is down'),
        PveFlag('norebalance', 'Do not spread data again'),
        PveFlag('norecover', 'Do not rebuild copies'),
        PveFlag('nobackfill', 'Do not fill new disks'),
        PveFlag('nodown', 'Do not mark disks as down'),
        PveFlag('noup', 'Do not mark disks as up'),
        PveFlag('noin', 'Do not take disks in'),
        PveFlag('noscrub', 'Do not scrub'),
        PveFlag('nodeep-scrub', 'Do not deep scrub'),
        PveFlag('noautoscale', 'Do not change the placement groups'),
        PveFlag('notieragent', 'Do not move data between tiers'),
        PveFlag(
          'pause',
          'Stop reading and writing',
          consequence: 'Every guest with a disk on Ceph freezes.',
        ),
      ]),
    ],
  ),
);

PveRow _cephFlagsRow(Object? body) => {
  for (final row in mapRows(body)) '${row['name']}': row['value'],
};

const pveCephSetUp = PveCommand(
  label: 'Set up Ceph',
  path: '/nodes/{node}/ceph/init',
  need: _root,
  submit: 'Set up',
  done: 'Ceph is set up',
  form: PveForm(
    sections: [
      PveSection('Network', [
        PveText(
          'network',
          'Public network',
          required: true,
          kind: PveTextKind.address,
          hint: '10.0.0.0/24',
        ),
        PveText(
          'cluster-network',
          'Network between its disks',
          kind: PveTextKind.address,
          unsetWords: 'The same',
        ),
        PveNumber('size', 'Copies', min: 1, max: 7, hint: '3'),
        PveNumber(
          'min_size',
          'Copies it needs to work',
          min: 1,
          max: 7,
          hint: '2',
        ),
        PveNumber(
          'pg_bits',
          'Placement group bits',
          min: 6,
          max: 14,
          advanced: true,
        ),
        PveFlag('disable_cephx', 'Without authentication', advanced: true),
      ]),
    ],
  ),
);

const pveCephRestartAll = PveCommand(
  label: 'Restart daemons one by one',
  path: '/cluster/ceph/restart-bulk',
  need: _root,
  care: PveCare.ask,
  warning: 'It waits for each one before going on to the next.',
  follow: PveFollow.page,
  submit: 'Restart',
  form: PveForm(
    sections: [
      PveSection('Restart', [
        PveChoice(
          'service-type',
          'Which',
          required: true,
          initial: 'osd',
          options: [
            PveOption('mon', 'Monitors'),
            PveOption('mgr', 'Managers'),
            PveOption('mds', 'Metadata servers'),
            PveOption('osd', 'OSDs'),
          ],
        ),
        PveFlag(
          'only-outdated',
          'Only the ones on an older version',
          initial: '1',
        ),
        PveFlag('force', 'Even if Ceph is not healthy'),
        PveFlag('dry-run', 'Only show what it would do'),
        PveNumber(
          'timeout',
          'Wait for each one',
          min: 30,
          max: 1800,
          unit: 'seconds',
        ),
      ]),
    ],
  ),
);

const pveCephMute = PveCommand(
  label: 'Mute a health warning',
  verb: 'PUT',
  path: '/cluster/ceph/health-mute/{:code}',
  body: {'value': true},
  need: _root,
  submit: 'Mute',
  done: 'Warning muted',
  form: PveForm(
    sections: [
      PveSection('Mute', [
        PveText(':code', 'Code', required: true, hint: 'OSD_DOWN'),
        PveText('ttl', 'For', hint: '1h', unsetWords: 'Until it is unmuted'),
        PveFlag('sticky', 'Even if it goes away and comes back'),
      ]),
    ],
  ),
);
