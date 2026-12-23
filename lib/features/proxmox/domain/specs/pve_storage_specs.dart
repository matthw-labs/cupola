/// Storages, what is kept on them, and backups.
library;

import 'package:cupola/core/status/media_status.dart' show StatusTone;
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/features/proxmox/domain/pve_access.dart';
import 'package:cupola/features/proxmox/domain/pve_collection.dart';
import 'package:cupola/features/proxmox/domain/pve_form.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_sources.dart';

const kPveStorageTypes = {
  'dir': 'Directory',
  'lvm': 'LVM',
  'lvmthin': 'LVM-thin',
  'zfspool': 'ZFS',
  'btrfs': 'BTRFS',
  'nfs': 'NFS',
  'cifs': 'SMB/CIFS',
  'pbs': 'Proxmox Backup Server',
  'iscsi': 'iSCSI',
  'iscsidirect': 'iSCSI (direct)',
  'rbd': 'Ceph RBD',
  'cephfs': 'CephFS',
  'zfs': 'ZFS over iSCSI',
  'esxi': 'ESXi',
  'nvmeof': 'NVMe over fabrics',
};

/// What a storage may keep, by Proxmox's word for it.
const kPveContentOptions = [
  PveOption('images', 'VM disks'),
  PveOption('rootdir', 'Container disks'),
  PveOption('iso', 'ISO images'),
  PveOption('vztmpl', 'Container templates'),
  PveOption('backup', 'Backups'),
  PveOption('snippets', 'Snippets'),
  PveOption('import', 'Disk images to import'),
];

const _files = ['dir', 'nfs', 'cifs', 'cephfs', 'btrfs'];
const _from = PveChoice(
  ':node',
  'Look for it from',
  on: PveOn.create,
  source: pveNodes,
  types: ['nfs', 'lvm', 'lvmthin', 'zfspool', 'iscsi'],
  help: 'The node that reads the lists below.',
);

/// How many backups to keep, whose parts are the same wherever it is asked.
List<PveField> pvePruneFields({
  String key = 'prune-backups',
  List<String> types = const [],
}) => [
  PveFlag(
    key,
    'Keep every backup',
    part: 'keep-all',
    types: types,
    consequence:
        'Older backups are deleted when the next one is made, down to what '
        'you keep.',
  ),
  for (final (part, label) in const [
    ('keep-last', 'Keep the last'),
    ('keep-hourly', 'One an hour, for hours'),
    ('keep-daily', 'One a day, for days'),
    ('keep-weekly', 'One a week, for weeks'),
    ('keep-monthly', 'One a month, for months'),
    ('keep-yearly', 'One a year, for years'),
  ])
    PveNumber(
      key,
      label,
      part: part,
      min: 0,
      types: types,
      when: PveWhen('$key.keep-all', const [null, '0']),
    ),
];

const _need = PveNeed(
  ['/storage/{storage}', '/storage'],
  ['Datastore.Allocate'],
);

