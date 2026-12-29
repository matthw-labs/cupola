/// The datacenter: its options, high availability, replication, resource
/// mappings, metric servers, ACME, notifications, CPU models and multipath.
library;

import 'dart:convert';

import 'package:cupola/core/status/media_status.dart' show StatusTone;
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/features/proxmox/domain/pve_access.dart';
import 'package:cupola/features/proxmox/domain/pve_collection.dart';
import 'package:cupola/features/proxmox/domain/pve_form.dart';
import 'package:cupola/features/proxmox/domain/pve_property.dart';
import 'package:cupola/features/proxmox/domain/pve_version.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_sources.dart';

const _root = PveNeed(['/'], ['Sys.Modify']);
const _ha = PveNeed(['/'], ['Sys.Console']);

StatusTone? _offTone(PveRow row) =>
    pveOn(row['disable']) ? StatusTone.neutral : null;
String? _offWord(PveRow row) => pveOn(row['disable']) ? 'Off' : null;

const _disable = PveFlag('disable', 'On', inverted: true);

// ─── Options ────────────────────────────────────────────────────────────────

const _when = [PveOption('always', 'Always'), PveOption('never', 'Never')];

const pveClusterOptions = PveSettings(
  title: 'Datacenter options',
  path: '/cluster/options',
  need: _root,
  adapt: _clusterOptionsRow,
  form: PveForm(
    sections: [
      PveSection('General', [
        PveText('description', 'Notes', kind: PveTextKind.notes),
        PveChoice(
          'keyboard',
          'Console keyboard',
          options: pveKeyboards,
          unset: 'Default',
        ),
        PveChoice(
          'language',
          'Web page language',
          unset: 'The browser\'s',
          options: _languages,
        ),
        PveChoice(
          'console',
          'Web page console',
          unset: 'Automatic',
          options: [
            PveOption('html5', 'noVNC'),
            PveOption('xtermjs', 'xterm.js'),
            PveOption('vv', 'SPICE'),
            PveOption('applet', 'Java applet'),
          ],
        ),
        PveText(
          'http_proxy',
          'HTTP proxy',
          kind: PveTextKind.address,
          hint: 'http://10.0.0.2:3128',
          help: 'For updates and downloads.',
        ),
        PveText('email_from', 'Email sender', kind: PveTextKind.email),
        PveText(
          'mac_prefix',
          'MAC address prefix',
          hint: 'BC:24:11',
          help: 'How the addresses of new network cards start.',
        ),
        PveNumber(
          'max_workers',
          'Bulk commands at once, at most',
          min: 1,
          hint: 'As many as there are CPUs',
        ),
        PveText(
          'consent-text',
          'Text before signing in',
          kind: PveTextKind.notes,
        ),
      ]),
      PveSection('Location', [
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
      PveSection('Guests', [
        PveNumber(
          'next-id',
          'First free ID from',
          part: 'lower',
          min: 100,
          max: 999999999,
          hint: '100',
        ),
        PveNumber(
          'next-id',
          'Up to',
          part: 'upper',
          min: 100,
          max: 1000000000,
          hint: '1000000',
        ),
        PveFlag('next-id', 'Never give an ID twice', part: 'unique'),
        PveFlag('next-id', 'Hold the range for everybody', part: 'enforce'),
        PveChoice(
          'migration',
          'Migration traffic',
          part: 'type',
          fallback: 'secure',
          options: [
            PveOption('secure', 'Encrypted, over SSH'),
            PveOption('insecure', 'In clear'),
          ],
          consequence:
              'In clear, the memory of a guest crosses the network as it is. '
              'Only on a network nobody else is on.',
        ),
        PveText(
          'migration',
          'Migration network',
          part: 'network',
          kind: PveTextKind.address,
          hint: '10.0.0.0/24',
          unsetWords: 'The cluster\'s',
        ),
        PveChoice(
          'replication',
          'Replication traffic',
          part: 'type',
          fallback: 'secure',
          options: [
            PveOption('secure', 'Encrypted, over SSH'),
            PveOption('insecure', 'In clear'),
          ],
        ),
        PveText(
          'replication',
          'Replication network',
          part: 'network',
          kind: PveTextKind.address,
          unsetWords: 'The cluster\'s',
        ),
      ]),
      PveSection('Speed limits', [
        PveNumber(
          'bwlimit',
          'Everything else',
          part: 'default',
          min: 0,
          unit: 'KiB/s',
          hint: 'No limit',
        ),
        PveNumber(
          'bwlimit',
          'Restoring a backup',
          part: 'restore',
          min: 0,
          unit: 'KiB/s',
          hint: 'No limit',
        ),
        PveNumber(
          'bwlimit',
          'Migrating',
          part: 'migration',
          min: 0,
          unit: 'KiB/s',
          hint: 'No limit',
        ),
        PveNumber(
          'bwlimit',
          'Cloning',
          part: 'clone',
          min: 0,
          unit: 'KiB/s',
          hint: 'No limit',
        ),
        PveNumber(
          'bwlimit',
          'Moving a disk',
          part: 'move',
          min: 0,
          unit: 'KiB/s',
          hint: 'No limit',
        ),
      ]),
      PveSection('High availability', [
        PveChoice(
          'ha',
          'When a node shuts down',
          part: 'shutdown_policy',
          fallback: 'conditional',
          options: [
            PveOption('conditional', 'Move on shutdown, wait on reboot'),
            PveOption('migrate', 'Move the guests first'),
            PveOption('failover', 'Start them elsewhere'),
            PveOption('freeze', 'Leave them there'),
          ],
        ),
        PveChoice(
          'crs',
          'How a node is chosen',
          part: 'ha',
          fallback: 'basic',
          options: [
            PveOption('basic', 'By the number of guests'),
            PveOption('static', 'By their configured CPU and memory'),
            PveOption('dynamic', 'By what they use'),
          ],
        ),
        PveFlag(
          'crs',
          'Choose again when a guest starts',
          part: 'ha-rebalance-on-start',
        ),
        PveFlag(
          'crs',
          'Balance the nodes on its own',
          part: 'ha-auto-rebalance',
        ),
        PveNumber(
          'crs',
          'Balance when the difference passes',
          part: 'ha-auto-rebalance-threshold',
          decimal: true,
          min: 0,
          when: PveWhen('crs.ha-auto-rebalance', ['1']),
        ),
        PveNumber(
          'crs',
          'Margin',
          part: 'ha-auto-rebalance-margin',
          decimal: true,
          min: 0,
          when: PveWhen('crs.ha-auto-rebalance', ['1']),
        ),
        PveNumber(
          'crs',
          'Rounds it has to last',
          part: 'ha-auto-rebalance-hold-duration',
          min: 0,
          when: PveWhen('crs.ha-auto-rebalance', ['1']),
        ),
        PveChoice(
          'crs',
          'Method',
          part: 'ha-auto-rebalance-method',
          when: PveWhen('crs.ha-auto-rebalance', ['1']),
          options: [
            PveOption('bruteforce', 'Try every move'),
            PveOption('topsis', 'TOPSIS'),
          ],
        ),
        PveChoice(
          'fencing',
          'Fencing',
          fallback: 'watchdog',
          options: [
            PveOption('watchdog', 'Watchdog'),
            PveOption('hardware', 'Hardware'),
            PveOption('both', 'Both'),
          ],
        ),
      ]),
      PveSection('Tags', [
        PveText(
          'registered-tags',
          'Reserved tags',
          hint: 'prod;critical',
          help: 'Only an administrator can give these.',
        ),
        PveChoice(
          'user-tag-access',
          'Tags a user can give',
          part: 'user-allow',
          fallback: 'free',
          options: [
            PveOption('free', 'Any'),
            PveOption('existing', 'The ones in use'),
            PveOption('list', 'The ones listed'),
            PveOption('none', 'None'),
          ],
        ),
        PveText(
          'user-tag-access',
          'Listed tags',
          part: 'user-allow-list',
          when: PveWhen('user-tag-access.user-allow', ['list']),
        ),
        PveChoice(
          'tag-style',
          'Shape on the web page',
          part: 'shape',
          fallback: 'circle',
          options: [
            PveOption('full', 'With the name'),
            PveOption('circle', 'A dot'),
            PveOption('dense', 'A small bar'),
            PveOption('none', 'Hidden'),
          ],
        ),
        PveChoice(
          'tag-style',
          'Order',
          part: 'ordering',
          fallback: 'alphabetical',
          options: [
            PveOption('alphabetical', 'By name'),
            PveOption('config', 'As written'),
          ],
        ),
        PveFlag('tag-style', 'Mind capitals', part: 'case-sensitive'),
        PveText(
          'tag-style',
          'Colors',
          part: 'color-map',
          hint: 'prod:ff0000;lab:00aa00',
        ),
      ]),
      PveSection('Email about', [
        PveChoice(
          'notify',
          'Fencing',
          part: 'fencing',
          options: _when,
          fallback: 'always',
        ),
        PveChoice(
          'notify',
          'Failed replication',
          part: 'replication',
          options: _when,
          fallback: 'always',
        ),
        PveChoice(
          'notify',
          'Updates',
          part: 'package-updates',
          fallback: 'auto',
          options: [
            PveOption('auto', 'When there are new ones'),
            PveOption('always', 'Always'),
            PveOption('never', 'Never'),
          ],
        ),
      ], note: 'Notifications, in the datacenter, decide where they go.'),
      PveSection('API tokens', [
        PveFlag(
          'token-policy',
          'They have to expire',
          part: 'require-expiry',
          help: 'New tokens only.',
        ),
        PveNumber(
          'token-policy',
          'Longest life',
          part: 'max-lifetime',
          min: 0,
          unit: 'days',
        ),
        PveFlag(
          'token-policy',
          'Give new ones the longest life',
          part: 'default-to-max-lifetime',
        ),
        PveFlag(
          'token-policy',
          'They need their own privileges',
          part: 'require-privilege-separation',
        ),
        PveFlag(
          'token-policy',
          'Their expiry cannot be moved on',
          part: 'disallow-expiry-extension',
        ),
        PveFlag(
          'token-policy',
          'Except with a new secret',
          part: 'allow-extension-on-regenerate',
        ),
      ]),
      PveSection('Two-factor sign-in', [
        PveText('webauthn', 'WebAuthn name', part: 'rp'),
        PveText(
          'webauthn',
          'WebAuthn origin',
          part: 'origin',
          hint: 'https://pve.example.com:8006',
          consequence:
              'Changing WebAuthn can stop the security keys already added.',
        ),
        PveText('webauthn', 'WebAuthn ID', part: 'id', hint: 'example.com'),
        PveFlag(
          'webauthn',
          'WebAuthn on subdomains',
          part: 'allow-subdomains',
          fallback: true,
        ),
        PveText('u2f', 'U2F app ID', part: 'appid', advanced: true),
        PveText('u2f', 'U2F origin', part: 'origin', advanced: true),
      ]),
    ],
  ),
);

/// Two options come back as lists and go as one text.
PveRow _clusterOptionsRow(PveRow row) => {
  ...row,
  if (row['registered-tags'] case final List<dynamic> tags)
    'registered-tags': tags.join(';'),
  if (mapOrNull(row['user-tag-access']) case final access?)
    'user-tag-access': {
      ...access,
      if (access['user-allow-list'] case final List<dynamic> tags)
        'user-allow-list': tags.join(';'),
    },
};

const _languages = [
  PveOption('ar', 'Arabic'),
  PveOption('ca', 'Catalan'),
  PveOption('da', 'Danish'),
  PveOption('de', 'German'),
  PveOption('en', 'English'),
  PveOption('es', 'Spanish'),
  PveOption('eu', 'Basque'),
  PveOption('fa', 'Persian'),
  PveOption('fr', 'French'),
  PveOption('he', 'Hebrew'),
  PveOption('hr', 'Croatian'),
  PveOption('it', 'Italian'),
  PveOption('ja', 'Japanese'),
  PveOption('ka', 'Georgian'),
  PveOption('kr', 'Korean'),
  PveOption('nb', 'Norwegian (Bokmål)'),
  PveOption('nl', 'Dutch'),
  PveOption('nn', 'Norwegian (Nynorsk)'),
  PveOption('pl', 'Polish'),
  PveOption('pt_BR', 'Brazilian Portuguese'),
  PveOption('ru', 'Russian'),
  PveOption('sl', 'Slovenian'),
  PveOption('sv', 'Swedish'),
  PveOption('tr', 'Turkish'),
  PveOption('ukr', 'Ukrainian'),
  PveOption('zh_CN', 'Chinese (simplified)'),
  PveOption('zh_TW', 'Chinese (traditional)'),
];

// ─── High availability ──────────────────────────────────────────────────────

const pveHaGuests = PveSource(
  '/cluster/ha/resources',
  value: 'sid',
  detail: 'state',
);

final pveHaResources = PveCollection(
  title: 'HA guests',
  noun: 'HA guest',
  about: 'The guests Proxmox keeps running, on another node if it has to.',
  path: '/cluster/ha/resources',
  idKey: 'sid',
  name: (row) => pveHaName('${row['sid']}'),
  detail: (row) => [
    _haStates[row['state']] ?? stringOrNull(row['state']),
    stringOrNull(row['comment']),
  ],
  need: _ha,
  empty: 'No guest is kept by high availability.',
  deleteWarning: 'The guest stays; nothing keeps it running any more.',
  deleteOptions: const [
    PveConfirmSwitch(
      'purge',
      'Take it out of the rules too',
      on: true,
      assumed: true,
      since: PveVersion(9, 1),
    ),
  ],
  commands: const [
    PveCommand(
      label: 'Migrate',
      path: '/cluster/ha/resources/{sid}/migrate',
      need: _ha,
      done: 'Migration requested',
      form: PveForm(
        sections: [
          PveSection('Migrate', [
            PveChoice('node', 'To node', required: true, source: pveNodes),
            PveFlag('skip-config-check', 'Skip the checks', advanced: true),
            PveFlag(
              'with-conntrack-state',
              'Keep its connections open',
              types: ['vm'],
              advanced: true,
            ),
          ]),
        ],
      ),
    ),
    PveCommand(
      label: 'Relocate',
      path: '/cluster/ha/resources/{sid}/relocate',
      need: _ha,
      care: PveCare.ask,
      warning: 'It stops here and starts on the other node.',
      done: 'Relocation requested',
      form: PveForm(
        sections: [
          PveSection('Relocate', [
            PveChoice('node', 'To node', required: true, source: pveNodes),
          ]),
        ],
      ),
    ),
  ],
  form: const PveForm(
    sections: [
      PveSection('Guest', [
        PveChoice(
          'sid',
          'Guest',
          required: true,
          on: PveOn.create,
          // Proxmox takes a bare ID and finds out by itself what it is.
          source: pveGuestIds,
        ),
        PveChoice(
          'state',
          'Keep it',
          initial: 'started',
          fallback: 'started',
          options: [
            PveOption('started', 'Running'),
            PveOption('stopped', 'Stopped, and moved if its node fails'),
            PveOption('disabled', 'Stopped, and left where it is'),
            PveOption('ignored', 'As it is: HA leaves it alone'),
          ],
        ),
        PveNumber(
          'max_restart',
          'Restarts on the same node',
          min: 0,
          hint: '1',
        ),
        PveNumber('max_relocate', 'Moves to another node', min: 0, hint: '1'),
        PveFlag('failback', 'Go back to its best node', fallback: true),
        PveFlag('auto-rebalance', 'Take part in balancing', fallback: true),
        PveChoice(
          'group',
          'Group',
          advanced: true,
          unset: 'None',
          help: 'Proxmox VE 8 only. From 9 on, rules replace groups.',
          source: PveSource('/cluster/ha/groups', value: 'group'),
        ),
        PveText('comment', 'Comment'),
      ]),
    ],
  ),
);

const _haStates = {
  'started': 'Keep running',
  'enabled': 'Keep running',
  'stopped': 'Keep stopped',
  'disabled': 'Off',
  'ignored': 'Left alone',
};

/// `VM 100` for `vm:100`.
String pveHaName(String sid) => switch (sid.split(':')) {
  ['vm', final id] => 'VM $id',
  ['ct', final id] => 'CT $id',
  _ => sid,
};

final pveHaRules = PveCollection(
  title: 'HA rules',
  noun: 'HA rule',
  about: 'Which nodes the guests may be on, and which guests stay together.',
  path: '/cluster/ha/rules',
  idKey: 'rule',
  name: (row) => '${row['rule']}',
  detail: (row) => [
    switch ((row['type'], row['affinity'])) {
      ('node-affinity', 'negative') => 'Away from ${row['nodes']}',
      ('node-affinity', _) => 'On ${row['nodes']}',
      (_, 'negative') => 'On different nodes',
      _ => 'On the same node',
    },
    (stringOrNull(row['resources']) ?? '')
        .split(',')
        .map((sid) => pveHaName(sid.trim()))
        .join(', '),
    stringOrNull(row['comment']),
  ],
  tone: _offTone,
  stateWord: _offWord,
  need: _ha,
  empty: 'No rules.',
  form: const PveForm(
    always: ['type'],
    types: [
      PveType('node-affinity', 'Guests and nodes'),
      PveType('resource-affinity', 'Guests among themselves'),
    ],
    sections: [
      PveSection('Rule', [
        PveText('rule', 'Name', required: true, on: PveOn.create),
        _disable,
        PveChoice(
          'resources',
          'Guests',
          required: true,
          source: pveHaGuests,
          multiple: true,
        ),
        PveText(
          'nodes',
          'Nodes',
          required: true,
          types: ['node-affinity'],
          hint: 'pve1:2,pve2:1',
          help: 'After a colon its priority: the highest one is used first.',
        ),
        PveChoice(
          'affinity',
          'Where',
          types: ['node-affinity'],
          fallback: 'positive',
          options: [
            PveOption('positive', 'On these nodes'),
            PveOption('negative', 'Away from these nodes'),
          ],
        ),
        PveChoice(
          'affinity',
          'Together',
          required: true,
          types: ['resource-affinity'],
          initial: 'positive',
          options: [
            PveOption('positive', 'On the same node'),
            PveOption('negative', 'On different nodes'),
          ],
        ),
        PveFlag(
          'strict',
          'Never anywhere else',
          types: ['node-affinity'],
          consequence:
              'Never anywhere else: with none of these nodes up, the guests '
              'stop.',
        ),
        PveText('comment', 'Comment'),
      ]),
    ],
  ),
);

/// Proxmox VE 8 has groups where 9 has rules.
final pveHaGroups = PveCollection(
  title: 'HA groups',
  noun: 'HA group',
  about: 'Which nodes the guests may be on. Proxmox VE 9 has rules instead.',
  until: 8,
  path: '/cluster/ha/groups',
  idKey: 'group',
  name: (row) => '${row['group']}',
  detail: (row) => [stringOrNull(row['nodes']), stringOrNull(row['comment'])],
  need: _ha,
  empty: 'No groups.',
  form: const PveForm(
    sections: [
      PveSection('Group', [
        PveText('group', 'Name', required: true, on: PveOn.create),
        PveText(
          'nodes',
          'Nodes',
          required: true,
          hint: 'pve1:2,pve2:1',
          help: 'After a colon its priority: the highest one is used first.',
        ),
        PveFlag('restricted', 'Never anywhere else'),
        PveFlag('nofailback', 'Go back to the best node', inverted: true),
        PveText('comment', 'Comment'),
      ]),
    ],
  ),
);

const pveHaCommands = [
  PveCommand(
    label: 'Disarm HA',
    path: '/cluster/ha/status/disarm-ha',
    need: _ha,
    care: PveCare.ask,
    warning:
        'Nothing restarts or moves the guests until HA is armed again. For '
        'work on the network of the cluster.',
    done: 'HA is being disarmed',
    form: PveForm(
      sections: [
        PveSection('Meanwhile', [
          PveChoice(
            'resource-mode',
            'The guests',
            required: true,
            initial: 'freeze',
            options: [
              PveOption('freeze', 'Stay as they are, and cannot be commanded'),
              PveOption('ignore', 'Are free, as if HA was not there'),
            ],
          ),
        ]),
      ],
    ),
  ),
  PveCommand(
    label: 'Arm HA',
    path: '/cluster/ha/status/arm-ha',
    need: _ha,
    done: 'HA is being armed',
  ),
];

// ─── Replication ────────────────────────────────────────────────────────────

final pveReplicationJobs = PveCollection(
  title: 'Replication',
  noun: 'replication job',
  about:
      'Copies the disks of a guest to another node on a schedule. The disks '
      'have to be on ZFS.',
  path: '/cluster/replication',
  idKey: 'id',
  name: (row) => 'Guest ${row['guest']} to ${row['target']}',
  detail: (row) => [
    stringOrNull(row['schedule']) ?? '*/15',
    stringOrNull(row['comment']),
  ],
  tone: _offTone,
  stateWord: _offWord,
  need: const PveNeed(['/vms/{guest}', '/vms'], ['VM.Replicate']),
  empty: 'No replication.',
  deleteWarning:
      'The copy on the other node is deleted too, unless you keep it.',
  deleteOptions: const [
    PveConfirmSwitch('keep', 'Keep the copy on the other node'),
    PveConfirmSwitch(
      'force',
      'Forget the job without cleaning up',
      detail: 'For a node that is gone for good.',
    ),
  ],
  form: const PveForm(
    types: [PveType('local', 'Local')],
    compose: _replicationId,
    sections: [
      PveSection('Job', [
        PveChoice(
          ':guest',
          'Guest',
          required: true,
          on: PveOn.create,
          source: pveGuestIds,
        ),
        PveNumber(
          ':number',
          'Job number',
          on: PveOn.create,
          initial: '0',
          min: 0,
          max: 9,
          help: 'A guest with a copy on two nodes has two jobs, 0 and 1.',
        ),
        PveChoice(
          'target',
          'To node',
          required: true,
          on: PveOn.create,
          source: pveNodes,
        ),
        PveChoice(
          'schedule',
          'Schedule',
          options: pveSchedules,
          open: true,
          fallback: '*/15',
          help: pveScheduleHelp,
        ),
        PveNumber(
          'rate',
          'Speed at most',
          min: 1,
          decimal: true,
          unit: 'MB/s',
          hint: 'No limit',
        ),
        _disable,
        PveFlag(
          'skip-freeze-fs',
          'Do not pause its file systems',
          advanced: true,
        ),
        PveText('comment', 'Comment'),
      ]),
    ],
  ),
);

Map<String, Object?> _replicationId(
  Map<String, Object?> body,
  PveValues values, {
  required bool creating,
}) => values[':guest'] == null
    ? body
    : {...body, 'id': '${values[':guest']}-${values[':number'] ?? '0'}'};

// ─── Resource mappings ──────────────────────────────────────────────────────

const _mapping = PveNeed(['/mapping'], ['Mapping.Modify']);

PveCollection _mappingOf({
  required String kind,
  required String title,
  required String noun,
  required String about,
  required String hint,
  required String help,
  List<PveField> more = const [],
}) => PveCollection(
  title: title,
  noun: noun,
  about: about,
  path: '/cluster/mapping/$kind',
  idKey: 'id',
  name: (row) => '${row['id']}',
  detail: (row) => [
    (row['map'] as List<dynamic>? ?? const [])
        .map((entry) => pvePropertyParts('map', '$entry')['node'])
        .nonNulls
        .toSet()
        .join(', '),
    stringOrNull(row['description']),
  ],
  need: _mapping,
  empty: 'None.',
  deleteWarning: 'A guest that uses it will not start.',
  form: PveForm(
    sections: [
      PveSection('Mapping', [
        const PveText('id', 'Name', required: true, on: PveOn.create),
        PveText(
          'map',
          'On each node',
          required: true,
          list: true,
          hint: hint,
          help: help,
        ),
        ...more,
        const PveText('description', 'Comment'),
      ]),
    ],
  ),
);

final pvePciMappings = _mappingOf(
  kind: 'pci',
  title: 'PCI devices',
  noun: 'PCI mapping',
  about: 'One name for the same card on every node.',
  hint: 'node=pve,path=0000:01:00.0,id=10de:1c82',
  help: 'One to a line. The node\'s page lists its PCI devices.',
  more: const [
    PveFlag('mdev', 'It splits into mediated devices'),
    PveFlag('live-migration-capable', 'Its guests can move while running'),
  ],
);

final pveUsbMappings = _mappingOf(
  kind: 'usb',
  title: 'USB devices',
  noun: 'USB mapping',
  about: 'One name for the same USB device on every node.',
  hint: 'node=pve,id=1a86:55d4',
  help: 'One to a line. The node\'s page lists its USB devices.',
);

final pveDirMappings = _mappingOf(
  kind: 'dir',
  title: 'Directories',
  noun: 'directory mapping',
  about: 'A folder of the node that VMs can share.',
  hint: 'node=pve,path=/srv/share',
  help: 'One to a line.',
);

// ─── Metric servers ─────────────────────────────────────────────────────────

final pveMetricServers = PveCollection(
  title: 'Metric servers',
  noun: 'metric server',
  about: 'Where Proxmox sends its figures, such as Graphite or InfluxDB.',
  path: '/cluster/metrics/server',
  idKey: 'id',
  create: '/cluster/metrics/server/{id}',
  name: (row) => '${row['id']}',
  detail: (row) => [
    switch ('${row['type']}') {
      'graphite' => 'Graphite',
      'influxdb' => 'InfluxDB',
      'opentelemetry' => 'OpenTelemetry',
      final other => other,
    },
    '${row['server']}:${row['port']}',
  ],
  tone: _offTone,
  stateWord: _offWord,
  need: _root,
  empty: 'None.',
  form: const PveForm(
    always: ['server', 'port'],
    types: [
      PveType('influxdb', 'InfluxDB'),
      PveType('graphite', 'Graphite'),
      PveType('opentelemetry', 'OpenTelemetry'),
    ],
    sections: [
      PveSection('Server', [
        PveText('id', 'Name', required: true, on: PveOn.create),
        _disable,
        PveText('server', 'Address', required: true, kind: PveTextKind.address),
        PveNumber('port', 'Port', required: true, min: 1, max: 65536),
        PveChoice(
          'proto',
          'Protocol',
          types: ['graphite'],
          fallback: 'udp',
          options: [PveOption('udp', 'UDP'), PveOption('tcp', 'TCP')],
        ),
        PveText('path', 'Path', types: ['graphite'], hint: 'proxmox'),
        PveNumber(
          'timeout',
          'Give up after',
          types: ['graphite', 'influxdb'],
          min: 0,
          unit: 'seconds',
          hint: '1',
        ),
        PveNumber(
          'mtu',
          'MTU',
          types: ['graphite', 'influxdb'],
          min: 512,
          max: 65536,
          hint: '1500',
        ),
        PveChoice(
          'influxdbproto',
          'Protocol',
          types: ['influxdb'],
          fallback: 'udp',
          options: [
            PveOption('udp', 'UDP'),
            PveOption('http', 'HTTP'),
            PveOption('https', 'HTTPS'),
          ],
        ),
        PveText('organization', 'Organization', types: ['influxdb']),
        PveText('bucket', 'Bucket', types: ['influxdb'], hint: 'proxmox'),
        PveText(
          'token',
          'Token',
          types: ['influxdb'],
          kind: PveTextKind.secret,
        ),
        PveText('api-path-prefix', 'Path prefix', types: ['influxdb']),
        PveNumber(
          'max-body-size',
          'Largest request',
          types: ['influxdb'],
          min: 1,
          unit: 'bytes',
          advanced: true,
        ),
        PveFlag(
          'verify-certificate',
          'Check its certificate',
          types: ['influxdb'],
          fallback: true,
        ),
        PveChoice(
          'otel-protocol',
          'Protocol',
          types: ['opentelemetry'],
          fallback: 'https',
          options: [PveOption('http', 'HTTP'), PveOption('https', 'HTTPS')],
        ),
        PveText(
          'otel-path',
          'Path',
          types: ['opentelemetry'],
          hint: '/v1/metrics',
        ),
        PveFlag(
          'otel-verify-ssl',
          'Check its certificate',
          types: ['opentelemetry'],
          fallback: true,
        ),
        PveNumber(
          'otel-timeout',
          'Give up after',
          types: ['opentelemetry'],
          min: 1,
          max: 10,
          unit: 'seconds',
        ),
        PveChoice(
          'otel-compression',
          'Compression',
          types: ['opentelemetry'],
          fallback: 'gzip',
          options: [PveOption('gzip', 'gzip'), PveOption('none', 'None')],
        ),
        PveText(
          'otel-headers',
          'Headers',
          types: ['opentelemetry'],
          advanced: true,
          help: 'JSON, in base64.',
        ),
        PveText(
          'otel-resource-attributes',
          'Resource attributes',
          types: ['opentelemetry'],
          advanced: true,
          help: 'JSON, in base64.',
        ),
        PveNumber(
          'otel-max-body-size',
          'Largest request',
          types: ['opentelemetry'],
          min: 1024,
          unit: 'bytes',
          advanced: true,
        ),
      ]),
    ],
  ),
);

// ─── ACME ───────────────────────────────────────────────────────────────────

/// The accounts, by name. Proxmox gives the rest of one, and lets it be made
/// or closed, to `root@pam` alone, never to a token ([kPveRootOnly]).
final pveAcmeAccounts = PveCollection(
  title: 'ACME accounts',
  noun: 'ACME account',
  about:
      'Who asks for the certificates, at Let\'s Encrypt or elsewhere. Proxmox '
      'lets only root@pam add one, so Cupola gives you the command.',
  path: '/cluster/acme/account',
  idKey: 'name',
  name: (row) => '${row['name']}',
  canCreate: false,
  canEdit: false,
  canDelete: false,
  empty: 'No account.',
);

final pveAcmePlugins = PveCollection(
  title: 'ACME challenges',
  noun: 'ACME plugin',
  about: 'How the authority is shown that a name is yours.',
  path: '/cluster/acme/plugins',
  idKey: 'plugin',
  name: (row) => '${row['plugin']}',
  detail: (row) => [
    row['type'] == 'standalone' ? 'Over port 80' : 'DNS',
    stringOrNull(row['api']),
  ],
  tone: _offTone,
  stateWord: _offWord,
  need: _root,
  form: const PveForm(
    compose: _acmeData,
    types: [PveType('dns', 'DNS'), PveType('standalone', 'Over port 80')],
    sections: [
      PveSection('Challenge', [
        PveText('id', 'Name', required: true, on: PveOn.create),
        _disable,
        PveChoice(
          'api',
          'DNS provider',
          types: ['dns'],
          source: PveSource(
            '/cluster/acme/challenge-schema',
            value: 'id',
            label: 'name',
          ),
        ),
        PveText(
          'data',
          'Credentials',
          types: ['dns'],
          kind: PveTextKind.block,
          hint: 'CF_Token=…',
          help: 'NAME=value, one to a line, as acme.sh asks for them.',
        ),
        PveNumber(
          'validation-delay',
          'Wait for the DNS',
          types: ['dns'],
          min: 0,
          max: 172800,
          unit: 'seconds',
          hint: '30',
        ),
        _nodesField,
      ]),
    ],
  ),
);

const _nodesField = PveChoice(
  'nodes',
  'Nodes',
  source: pveNodes,
  multiple: true,
  unset: 'All of them',
);

Map<String, Object?> _acmeData(
  Map<String, Object?> body,
  PveValues values, {
  required bool creating,
}) => switch (body['data']) {
  final String data => {...body, 'data': base64.encode(utf8.encode(data))},
  _ => body,
};

// ─── Notifications ──────────────────────────────────────────────────────────

const _notifications = PveNeed(['/mapping/notifications'], ['Mapping.Modify']);

/// The four kinds of target, each a list of its own on the server.
const pveTargetKinds = {
  'gotify': 'Gotify',
  'smtp': 'SMTP',
  'sendmail': 'Sendmail',
  'webhook': 'Webhook',
};

String? _origin(PveRow row) => switch (row['origin']) {
  'builtin' => 'Built in',
  'modified-builtin' => 'Built in, changed',
  _ => null,
};

/// The targets, whatever their kind. The path of one goes through its kind.
final pveNotificationTargets = PveCollection(
  title: 'Notification targets',
  noun: 'target',
  about: 'Where Proxmox says what happened.',
  path: '/cluster/notifications/targets',
  idKey: 'name',
  item: '/cluster/notifications/endpoints/{type}/{name}',
  create: '/cluster/notifications/endpoints/{type}',
  name: (row) => '${row['name']}',
  detail: (row) => [
    pveTargetKinds[row['type']] ?? stringOrNull(row['type']),
    stringOrNull(row['comment']),
    _origin(row),
  ],
  tone: _offTone,
  stateWord: _offWord,
  need: _notifications,
  adapt: _webhookRow,
  deleteWarning: 'A built-in one goes back to how it came.',
  commands: const [
    PveCommand(
      label: 'Send test',
      path: '/cluster/notifications/targets/{name}/test',
      need: _notifications,
      done: 'Test sent',
    ),
  ],
  form: const PveForm(
    clear: PveClear.namedInList,
    compose: _webhookBody,
    sendsType: false,
    types: [
      PveType('gotify', 'Gotify'),
      PveType('smtp', 'SMTP', 'A mail server'),
      PveType('sendmail', 'Sendmail', 'The node\'s own mail'),
      PveType('webhook', 'Webhook', 'Any web address'),
    ],
    sections: [
      PveSection('Target', [
        PveText('name', 'Name', required: true, on: PveOn.create),
        _disable,
        PveText(
          'server',
          'Server',
          required: true,
          kind: PveTextKind.address,
          types: ['gotify', 'smtp'],
        ),
        PveText(
          'token',
          'Token',
          required: true,
          on: PveOn.create,
          kind: PveTextKind.secret,
          types: ['gotify'],
        ),
        PveText(
          'token',
          'New token',
          on: PveOn.edit,
          kind: PveTextKind.secret,
          types: ['gotify'],
        ),
        PveChoice(
          'mode',
          'Encryption',
          types: ['smtp'],
          fallback: 'tls',
          options: [
            PveOption('tls', 'TLS'),
            PveOption('starttls', 'STARTTLS'),
            PveOption('insecure', 'None'),
          ],
        ),
        PveNumber(
          'port',
          'Port',
          types: ['smtp'],
          min: 1,
          max: 65535,
          hint: 'The usual one',
        ),
        PveText('username', 'User name', types: ['smtp']),
        PveText(
          'password',
          'Password',
          types: ['smtp'],
          kind: PveTextKind.secret,
        ),
        PveText(
          'from-address',
          'From address',
          required: true,
          types: ['smtp'],
          kind: PveTextKind.email,
        ),
        PveText(
          'from-address',
          'From address',
          types: ['sendmail'],
          kind: PveTextKind.email,
          unsetWords: 'The datacenter\'s',
        ),
        PveText('author', 'Sender name', types: ['smtp', 'sendmail']),
        PveText(
          'mailto-user',
          'To users',
          list: true,
          types: ['smtp', 'sendmail'],
          hint: 'root@pam',
          help: 'One to a line, at the address each has in Users.',
        ),
        PveText(
          'mailto',
          'To addresses',
          list: true,
          types: ['smtp', 'sendmail'],
          help: 'One to a line.',
        ),
        PveText(
          'url',
          'Address',
          required: true,
          types: ['webhook'],
          kind: PveTextKind.address,
        ),
        PveChoice(
          'method',
          'Method',
          required: true,
          types: ['webhook'],
          initial: 'post',
          options: [
            PveOption('post', 'POST'),
            PveOption('put', 'PUT'),
            PveOption('get', 'GET'),
          ],
        ),
        PveText(
          'header',
          'Headers',
          list: true,
          types: ['webhook'],
          hint: 'Content-Type: application/json',
          help: 'One to a line.',
        ),
        PveText(
          'body',
          'Body',
          types: ['webhook'],
          kind: PveTextKind.block,
          hint: '{"text": "{{ title }}"}',
        ),
        PveText(
          'secret',
          'Secrets',
          list: true,
          readsBack: false,
          types: ['webhook'],
          hint: 'token=…',
          help:
              'One to a line, used as {{ secrets.token }}. A name on its own '
              'keeps the value it has.',
        ),
        PveText('comment', 'Comment'),
      ]),
    ],
  ),
);

/// Proxmox keeps the text of a webhook in base64, and its headers and secrets
/// as `name=…,value=…`. The form shows them as a person writes them.
PveRow _webhookRow(PveRow row) => {
  ...row,
  if (row['body'] case final String body) 'body': _decoded(body),
  if (row['header'] case final List<dynamic> headers)
    'header': [
      for (final header in headers)
        if (pvePropertyParts('header', '$header') case final parts)
          '${parts['name']}: ${_decoded(parts['value'] ?? '')}',
    ],
  if (row['secret'] case final List<dynamic> secrets)
    'secret': [
      for (final secret in secrets)
        ?pvePropertyParts('secret', '$secret')['name'],
    ],
};

Map<String, Object?> _webhookBody(
  Map<String, Object?> body,
  PveValues values, {
  required bool creating,
}) => {
  ...body,
  if (body['body'] case final String text) 'body': _encoded(text),
  if (body['header'] case final List<String> headers)
    'header': [
      for (final header in headers)
        if (header.split(':') case [final name, ...final rest])
          'name=${name.trim()},value=${_encoded(rest.join(':').trim())}',
    ],
  if (body['secret'] case final List<String> secrets)
    'secret': [
      for (final secret in secrets)
        if (secret.split('=') case [final name, ...final rest])
          rest.isEmpty
              ? 'name=${name.trim()}'
              : 'name=${name.trim()},value=${_encoded(rest.join('='))}',
    ],
};

String _encoded(String text) => base64.encode(utf8.encode(text));

String _decoded(String text) {
  try {
    return utf8.decode(base64.decode(text));
  } on FormatException {
    return text;
  }
}

final pveNotificationMatchers = PveCollection(
  title: 'Notification matchers',
  noun: 'matcher',
  about: 'Which notifications go to which target.',
  path: '/cluster/notifications/matchers',
  idKey: 'name',
  name: (row) => '${row['name']}',
  detail: (row) => [
    if (row['target'] case final List<dynamic> targets)
      'To ${targets.join(', ')}'
    else
      'To nobody',
    stringOrNull(row['comment']),
    _origin(row),
  ],
  tone: _offTone,
  stateWord: _offWord,
  need: _notifications,
  deleteWarning: 'A built-in one goes back to how it came.',
  form: const PveForm(
    clear: PveClear.namedInList,
    sections: [
      PveSection('Matcher', [
        PveText('name', 'Name', required: true, on: PveOn.create),
        _disable,
        PveText(
          'target',
          'Targets',
          list: true,
          hint: 'mail-to-root',
          help: 'One to a line.',
        ),
      ]),
      PveSection('Which ones', [
        PveChoice(
          'mode',
          'Has to match',
          fallback: 'all',
          options: [
            PveOption('all', 'Every line below'),
            PveOption('any', 'Any line below'),
          ],
        ),
        PveFlag('invert-match', 'The ones that do not match'),
        PveText(
          'match-severity',
          'Severity',
          list: true,
          hint: 'error,warning',
          help: 'info, notice, warning, error, unknown.',
        ),
        PveText(
          'match-field',
          'Fields',
          list: true,
          hint: 'exact:type=vzdump',
          help:
              'exact:type=vzdump, or regex:hostname=^pve. Types: vzdump, '
              'replication, package-updates, fencing, system-mail.',
        ),
        PveText('match-calendar', 'Times', list: true, hint: 'mon..fri 8-12'),
        PveText('expression', 'Expression', advanced: true),
        PveText('comment', 'Comment'),
      ]),
    ],
  ),
);

// ─── CPU models ─────────────────────────────────────────────────────────────

final pveCustomCpuModels = PveCollection(
  title: 'CPU models',
  noun: 'CPU model',
  about: 'Your own processors to give to VMs.',
  path: '/cluster/qemu/custom-cpu-models',
  idKey: 'cputype',
  name: (row) => '${row['cputype']}'.replaceFirst('custom-', ''),
  detail: (row) => [
    if (stringOrNull(row['reported-model']) case final model?) 'As $model',
    stringOrNull(row['flags']),
  ],
  need: const PveNeed(['/mapping/cpu'], ['Mapping.Modify']),
  empty: 'None.',
  form: const PveForm(
    sections: [
      PveSection('CPU model', [
        PveText('cputype', 'Name', required: true, on: PveOn.create),
        PveText(
          'reported-model',
          'Based on',
          required: true,
          hint: 'x86-64-v3',
          help: 'A model Proxmox comes with.',
        ),
        PveText(
          'flags',
          'Flags',
          hint: '+aes;-pcid',
          help: 'A plus adds one and a minus takes it away.',
        ),
        PveFlag('hidden', 'Do not say it is a virtual machine'),
        PveText('hv-vendor-id', 'Hyper-V vendor ID', advanced: true),
        PveText('phys-bits', 'Address bits', hint: 'host', advanced: true),
        PveNumber(
          'guest-phys-bits',
          'Address bits the guest uses',
          min: 32,
          max: 64,
          advanced: true,
        ),
        PveNumber(
          'level',
          'CPUID level',
          min: 0,
          max: 4294967295,
          advanced: true,
        ),
      ]),
    ],
  ),
);

// ─── Multipath ──────────────────────────────────────────────────────────────

final pveMultipathEntries = PveCollection(
  title: 'Multipath',
  noun: 'multipath entry',
  plural: 'multipath entries',
  about: 'Disks of a SAN that are reached over more than one path.',
  path: '/cluster/multipath/wwid',
  idKey: 'wwid',
  name: (row) => stringOrNull(row['alias']) ?? '${row['wwid']}',
  detail: (row) => [
    row['alias'] == null ? null : '${row['wwid']}',
    stringOrNull(row['nodes']),
  ],
  need: _root,
  empty: 'None.',
  form: const PveForm(
    sections: [
      PveSection('Disk', [
        PveText('wwid', 'WWID', required: true, on: PveOn.create),
        PveText('alias', 'Alias'),
        _nodesField,
        PveNumber('paths-expected', 'Paths it should have', min: 1),
        PveText('no-path-retry', 'With no path left', hint: 'queue'),
      ]),
    ],
  ),
);

const pveMultipathOverrides = PveSettings(
  title: 'Multipath overrides',
  path: '/cluster/multipath/overrides',
  need: _root,
  about: 'Sections of multipath.conf for your hardware, as written there.',
  form: PveForm(
    clear: PveClear.empty,
    sections: [
      PveSection('multipath.conf', [
        PveText('overrides', 'Sections', kind: PveTextKind.block),
      ]),
    ],
  ),
);
