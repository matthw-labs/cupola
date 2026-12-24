/// Who may do what: users, tokens, groups, roles, permissions and realms.
library;

import 'package:cupola/core/status/media_status.dart' show StatusTone;
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/features/proxmox/domain/pve_access.dart';
import 'package:cupola/features/proxmox/domain/pve_collection.dart';
import 'package:cupola/features/proxmox/domain/pve_form.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_sources.dart';

const _expiry = PveDay('expire', 'Expires');

/// The day of an expiry, or null for one that never comes.
String? _expiresOn(Object? value) {
  final seconds = intOrNull(value) ?? 0;
  if (seconds <= 0) return null;
  final day = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
  final date =
      '${day.year}-${'${day.month}'.padLeft(2, '0')}-'
      '${'${day.day}'.padLeft(2, '0')}';
  return day.isBefore(DateTime.now()) ? 'Expired $date' : 'Expires $date';
}

final pveUserTokens = PveCollection(
  title: 'API tokens',
  noun: 'API token',
  about: 'What signs in without a password. Cupola uses one of these.',
  path: '/access/users/{userid}/token',
  idKey: 'tokenid',
  item: '/access/users/{userid}/token/{tokenid}',
  create: '/access/users/{userid}/token/{tokenid}',
  name: (row) => '${row['tokenid']}',
  detail: (row) => [
    '${row['privsep']}' == '0'
        ? 'Every privilege of the user'
        : 'Its own privileges',
    _expiresOn(row['expire']),
    stringOrNull(row['comment']),
  ],
  need: const PveNeed(['/access/groups'], ['User.Modify']),
  readsItem: false,
  deleteWarning:
      'Whatever signs in with it stops at once. If it is the one Cupola uses, '
      'this connection ends here.',
  empty: 'This user has no API token.',
  form: const PveForm(
    sections: [
      PveSection('Token', [
        PveText(
          'tokenid',
          'Token ID',
          required: true,
          on: PveOn.create,
          hint: 'cupola',
          pattern: r'^[A-Za-z][A-Za-z0-9._-]+$',
          patternWords:
              'Start with a letter; letters, digits, dots, dashes and '
              'underscores',
        ),
        PveFlag(
          'privsep',
          'Its own privileges',
          fallback: true,
          initial: '1',
          help:
              'On, the token can do only what Permissions gives it. Off, it '
              'can do everything the user can.',
          consequence:
              'Without its own privileges the token can do everything its '
              'user can.',
        ),
        _expiry,
        PveText('comment', 'Comment'),
      ]),
    ],
  ),
  commands: const [
    PveCommand(
      label: 'New secret',
      verb: 'PUT',
      path: '/access/users/{userid}/token/{tokenid}',
      body: {'regenerate': true},
      need: PveNeed(['/access/groups'], ['User.Modify']),
      care: PveCare.ask,
      warning:
          'The old secret stops working at once. The new one is shown one '
          'time.',
    ),
  ],
);