final pveStorageForm = PveForm(
  types: [
    for (final MapEntry(:key, :value) in kPveStorageTypes.entries)
      PveType(key, value, _typeDetails[key]),
  ],
  sections: [
    PveSection('Storage', [
      const PveText('storage', 'Name', required: true, on: PveOn.create),
      const PveFlag('disable', 'Enabled', inverted: true),
      const PveChoice(
        'content',
        'What it keeps',
        multiple: true,
        open: true,
        options: kPveContentOptions,
        unset: 'The usual for its type',
      ),
      const PveChoice(
        'nodes',
        'Nodes',
        source: pveNodes,
        multiple: true,
        unset: 'All of them',
      ),
      const PveFlag(
        'shared',
        'The same on every node',
        types: ['dir', 'lvm', 'btrfs', 'esxi'],
        help: 'Only says so. It does not copy anything between the nodes.',
      ),
    ]),
    const PveSection('Where it is', [
      _from,
      PveText(
        'path',
        'Path',
        required: true,
        on: PveOn.create,
        types: ['dir', 'btrfs'],
        hint: '/mnt/data',
      ),
      PveText(
        'server',
        'Server',
        required: true,
        on: PveOn.create,
        kind: PveTextKind.address,
        types: ['nfs', 'cifs', 'pbs', 'esxi'],
      ),
      PveChoice(
        'export',
        'Export',
        required: true,
        on: PveOn.create,
        types: ['nfs'],
        open: true,
        source: PveSource(
          '/nodes/{:node}/scan/nfs',
          value: 'path',
          detail: 'options',
          parameters: {'server': '{server}'},
        ),
      ),
      PveText(
        'share',
        'Share',
        required: true,
        on: PveOn.create,
        types: ['cifs'],
      ),
      PveText(
        'subdir',
        'Folder in it',
        types: ['cifs', 'cephfs'],
        hint: '/proxmox',
      ),
      PveText(
        'datastore',
        'Datastore',
        required: true,
        on: PveOn.create,
        types: ['pbs'],
      ),
      PveText('namespace', 'Namespace', types: ['pbs', 'rbd']),
      PveNumber(
        'port',
        'Port',
        min: 1,
        max: 65535,
        types: ['pbs', 'esxi'],
        hint: 'The usual one',
      ),
      PveText(
        'username',
        'User name',
        types: ['cifs', 'pbs', 'esxi', 'cephfs', 'rbd'],
        hint: 'backup@pbs!proxmox',
      ),
      PveText(
        'password',
        'Password or token secret',
        kind: PveTextKind.secret,
        types: ['cifs', 'pbs', 'esxi'],
      ),
      PveText('domain', 'Domain', types: ['cifs']),
      PveChoice(
        'smbversion',
        'SMB version',
        types: ['cifs'],
        fallback: 'default',
        options: [
          PveOption('default', 'Automatic'),
          PveOption('2.0'),
          PveOption('2.1'),
          PveOption('3'),
          PveOption('3.0'),
          PveOption('3.11'),
        ],
      ),
      PveText(
        'fingerprint',
        'Certificate fingerprint',
        types: ['pbs'],
        help: 'For a server with its own certificate. Its dashboard shows it.',
      ),
      PveFlag(
        'skip-cert-verification',
        'Do not check its certificate',
        types: ['esxi'],
      ),
      PveChoice(
        'vgname',
        'Volume group',
        required: true,
        on: PveOn.create,
        types: ['lvm', 'lvmthin'],
        open: true,
        source: PveSource('/nodes/{:node}/scan/lvm', value: 'vg'),
      ),
      PveText(
        'base',
        'Base volume',
        on: PveOn.create,
        types: ['lvm'],
        advanced: true,
        help: 'The iSCSI volume the group is on.',
      ),
      PveChoice(
        'thinpool',
        'Thin pool',
        required: true,
        on: PveOn.create,
        types: ['lvmthin'],
        open: true,
        source: PveSource(
          '/nodes/{:node}/scan/lvmthin',
          value: 'lv',
          parameters: {'vg': '{vgname}'},
        ),
      ),
      PveChoice(
        'pool',
        'ZFS pool',
        required: true,
        on: PveOn.create,
        types: ['zfspool'],
        open: true,
        source: PveSource('/nodes/{:node}/scan/zfs', value: 'pool'),
      ),
      PveText(
        'pool',
        'Pool',
        required: true,
        on: PveOn.create,
        types: ['zfs', 'rbd'],
      ),
      PveText('data-pool', 'Data pool', types: ['rbd'], advanced: true),
      PveText(
        'portal',
        'Portal',
        required: true,
        on: PveOn.create,
        kind: PveTextKind.address,
        types: ['iscsi', 'iscsidirect', 'zfs'],
      ),
      PveChoice(
        'target',
        'Target',
        required: true,
        on: PveOn.create,
        types: ['iscsi'],
        open: true,
        source: PveSource(
          '/nodes/{:node}/scan/iscsi',
          value: 'target',
          parameters: {'portal': '{portal}'},
        ),
      ),
      PveText(
        'target',
        'Target',
        required: true,
        on: PveOn.create,
        types: ['iscsidirect', 'zfs'],
      ),
      PveChoice(
        'iscsiprovider',
        'iSCSI provider',
        required: true,
        on: PveOn.create,
        types: ['zfs'],
        options: [
          PveOption('LIO'),
          PveOption('istgt'),
          PveOption('iet', 'IET'),
          PveOption('comstar', 'Comstar'),
        ],
      ),
      PveText('portals', 'Portals', required: true, types: ['nvmeof']),
      PveText(
        'subsysnqn',
        'Subsystem NQN',
        required: true,
        on: PveOn.create,
        types: ['nvmeof'],
      ),
      PveText(
        'monhost',
        'Monitors',
        types: ['rbd', 'cephfs'],
        hint: '10.0.0.1 10.0.0.2',
        help: 'Nothing uses the Ceph of this cluster.',
      ),
      PveText(
        'keyring',
        'Keyring',
        types: ['rbd', 'cephfs'],
        kind: PveTextKind.secret,
      ),
      PveText('fs-name', 'File system', types: ['cephfs']),
    ]),
    PveSection('Backups', [
      ...pvePruneFields(
        types: ['dir', 'nfs', 'cifs', 'cephfs', 'btrfs', 'pbs'],
      ),
      const PveNumber(
        'max-protected-backups',
        'Protected backups for each guest, at most',
        min: -1,
        types: ['dir', 'nfs', 'cifs', 'cephfs', 'btrfs', 'pbs'],
        help: '-1 for no limit.',
      ),
      const PveText(
        'encryption-key',
        'Encryption key',
        kind: PveTextKind.secret,
        types: ['pbs'],
        help: 'The key itself, or autogen for a new one.',
        consequence:
            'Without this key nobody can read the backups. Keep a copy '
            'somewhere else.',
      ),
      const PveText(
        'master-pubkey',
        'Master public key',
        types: ['pbs'],
        kind: PveTextKind.block,
        help: 'In base64.',
        advanced: true,
      ),
    ]),
    PveSection('Details', [
      const PveChoice(
        'format',
        'Disk format',
        on: PveOn.create,
        types: _files,
        advanced: true,
        unset: 'The usual for its type',
        options: [
          PveOption('raw'),
          PveOption('qcow2'),
          PveOption('vmdk'),
          PveOption('subvol'),
        ],
      ),
      const PveChoice(
        'preallocation',
        'Set space aside',
        types: ['dir', 'nfs', 'cifs', 'btrfs'],
        advanced: true,
        fallback: 'metadata',
        options: [
          PveOption('off', 'No'),
          PveOption('metadata', 'For the metadata'),
          PveOption('falloc', 'All of it, quickly'),
          PveOption('full', 'All of it, written'),
        ],
      ),
      const PveFlag(
        'snapshot-as-volume-chain',
        'Snapshots as a chain of volumes',
        types: ['dir', 'nfs', 'cifs', 'lvm'],
        on: PveOn.create,
        advanced: true,
        help: 'For storages that have no snapshots of their own.',
      ),
      const PveText(
        'is_mountpoint',
        'Use it only while mounted',
        types: ['dir', 'btrfs'],
        advanced: true,
        hint: 'yes',
        help: 'yes, or the path that has to be mounted.',
      ),
      const PveFlag(
        'create-base-path',
        'Create the folder',
        types: _files,
        fallback: true,
        advanced: true,
      ),
      const PveFlag(
        'create-subdirs',
        'Create the folders in it',
        types: _files,
        fallback: true,
        advanced: true,
      ),
      const PveText(
        'content-dirs',
        'Folder of each content',
        types: ['dir', 'nfs', 'cifs', 'cephfs'],
        hint: 'iso=/isos,backup=/dumps',
        advanced: true,
      ),
      const PveText(
        'options',
        'Mount options',
        types: ['nfs', 'cifs', 'cephfs'],
        hint: 'vers=4.2',
        advanced: true,
      ),
      const PveFlag(
        'nocow',
        'No copy on write',
        types: ['btrfs'],
        advanced: true,
        consequence:
            'Without copy on write there are no checksums: damage to a disk '
            'cannot be seen or repaired.',
      ),
      const PveFlag('fuse', 'Mount through FUSE', types: ['cephfs']),
      const PveFlag('krbd', 'Through the kernel (KRBD)', types: ['rbd']),
      const PveFlag('sparse', 'Thin volumes', types: ['zfspool', 'zfs']),
      const PveText('blocksize', 'Block size', types: ['zfspool'], hint: '16k'),
      const PveText(
        'blocksize',
        'Block size',
        on: PveOn.create,
        types: ['zfs'],
        hint: '16k',
      ),
      const PveText(
        'mountpoint',
        'Mount point',
        types: ['zfspool'],
        advanced: true,
      ),
      const PveFlag('nowritecache', 'No write cache', types: ['zfs']),
      const PveText('comstar_hg', 'Host group', types: ['zfs'], advanced: true),
      const PveText(
        'comstar_tg',
        'Target group',
        types: ['zfs'],
        advanced: true,
      ),
      const PveText(
        'lio_tpg',
        'LIO portal group',
        types: ['zfs'],
        advanced: true,
      ),
      const PveText(
        'zfs-base-path',
        'Path of the ZFS volumes',
        types: ['zfs'],
        advanced: true,
      ),
      const PveFlag(
        'saferemove',
        'Wipe removed volumes',
        types: ['lvm'],
        help: 'Writes zeros over a volume before it is let go.',
      ),
      const PveText(
        'saferemove_throughput',
        'Wipe at most at',
        types: ['lvm'],
        hint: '10485760',
        advanced: true,
      ),
      const PveChoice(
        'saferemove-stepsize',
        'Wipe in steps of',
        types: ['lvm'],
        advanced: true,
        unset: 'Automatic',
        options: [
          PveOption('1', '1\u00A0MiB'),
          PveOption('2', '2\u00A0MiB'),
          PveOption('4', '4\u00A0MiB'),
          PveOption('8', '8\u00A0MiB'),
          PveOption('16', '16\u00A0MiB'),
          PveOption('32', '32\u00A0MiB'),
        ],
      ),
      const PveFlag(
        'on-volume-remove',
        'Discard removed volumes',
        part: 'discard',
        types: ['lvm'],
        advanced: true,
      ),
      const PveFlag(
        'tagged_only',
        'Only volumes Proxmox tagged',
        types: ['lvm'],
        advanced: true,
      ),
      const PveFlag(
        'managed-multipath',
        'Let Proxmox set up multipath',
        types: ['iscsi'],
        advanced: true,
      ),
      const PveNumber(
        'fast-io-fail-tmo',
        'Give up on a lost path after',
        min: -1,
        unit: 'seconds',
        types: ['nvmeof'],
        advanced: true,
      ),
      for (final (part, label) in const [
        ('default', 'Speed limit'),
        ('restore', 'Speed limit, restoring'),
        ('migration', 'Speed limit, migrating'),
        ('clone', 'Speed limit, cloning'),
        ('move', 'Speed limit, moving a disk'),
      ])
        PveNumber(
          'bwlimit',
          label,
          part: part,
          min: 0,
          unit: 'KiB/s',
          hint: 'The datacenter\'s',
          advanced: true,
          types: const [
            'cephfs',
            'cifs',
            'dir',
            'iscsi',
            'iscsidirect',
            'lvm',
            'lvmthin',
            'nfs',
            'nvmeof',
            'rbd',
            'zfs',
            'zfspool',
          ],
        ),
    ]),
  ],
);

