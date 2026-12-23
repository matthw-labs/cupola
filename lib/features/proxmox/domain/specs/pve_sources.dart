/// Where the choices of the forms are read from, each said once.
library;

import 'package:cupola/features/proxmox/domain/pve_form.dart';

const pveNodes = PveSource('/nodes', value: 'node');

/// The storages of the form's node that keep one kind of content.
PveSource pveStoragesFor(String content, {String node = '{node}'}) => PveSource(
  '/nodes/$node/storage',
  value: 'storage',
  detail: 'type',
  parameters: {'content': content, 'enabled': '1'},
);

/// Every storage of the datacenter that keeps one kind of content.
PveSource pveAnyStorageFor(String content) => PveSource(
  '/storage',
  value: 'storage',
  detail: 'type',
  where: {
    'content': [content],
  },
);

const pveBridges = PveSource(
  '/nodes/{node}/network',
  value: 'iface',
  detail: 'comments',
  parameters: {'type': 'any_bridge'},
);

const pvePools = PveSource('/pools', value: 'poolid', detail: 'comment');

const pveUserIds = PveSource('/access/users', value: 'userid');
const pveGroupIds = PveSource(
  '/access/groups',
  value: 'groupid',
  detail: 'comment',
);
const pveRoleIds = PveSource('/access/roles', value: 'roleid');

const pveGuestIds = PveSource(
  '/cluster/resources',
  value: 'vmid',
  label: 'name',
  detail: 'node',
  parameters: {'type': 'vm'},
);

const pveSchedules = [
  PveOption('*/15', 'Every 15 minutes'),
  PveOption('*/30', 'Every 30 minutes'),
  PveOption('hourly', 'Every hour'),
  PveOption('*/2:00', 'Every 2 hours'),
  PveOption('21:00', 'Every day at 21:00'),
  PveOption('02:30', 'Every day at 02:30'),
  PveOption('mon..fri 00:00', 'Weekdays at 00:00'),
  PveOption('sat 18:15', 'Saturdays at 18:15'),
  PveOption('sun 01:00', 'Sundays at 01:00'),
  PveOption('monthly', 'The first of the month at 00:00'),
];

const pveScheduleHelp =
    'Proxmox reads calendar events: sun 01:00, mon..fri 22:30, */15. The '
    'times are the server\'s.';

const pveLogLevels = [
  PveOption('nolog', 'Nothing'),
  PveOption('emerg', 'Emergency'),
  PveOption('alert', 'Alert'),
  PveOption('crit', 'Critical'),
  PveOption('err', 'Error'),
  PveOption('warning', 'Warning'),
  PveOption('notice', 'Notice'),
  PveOption('info', 'Info'),
  PveOption('debug', 'Debug'),
];

const pveKeyboards = [
  PveOption('de', 'German'),
  PveOption('de-ch', 'Swiss German'),
  PveOption('da', 'Danish'),
  PveOption('en-gb', 'English (UK)'),
  PveOption('en-us', 'English (US)'),
  PveOption('es', 'Spanish'),
  PveOption('fi', 'Finnish'),
  PveOption('fr', 'French'),
  PveOption('fr-be', 'Belgian French'),
  PveOption('fr-ca', 'Canadian French'),
  PveOption('fr-ch', 'Swiss French'),
  PveOption('hu', 'Hungarian'),
  PveOption('is', 'Icelandic'),
  PveOption('it', 'Italian'),
  PveOption('ja', 'Japanese'),
  PveOption('lt', 'Lithuanian'),
  PveOption('mk', 'Macedonian'),
  PveOption('nl', 'Dutch'),
  PveOption('no', 'Norwegian'),
  PveOption('pl', 'Polish'),
  PveOption('pt', 'Portuguese'),
  PveOption('pt-br', 'Brazilian Portuguese'),
  PveOption('sv', 'Swedish'),
  PveOption('sl', 'Slovenian'),
  PveOption('tr', 'Turkish'),
];

/// The storages of the datacenter that hold guests' disks.
const pveSharedStorages = PveSource(
  '/storage',
  value: 'storage',
  detail: 'type',
);