final pveUsers = PveCollection(
  title: 'Users',
  noun: 'user',
  path: '/access/users',
  idKey: 'userid',
  name: (row) => '${row['userid']}',
  detail: (row) => [
    joinWords([row['firstname'], row['lastname']]),
    _expiresOn(row['expire']),
    stringOrNull(row['email']),
    stringOrNull(row['comment']),
  ],
  tone: (row) => '${row['enable']}' == '0' ? StatusTone.neutral : null,
  stateWord: (row) => '${row['enable']}' == '0' ? 'Disabled' : null,
  need: const PveNeed(['/access/groups'], ['User.Modify']),
  adapt: (row) => {
    ...row,
    if (row['groups'] case final List<dynamic> groups)
      'groups': groups.join(','),
  },
  deleteWarning: 'Its tokens and permissions go with it.',
  form: const PveForm(
    clear: PveClear.empty,
    sections: [
      PveSection('User', [
        PveText(
          'userid',
          'User name',
          required: true,
          on: PveOn.create,
          hint: 'matt@pve',
          help: 'With its realm: @pve for Proxmox\'s own, @pam for the system.',
          pattern: r'^[^\s:/]+@[A-Za-z][A-Za-z0-9._-]+$',
          patternWords: 'Write the name and its realm, such as matt@pve',
        ),
        PveText(
          'password',
          'Password',
          on: PveOn.create,
          kind: PveTextKind.secret,
          help: 'Only for the pve realm. At least 8 characters.',
          pattern: r'^.{8,}$',
          patternWords: 'At least 8 characters',
        ),
        PveFlag('enable', 'Enabled', fallback: true, initial: '1'),
        _expiry,
        PveChoice(
          'groups',
          'Groups',
          source: pveGroupIds,
          multiple: true,
          unset: 'None',
        ),
      ]),
      PveSection('Person', [
        PveText('firstname', 'First name'),
        PveText('lastname', 'Last name'),
        PveText('email', 'Email', kind: PveTextKind.email),
        PveText('comment', 'Comment'),
        PveText(
          'keys',
          'Two-factor key IDs',
          advanced: true,
          help: 'Only for the older realm-wide two-factor sign-in.',
        ),
      ]),
    ],
  ),
  children: [pveUserTokens, pveUserFactors],
);

/// `First Last`, or null with neither.
String? joinWords(List<Object?> words) {
  final said = [
    for (final word in words)
      if (stringOrNull(word) case final text? when text.isNotEmpty) text,
  ];
  return said.isEmpty ? null : said.join(' ');
}

/// The second factors of a user. Proxmox lets no token add or remove one, so
/// they are shown.
final pveUserFactors = PveCollection(
  title: 'Two-factor sign-in',
  noun: 'second factor',
  about:
      'Proxmox changes these only for somebody signed in with a password, so '
      'they are read here and changed in its own page.',
  path: '/access/tfa/{userid}',
  idKey: 'id',
  name: (row) => switch ('${row['type']}') {
    'totp' => 'Authenticator app',
    'recovery' => 'Recovery keys',
    'webauthn' => 'Security key',
    'u2f' => 'Security key (U2F)',
    'yubico' => 'YubiKey OTP',
    final other => other,
  },
  detail: (row) => [
    stringOrNull(row['description']),
    '${row['enable']}' == '0' ? 'Off' : null,
  ],
  canCreate: false,
  canEdit: false,
  canDelete: false,
  empty: 'This user signs in with a password alone.',
);

final pveGroups = PveCollection(
  title: 'Groups',
  noun: 'group',
  path: '/access/groups',
  idKey: 'groupid',
  name: (row) => '${row['groupid']}',
  detail: (row) => [
    stringOrNull(row['users'])?.replaceAll(',', ', '),
    stringOrNull(row['comment']),
  ],
  need: const PveNeed(['/access/groups'], ['Group.Allocate']),
  deleteWarning: 'Its members lose what the group gave them.',
  empty: 'No groups. A group gives the same permissions to several users.',
  form: const PveForm(
    clear: PveClear.empty,
    sections: [
      PveSection('Group', [
        PveText('groupid', 'Name', required: true, on: PveOn.create),
        PveText('comment', 'Comment'),
      ]),
    ],
  ),
);