const _typeDetails = {
  'dir': 'A folder on the nodes',
  'lvm': 'A volume group',
  'lvmthin': 'A thin pool, with snapshots',
  'zfspool': 'A pool on the nodes',
  'btrfs': 'A BTRFS folder',
  'nfs': 'A share of another machine',
  'cifs': 'A Windows or Samba share',
  'pbs': 'Deduplicated backups',
  'iscsi': 'A SAN',
  'iscsidirect': 'A SAN, without mounting it',
  'rbd': 'Block storage of Ceph',
  'cephfs': 'File storage of Ceph',
  'zfs': 'Another machine\'s ZFS',
  'esxi': 'VMs to import from VMware',
  'nvmeof': 'A SAN over NVMe',
};

final pveStorages = PveCollection(
  title: 'Storages',
  noun: 'storage',
  path: '/storage',
  idKey: 'storage',
  name: (row) => '${row['storage']}',
  detail: (row) => [
    kPveStorageTypes[row['type']] ?? stringOrNull(row['type']),
    stringOrNull(row['nodes']),
  ],
  tone: (row) => pveOn(row['disable']) ? StatusTone.neutral : null,
  stateWord: (row) => pveOn(row['disable']) ? 'Off' : null,
  need: _need,
  deleteCare: PveCare.typed,
  deleteWarning:
      'Proxmox forgets the storage. What is on it stays where it is, and the '
      'guests with disks there cannot start.',
  form: pveStorageForm,
);