/// Every privilege of Proxmox VE 9. A role is a set of these; one a newer
/// release adds can be typed.
const List<String> kPvePrivileges = [
  'Datastore.Allocate',
  'Datastore.AllocateSpace',
  'Datastore.AllocateTemplate',
  'Datastore.Audit',
  'Group.Allocate',
  'Mapping.Audit',
  'Mapping.Modify',
  'Mapping.Use',
  'Permissions.Modify',
  'Pool.Allocate',
  'Pool.Audit',
  'Realm.Allocate',
  'Realm.AllocateUser',
  'SDN.Allocate',
  'SDN.Audit',
  'SDN.Use',
  'Sys.AccessNetwork',
  'Sys.Audit',
  'Sys.Console',
  'Sys.Incoming',
  'Sys.Modify',
  'Sys.PowerMgmt',
  'Sys.Syslog',
  'User.Modify',
  'VM.Allocate',
  'VM.Audit',
  'VM.Backup',
  'VM.Clone',
  'VM.Config.CDROM',
  'VM.Config.CPU',
  'VM.Config.Cloudinit',
  'VM.Config.Disk',
  'VM.Config.HWType',
  'VM.Config.Memory',
  'VM.Config.Network',
  'VM.Config.Options',
  'VM.Console',
  'VM.GuestAgent.Audit',
  'VM.GuestAgent.FileRead',
  'VM.GuestAgent.FileSystemMgmt',
  'VM.GuestAgent.FileWrite',
  'VM.GuestAgent.Unrestricted',
  'VM.Migrate',
  'VM.PowerMgmt',
  'VM.Replicate',
  'VM.Snapshot',
  'VM.Snapshot.Rollback',
];

final pveRoles = PveCollection(
  title: 'Roles',
  noun: 'role',
  about: 'A role is a set of privileges. Permissions give one to somebody.',
  path: '/access/roles',
  idKey: 'roleid',
  name: (row) => '${row['roleid']}',
  detail: (row) {
    final count = (stringOrNull(row['privs']) ?? '')
        .split(',')
        .where((privilege) => privilege.isNotEmpty)
        .length;
    return [
      count == 1 ? '1 privilege' : '$count privileges',
      pveOn(row['special']) ? 'Built in' : null,
    ];
  },
  need: const PveNeed(['/access'], ['Sys.Modify']),
  // One role alone comes back as a map of its privileges.
  readsItem: false,
  deleteWarning: 'The permissions that gave this role go with it.',
  form: PveForm(
    clear: PveClear.empty,
    sections: [
      PveSection('Role', [
        const PveText('roleid', 'Name', required: true, on: PveOn.create),
        PveChoice(
          'privs',
          'Privileges',
          multiple: true,
          open: true,
          options: [
            for (final privilege in kPvePrivileges) PveOption(privilege),
          ],
          unset: 'None',
        ),
      ]),
    ],
  ),
);

/// The permissions of the tree. Proxmox adds and removes them with one call,
/// so a row is not edited: it is removed and given again.
final pvePermissionRows = PveCollection(
  title: 'Permissions',
  noun: 'permission',
  about: 'Who has which role, and where. What is under a path gets it too.',
  path: '/access/acl',
  idKey: 'path',
  alsoBy: const ['type', 'ugid', 'roleid'],
  name: (row) => '${row['ugid']}',
  detail: (row) => [
    '${row['roleid']} on ${row['path']}',
    pveOn(row['propagate']) ? null : 'This path only',
  ],
  need: const PveNeed(['/access', '/'], ['Permissions.Modify']),
  createVerb: 'PUT',
  canEdit: false,
  canDelete: false,
  empty: 'No permissions. Only root@pam can sign in and do something.',
  form: const PveForm(
    sections: [
      PveSection('Where', [
        PveText(
          'path',
          'Path',
          required: true,
          hint: '/vms/100',
          help:
              '/ is everything. /vms/100 is one guest, /storage/local one '
              'storage, /pool/lab one pool, /nodes/pve one node.',
          pattern: '^/',
          patternWords: 'A path starts with /',
        ),
        PveFlag(
          'propagate',
          'What is under it too',
          fallback: true,
          initial: '1',
        ),
      ]),
      PveSection('Who', [
        PveChoice(
          ':who',
          'Give it to',
          initial: 'users',
          options: [
            PveOption('users', 'Users'),
            PveOption('groups', 'Groups'),
            PveOption('tokens', 'API tokens'),
          ],
        ),
        PveChoice(
          'users',
          'Users',
          required: true,
          source: pveUserIds,
          multiple: true,
          when: PveWhen(':who', ['users']),
        ),
        PveChoice(
          'groups',
          'Groups',
          required: true,
          source: pveGroupIds,
          multiple: true,
          when: PveWhen(':who', ['groups']),
        ),
        PveText(
          'tokens',
          'API tokens',
          required: true,
          hint: 'matt@pve!cupola',
          when: PveWhen(':who', ['tokens']),
        ),
      ]),
      PveSection('What', [
        PveChoice(
          'roles',
          'Roles',
          required: true,
          source: pveRoleIds,
          multiple: true,
        ),
      ]),
    ],
  ),
  commands: [
    PveCommand(
      label: 'Remove permission',
      verb: 'PUT',
      path: '/access/acl',
      need: const PveNeed(['/access', '/'], ['Permissions.Modify']),
      care: PveCare.ask,
      warning:
          'Whoever had it can no longer do this here. If it is the token '
          'Cupola uses, Cupola loses it too.',
      done: 'Permission removed',
      body: const {
        'delete': true,
        'path': '{path}',
        'roles': '{roleid}',
        '{type}s': '{ugid}',
      },
    ),
  ],
);