// ─── What is on a storage ───────────────────────────────────────────────────

const _templates = PveNeed(
  ['/storage/{storage}'],
  ['Datastore.AllocateTemplate'],
);
const _algorithms = [
  PveOption('md5', 'MD5'),
  PveOption('sha1', 'SHA-1'),
  PveOption('sha224', 'SHA-224'),
  PveOption('sha256', 'SHA-256'),
  PveOption('sha384', 'SHA-384'),
  PveOption('sha512', 'SHA-512'),
];

const pveDownload = PveCommand(
  label: 'Download from an address',
  path: '/nodes/{node}/storage/{storage}/download-url',
  need: _templates,
  follow: PveFollow.page,
  submit: 'Download',
  form: PveForm(
    sections: [
      PveSection('File', [
        PveText(
          'url',
          'Address',
          required: true,
          kind: PveTextKind.address,
          hint: 'https://…/debian-13.iso',
          pattern: '^https?://',
          patternWords: 'Start with https:// or http://',
        ),
        PveText('filename', 'Save it as', required: true),
        PveChoice(
          'content',
          'What it is',
          required: true,
          initial: 'iso',
          options: [
            PveOption('iso', 'An ISO image'),
            PveOption('vztmpl', 'A container template'),
            PveOption('import', 'A disk image to import'),
          ],
        ),
        PveFlag(
          'verify-certificates',
          'Check the certificate of the site',
          fallback: true,
        ),
        PveChoice(
          'checksum-algorithm',
          'Checksum',
          unset: 'None',
          options: _algorithms,
        ),
        PveText(
          'checksum',
          'Checksum value',
          required: true,
          when: PveWhen('checksum-algorithm', [
            'md5',
            'sha1',
            'sha224',
            'sha256',
            'sha384',
            'sha512',
          ]),
        ),
        PveText(
          'compression',
          'Unpack it from',
          hint: 'gz, lzo, zst or bz2',
          advanced: true,
        ),
      ]),
    ],
  ),
);

const pvePullImage = PveCommand(
  label: 'Pull a container image',
  path: '/nodes/{node}/storage/{storage}/oci-registry-pull',
  need: _templates,
  follow: PveFollow.page,
  submit: 'Pull image',
  form: PveForm(
    sections: [
      PveSection('Image', [
        PveText(
          'reference',
          'Image',
          required: true,
          hint: 'docker.io/library/alpine:latest',
        ),
        PveText('filename', 'Save it as', advanced: true),
      ]),
    ],
  ),
);

const pveNewVolume = PveCommand(
  label: 'New disk image',
  path: '/nodes/{node}/storage/{storage}/content',
  need: PveNeed(['/storage/{storage}'], ['Datastore.AllocateSpace']),
  submit: 'Create disk image',
  done: 'Disk image created',
  form: PveForm(
    sections: [
      PveSection('Disk image', [
        PveChoice('vmid', 'For', required: true, source: pveGuestIds),
        PveText(
          'filename',
          'Name',
          required: true,
          hint: 'vm-100-disk-1.qcow2',
        ),
        PveText('size', 'Size', required: true, hint: '32G'),
        PveChoice(
          'format',
          'Format',
          unset: 'The usual for the storage',
          options: [
            PveOption('raw'),
            PveOption('qcow2'),
            PveOption('vmdk'),
            PveOption('subvol'),
          ],
        ),
      ]),
    ],
  ),
);

/// The notes of a volume and whether it can be deleted.
const pveVolumeSettings = PveSettings(
  title: 'Notes and protection',
  path: '/nodes/{node}/storage/{storage}/content/{volume}',
  need: PveNeed(['/storage/{storage}'], ['Datastore.Allocate']),
  form: PveForm(
    clear: PveClear.empty,
    sections: [
      PveSection('Volume', [
        PveText('notes', 'Notes', kind: PveTextKind.notes),
        PveFlag(
          'protected',
          'Protected',
          help: 'It cannot be deleted, by hand or to make room.',
        ),
      ]),
    ],
  ),
);

// ─── Backups ────────────────────────────────────────────────────────────────

const _modes = [
  PveOption('snapshot', 'Snapshot', 'The guest keeps running'),
  PveOption('suspend', 'Suspend', 'It pauses for a while'),
  PveOption('stop', 'Stop', 'It stops, and starts again'),
];
const _compress = [
  PveOption('zstd', 'Zstandard'),
  PveOption('lzo', 'LZO'),
  PveOption('gzip', 'gzip'),
  PveOption('0', 'None'),
];