const _tls = ['tlsv1', 'tlsv1_1', 'tlsv1_2', 'tlsv1_3'];

const _syncScope = PveChoice(
  'sync-defaults-options',
  'What to sync',
  part: 'scope',
  types: ['ldap', 'ad'],
  options: [
    PveOption('users', 'Users'),
    PveOption('groups', 'Groups'),
    PveOption('both', 'Users and groups'),
  ],
);

final pveRealms = PveCollection(
  title: 'Realms',
  noun: 'realm',
  about: 'Where users come from: Proxmox, the system, a directory, OpenID.',
  path: '/access/domains',
  idKey: 'realm',
  name: (row) => '${row['realm']}',
  detail: (row) => [
    _realmTypes[row['type']] ?? '${row['type']}',
    stringOrNull(row['comment']),
  ],
  need: const PveNeed(['/access/realm'], ['Realm.Allocate']),
  deleteWarning: 'Nobody from it can sign in any more.',
  commands: const [
    PveCommand(
      label: 'Sync realm',
      path: '/access/domains/{realm}/sync',
      need: PveNeed(['/access/realm/{realm}'], ['Realm.AllocateUser']),
      when: _syncs,
      follow: PveFollow.page,
      form: PveForm(
        sections: [
          PveSection('Sync', [
            PveChoice(
              'scope',
              'What',
              initial: 'both',
              options: [
                PveOption('users', 'Users'),
                PveOption('groups', 'Groups'),
                PveOption('both', 'Users and groups'),
              ],
            ),
            PveFlag(
              'enable-new',
              'Enable new users',
              fallback: true,
              initial: '1',
            ),
            PveChoice(
              'remove-vanished',
              'Remove what is gone from the directory',
              multiple: true,
              separator: ';',
              unset: 'Nothing',
              options: _vanished,
            ),
            PveFlag(
              'dry-run',
              'Only show what would change',
              initial: '1',
              help: 'The task lists the changes and makes none.',
            ),
          ]),
        ],
      ),
    ),
  ],
  form: PveForm(
    types: const [
      PveType('ldap', 'LDAP', 'A directory server'),
      PveType('ad', 'Active Directory', 'A Microsoft domain'),
      PveType('openid', 'OpenID Connect', 'Sign in with an identity provider'),
      PveType('pam', 'Linux PAM', 'The system\'s own users'),
      PveType('pve', 'Proxmox VE', 'The users Proxmox keeps'),
    ],
    sections: [
      const PveSection('Realm', [
        PveText('realm', 'Name', required: true, on: PveOn.create),
        PveText('comment', 'Comment'),
        PveFlag('default', 'Offered first at sign-in'),
      ]),
      const PveSection('Server', [
        PveText(
          'server1',
          'Server',
          required: true,
          kind: PveTextKind.address,
          types: ['ldap', 'ad'],
        ),
        PveText(
          'server2',
          'Fallback server',
          kind: PveTextKind.address,
          types: ['ldap', 'ad'],
        ),
        PveNumber(
          'port',
          'Port',
          min: 1,
          max: 65535,
          types: ['ldap', 'ad'],
          hint: 'Default',
        ),
        PveChoice(
          'mode',
          'Encryption',
          types: ['ldap', 'ad'],
          fallback: 'ldap',
          initial: 'ldaps',
          options: [
            PveOption('ldap', 'None'),
            PveOption('ldap+starttls', 'STARTTLS'),
            PveOption('ldaps', 'LDAPS'),
          ],
        ),
        PveFlag('verify', 'Check its certificate', types: ['ldap', 'ad']),
        PveText(
          'capath',
          'CA certificates path',
          types: ['ldap', 'ad'],
          advanced: true,
        ),
        PveText(
          'cert',
          'Client certificate path',
          types: ['ldap', 'ad'],
          advanced: true,
        ),
        PveText(
          'certkey',
          'Client key path',
          types: ['ldap', 'ad'],
          advanced: true,
        ),
        PveText(
          'domain',
          'Domain',
          required: true,
          types: ['ad'],
          hint: 'company.net',
        ),
        PveText(
          'base_dn',
          'Base DN',
          required: true,
          types: ['ldap'],
          hint: 'cn=users,dc=company,dc=net',
        ),
        PveText(
          'user_attr',
          'User name attribute',
          required: true,
          types: ['ldap'],
          hint: 'uid',
        ),
        PveFlag(
          'case-sensitive',
          'Names mind capitals',
          fallback: true,
          types: ['ad'],
        ),
        PveFlag(
          'check-connection',
          'Test the bind when saving',
          types: ['ldap', 'ad'],
        ),
      ]),
      const PveSection('Provider', [
        PveText(
          'issuer-url',
          'Issuer URL',
          required: true,
          kind: PveTextKind.address,
          types: ['openid'],
        ),
        PveText('client-id', 'Client ID', required: true, types: ['openid']),
        PveText(
          'client-key',
          'Client secret',
          kind: PveTextKind.secret,
          types: ['openid'],
        ),
        PveText(
          'username-claim',
          'User name claim',
          on: PveOn.create,
          types: ['openid'],
          hint: 'email',
        ),
        PveFlag(
          'autocreate',
          'Create users when they sign in',
          types: ['openid'],
        ),
        PveText('scopes', 'Scopes', types: ['openid'], hint: 'email profile'),
        PveText('prompt', 'Prompt', types: ['openid'], hint: 'login'),
        PveText('acr-values', 'ACR values', types: ['openid'], advanced: true),
        PveText('audiences', 'Audiences', types: ['openid'], advanced: true),
        PveFlag(
          'query-userinfo',
          'Ask the userinfo endpoint',
          types: ['openid'],
          fallback: true,
          advanced: true,
        ),
        PveText('groups-claim', 'Groups claim', types: ['openid']),
        PveFlag(
          'groups-autocreate',
          'Create groups from the claim',
          types: ['openid'],
        ),
        PveFlag(
          'groups-overwrite',
          'Replace the groups at every sign-in',
          types: ['openid'],
        ),
      ]),
      const PveSection('Sync', [
        PveText('bind_dn', 'Bind user', types: ['ldap', 'ad']),
        PveText(
          'password',
          'Bind password',
          kind: PveTextKind.secret,
          types: ['ldap', 'ad'],
        ),
        _syncScope,
        PveFlag(
          'sync-defaults-options',
          'Enable new users',
          part: 'enable-new',
          fallback: true,
          types: ['ldap', 'ad'],
        ),
        PveChoice(
          'sync-defaults-options',
          'Remove what is gone from the directory',
          part: 'remove-vanished',
          multiple: true,
          separator: ';',
          unset: 'Nothing',
          options: _vanished,
          types: ['ldap', 'ad'],
        ),
        PveText('filter', 'User filter', types: ['ldap', 'ad']),
        PveText('user_classes', 'User classes', types: ['ldap', 'ad']),
        PveText(
          'sync_attributes',
          'Attributes to copy',
          types: ['ldap', 'ad'],
          hint: 'email=mail',
        ),
        PveText('group_dn', 'Group base DN', types: ['ldap', 'ad']),
        PveText('group_filter', 'Group filter', types: ['ldap', 'ad']),
        PveText('group_classes', 'Group classes', types: ['ldap', 'ad']),
        PveText(
          'group_name_attr',
          'Group name attribute',
          types: ['ldap', 'ad'],
        ),
      ]),
      PveSection('Two-factor sign-in', [
        const PveChoice(
          'tfa',
          'Required for the realm',
          part: 'type',
          unset: 'Not required',
          options: [
            PveOption('oath', 'Authenticator app'),
            PveOption('yubico', 'YubiKey OTP'),
          ],
        ),
        const PveNumber(
          'tfa',
          'Digits',
          part: 'digits',
          min: 6,
          max: 8,
          when: PveWhen('tfa.type', ['oath']),
        ),
        const PveNumber(
          'tfa',
          'Seconds a code lasts',
          part: 'step',
          min: 10,
          when: PveWhen('tfa.type', ['oath']),
        ),
        const PveText(
          'tfa',
          'Yubico API ID',
          part: 'id',
          when: PveWhen('tfa.type', ['yubico']),
        ),
        const PveText(
          'tfa',
          'Yubico API key',
          part: 'key',
          when: PveWhen('tfa.type', ['yubico']),
        ),
        const PveText(
          'tfa',
          'Yubico server',
          part: 'url',
          kind: PveTextKind.address,
          when: PveWhen('tfa.type', ['yubico']),
        ),
      ]),
      PveSection('Older settings', [
        const PveFlag(
          'secure',
          'LDAPS',
          advanced: true,
          types: ['ldap', 'ad'],
          help: 'Encryption above replaces it.',
        ),
        PveChoice(
          'sslversion',
          'TLS version',
          advanced: true,
          types: const ['ldap', 'ad'],
          unset: 'Automatic',
          options: [
            for (final version in _tls)
              PveOption(
                version,
                'TLS 1${version.length > 5 ? '.${version.substring(6)}' : ''}',
              ),
          ],
        ),
      ]),
    ],
  ),
);