/// What a backup and a job both ask.
const List<PveField> _backupHow = [
  PveChoice(
    'storage',
    'To storage',
    source: PveSource(
      '/storage',
      value: 'storage',
      detail: 'type',
      where: {
        'content': ['backup'],
      },
    ),
    required: true,
  ),
  PveChoice(
    'mode',
    'Mode',
    options: _modes,
    fallback: 'snapshot',
    initial: 'snapshot',
  ),
  PveChoice(
    'compress',
    'Compression',
    options: _compress,
    initial: 'zstd',
    fallback: '0',
  ),
  PveText(
    'notes-template',
    'Notes',
    hint: '{{guestname}}',
    help: 'Proxmox fills in {{guestname}}, {{vmid}}, {{node}} and {{cluster}}.',
  ),
  PveChoice(
    'notification-mode',
    'Notify',
    fallback: 'auto',
    options: [
      PveOption('auto', 'Automatic'),
      PveOption('notification-system', 'By the notification matchers'),
      PveOption('legacy-sendmail', 'By email, the older way'),
      PveOption('none', 'Never'),
    ],
  ),
  PveText(
    'mailto',
    'Email to',
    when: PveWhen('notification-mode', [null, 'auto', 'legacy-sendmail']),
    kind: PveTextKind.email,
  ),
  PveChoice(
    'mailnotification',
    'Email when',
    when: PveWhen('notification-mode', [null, 'auto', 'legacy-sendmail']),
    fallback: 'always',
    options: [
      PveOption('always', 'Always'),
      PveOption('failure', 'Only when it fails'),
    ],
  ),
];

const List<PveField> _backupMore = [
  PveNumber(
    'bwlimit',
    'Speed limit',
    min: 0,
    unit: 'KiB/s',
    hint: 'The storage\'s',
    advanced: true,
  ),
  PveNumber(
    'zstd',
    'Zstandard threads',
    advanced: true,
    hint: '1',
    help: '0 uses half of the cores.',
  ),
  PveNumber('pigz', 'gzip threads', advanced: true),
  PveNumber(
    'ionice',
    'Disk priority',
    min: 0,
    max: 8,
    advanced: true,
    hint: '7',
    help: '0 is the first to be served, 8 the last.',
  ),
  PveNumber(
    'lockwait',
    'Wait for the guest\'s lock',
    min: 0,
    unit: 'minutes',
    hint: '180 minutes',
    advanced: true,
  ),
  PveNumber(
    'stopwait',
    'Wait for the guest to stop',
    min: 0,
    unit: 'minutes',
    hint: '10 minutes',
    advanced: true,
  ),
  PveText(
    'exclude-path',
    'Leave out of containers',
    list: true,
    hint: '/tmp/?*',
    help: 'One path to a line.',
    advanced: true,
  ),
  PveFlag(
    'stdexcludes',
    'Leave out temporary files and logs',
    fallback: true,
    advanced: true,
  ),
  PveChoice(
    'pbs-change-detection-mode',
    'Find changes in containers by',
    unset: 'Reading everything',
    advanced: true,
    help: 'Only with a Proxmox Backup Server.',
    options: [
      PveOption('legacy', 'Reading everything'),
      PveOption('data', 'Reading everything, kept apart'),
      PveOption('metadata', 'The dates and sizes of the files'),
    ],
  ),
  PveFlag(
    'fleecing',
    'Fleecing',
    part: 'enabled',
    advanced: true,
    help: 'A fast storage takes the load off the guest while it is copied.',
  ),
  PveChoice(
    'fleecing',
    'Fleecing storage',
    part: 'storage',
    advanced: true,
    source: PveSource('/storage', value: 'storage', detail: 'type'),
    when: PveWhen('fleecing.enabled', ['1']),
  ),
  PveNumber(
    'performance',
    'Workers',
    part: 'max-workers',
    min: 1,
    max: 256,
    hint: '16',
    advanced: true,
  ),
  PveNumber(
    'performance',
    'Backup server entries in memory',
    part: 'pbs-entries-max',
    min: 1,
    advanced: true,
  ),
];