const _vanished = [
  PveOption('acl', 'Permissions'),
  PveOption('entry', 'Users and groups'),
  PveOption('properties', 'Properties'),
];

const _realmTypes = {
  'pam': 'Linux PAM',
  'pve': 'Proxmox VE',
  'ldap': 'LDAP',
  'ad': 'Active Directory',
  'openid': 'OpenID Connect',
};

bool _syncs(PveRow row) => row['type'] == 'ldap' || row['type'] == 'ad';

final pveRealmSyncJobs = PveCollection(
  title: 'Realm sync jobs',
  noun: 'sync job',
  about: 'Brings users and groups in from a directory on a schedule.',
  path: '/cluster/jobs/realm-sync',
  idKey: 'id',
  create: '/cluster/jobs/realm-sync/{id}',
  name: (row) => '${row['realm'] ?? row['id']}',
  detail: (row) => [
    stringOrNull(row['schedule']),
    stringOrNull(row['comment']),
  ],
  tone: (row) => '${row['enabled']}' == '0' ? StatusTone.neutral : null,
  stateWord: (row) => '${row['enabled']}' == '0' ? 'Off' : null,
  need: const PveNeed(['/access/groups'], ['User.Modify']),
  empty: 'No sync job. A directory realm can still be synced by hand.',
  form: const PveForm(
    always: ['schedule'],
    sections: [
      PveSection('Job', [
        PveText(
          'id',
          'Name',
          required: true,
          on: PveOn.create,
          hint: 'realm-sync-company',
        ),
        PveChoice(
          'realm',
          'Realm',
          required: true,
          on: PveOn.create,
          source: PveSource(
            '/access/domains',
            value: 'realm',
            detail: 'comment',
            where: {
              'type': ['ldap', 'ad'],
            },
          ),
        ),
        PveChoice(
          'schedule',
          'Schedule',
          required: true,
          open: true,
          options: pveSchedules,
          help: pveScheduleHelp,
        ),
        PveFlag('enabled', 'Enabled', fallback: true, initial: '1'),
        PveChoice(
          'scope',
          'What to sync',
          options: [
            PveOption('users', 'Users'),
            PveOption('groups', 'Groups'),
            PveOption('both', 'Users and groups'),
          ],
        ),
        PveFlag('enable-new', 'Enable new users', fallback: true),
        PveChoice(
          'remove-vanished',
          'Remove what is gone from the directory',
          multiple: true,
          separator: ';',
          unset: 'Nothing',
          options: _vanished,
        ),
        PveText('comment', 'Comment'),
      ]),
    ],
  ),
);

final pvePoolsList = PveCollection(
  title: 'Pools',
  noun: 'pool',
  about: 'Groups of guests and storages that share their permissions.',
  path: '/pools',
  idKey: 'poolid',
  item: '/pools/{poolid}',
  name: (row) => '${row['poolid']}',
  detail: (row) => [stringOrNull(row['comment'])],
  need: const PveNeed(['/pool/{poolid}', '/pool'], ['Pool.Allocate']),
  empty: 'No pools.',
  deleteWarning: 'A pool can be deleted only once it is empty.',
  form: const PveForm(
    clear: PveClear.empty,
    sections: [
      PveSection('Pool', [
        PveText('poolid', 'Name', required: true, on: PveOn.create),
        PveText('comment', 'Comment'),
      ]),
    ],
  ),
  commands: const [
    PveCommand(
      label: 'Add members',
      verb: 'PUT',
      path: '/pools',
      body: {'poolid': '{poolid}'},
      need: PveNeed(['/pool/{poolid}', '/pool'], ['Pool.Allocate']),
      done: 'Members added',
      form: PveForm(
        sections: [
          PveSection('Members', [
            PveChoice(
              'vms',
              'Guests',
              source: pveGuestIds,
              multiple: true,
              unset: 'None',
            ),
            PveFlag(
              'allow-move',
              'Take them from another pool',
              help: 'A guest is in one pool at a time.',
            ),
            PveChoice(
              'storage',
              'Storages',
              source: PveSource('/storage', value: 'storage', detail: 'type'),
              multiple: true,
              unset: 'None',
            ),
            PveText('network', 'Networks', advanced: true),
          ]),
        ],
      ),
    ),
    PveCommand(
      label: 'Remove members',
      verb: 'PUT',
      path: '/pools',
      body: {'poolid': '{poolid}', 'delete': true},
      need: PveNeed(['/pool/{poolid}', '/pool'], ['Pool.Allocate']),
      done: 'Members removed',
      form: PveForm(
        sections: [
          PveSection('Members', [
            PveChoice(
              'vms',
              'Guests',
              source: PveSource(
                '/cluster/resources',
                value: 'vmid',
                label: 'name',
                detail: 'pool',
                parameters: {'type': 'vm'},
              ),
              multiple: true,
              unset: 'None',
            ),
            PveChoice(
              'storage',
              'Storages',
              source: PveSource('/storage', value: 'storage', detail: 'type'),
              multiple: true,
              unset: 'None',
            ),
            PveText('network', 'Networks', advanced: true),
          ]),
        ],
      ),
    ),
  ],
);