/// A backup of one guest, now.
final pveBackUpNow = PveCommand(
  label: 'Back up now',
  path: '/nodes/{node}/vzdump',
  body: const {'vmid': '{vmid}'},
  need: const PveNeed(['/vms/{vmid}'], ['VM.Backup']),
  follow: PveFollow.page,
  submit: 'Back up',
  form: PveForm(
    sections: [
      const PveSection('Backup', [
        ..._backupHow,
        PveFlag(
          'protected',
          'Protect it',
          help: 'It cannot be deleted, by hand or to make room.',
        ),
      ]),
      PveSection('What to keep', [
        const PveFlag(
          'remove',
          'Delete the older ones',
          initial: '0',
          fallback: true,
          help: 'Down to what the storage or the lines below keep.',
        ),
        for (final field in pvePruneFields()) field,
      ]),
      const PveSection('Details', _backupMore),
    ],
  ),
);

final pveBackupJobs = PveCollection(
  title: 'Backup jobs',
  noun: 'backup job',
  path: '/cluster/backup',
  idKey: 'id',
  name: (row) =>
      stringOrNull(row['comment']) ??
      (pveOn(row['all'])
          ? 'Every guest'
          : row['pool'] != null
          ? 'Pool ${row['pool']}'
          : 'Guests ${'${row['vmid'] ?? ''}'.replaceAll(',', ', ')}'),
  detail: (row) => [
    stringOrNull(row['schedule']),
    if (stringOrNull(row['storage']) case final storage?) 'To $storage',
    stringOrNull(row['node']),
  ],
  tone: (row) => '${row['enabled']}' == '0' ? StatusTone.neutral : null,
  stateWord: (row) => '${row['enabled']}' == '0' ? 'Off' : null,
  need: const PveNeed(['/'], ['Sys.Modify']),
  adapt: (row) => {
    ...row,
    ':what': pveOn(row['all'])
        ? 'all'
        : row['pool'] != null
        ? 'pool'
        : 'some',
  },
  empty: 'No backup runs on its own.',
  deleteWarning: 'The backups it made stay.',
  form: PveForm(
    compose: _backupJobGuests,
    sections: [
      const PveSection('What and when', [
        PveChoice(
          ':what',
          'Back up',
          initial: 'some',
          options: [
            PveOption('all', 'Every guest'),
            PveOption('some', 'Picked guests'),
            PveOption('pool', 'A pool'),
          ],
        ),
        PveChoice(
          'vmid',
          'Guests',
          required: true,
          source: pveGuestIds,
          multiple: true,
          when: PveWhen(':what', ['some']),
        ),
        PveChoice(
          'exclude',
          'Except',
          source: pveGuestIds,
          multiple: true,
          unset: 'None',
          when: PveWhen(':what', ['all']),
        ),
        PveChoice(
          'pool',
          'Pool',
          required: true,
          source: pvePools,
          when: PveWhen(':what', ['pool']),
        ),
        PveChoice(
          'schedule',
          'Schedule',
          required: true,
          options: pveSchedules,
          open: true,
          help: pveScheduleHelp,
        ),
        PveFlag(
          'repeat-missed',
          'Make up for a missed one',
          help: 'As soon as the node is up again.',
        ),
        PveFlag('enabled', 'Enabled', fallback: true, initial: '1'),
        PveChoice('node', 'Only on node', source: pveNodes, unset: 'Any node'),
        PveText('comment', 'Comment'),
      ]),
      const PveSection('How', _backupHow),
      PveSection('What to keep', [
        ...pvePruneFields(),
        const PveFlag('protected', 'Protect them', advanced: true),
      ]),
      const PveSection('Details', _backupMore),
    ],
  ),
);

/// The three ways to say which guests exclude each other, and Proxmox wants
/// the other two gone.
Map<String, Object?> _backupJobGuests(
  Map<String, Object?> body,
  PveValues values, {
  required bool creating,
}) {
  final what = values[':what'];
  final out = {...body};
  final gone = <String>{
    ...'${body['delete'] ?? ''}'.split(',').where((key) => key.isNotEmpty),
  };
  void drop(String key) {
    out.remove(key);
    gone.add(key);
  }

  switch (what) {
    case 'all':
      out['all'] = 1;
      drop('vmid');
      drop('pool');
    case 'pool':
      out['all'] = 0;
      drop('vmid');
      drop('exclude');
    case 'some':
      out['all'] = 0;
      drop('pool');
      drop('exclude');
  }
  out.remove('delete');
  if (gone.isNotEmpty && !creating) out['delete'] = gone.join(',');
  return out;
}
