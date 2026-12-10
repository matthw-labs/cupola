import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/capability/capability_scope.dart';
import 'package:cupola/core/widgets/service_overview.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/services/presentation/service_home_screen.dart';
import 'package:cupola/features/services/presentation/service_tab_scaffold.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_section_scaffold.dart';

import '../test_helpers/capability_overrides.dart';
import '../test_helpers/settings_scope.dart';
import 'truenas_world.dart';

/// A machine every System line can answer: two valid certificates, three
/// time servers, a 25.04 machine that finds no update (its `update.status`
/// is unknown, so the read falls back to `update.check_available`), mail sent through
/// `smtp.example.com`, and twelve system services of which three run.
///
/// Dates are built from the clock at the moment the world is made, so the
/// words render the same on every run.
Map<String, Object?> trueNasSystemSettledWorld() => {
  'system.version': 'TrueNAS-SCALE-25.04.1',
  'system.info': {'hostname': 'nas', 'version': '25.04.1'},
  'system.general.config': {
    'timezone': 'Europe/Rome',
    'ui_httpsport': 443,
    'ui_port': 80,
  },
  'network.configuration.config': {
    'hostname': 'nas',
    'domain': 'local',
    'nameserver1': '192.168.1.1',
    'nameserver2': '1.1.1.1',
  },
  'interface.query': [
    {
      'name': 'enp1s0',
      'type': 'PHYSICAL',
      'state': {'link_state': 'LINK_STATE_UP'},
    },
    {
      'name': 'enp2s0',
      'type': 'PHYSICAL',
      'state': {'link_state': 'LINK_STATE_DOWN'},
    },
    {
      'name': 'br0',
      'type': 'BRIDGE',
      'state': {'link_state': 'LINK_STATE_UP'},
    },
  ],
  'service.query': _services(running: {'cifs', 'nfs', 'ssh'}),
  'user.query': [
    {'id': 1, 'uid': 0, 'username': 'root', 'builtin': true},
    {'id': 5, 'uid': 1000, 'username': 'matt', 'builtin': false, 'smb': true},
    {'id': 6, 'uid': 1001, 'username': 'anna', 'builtin': false, 'smb': true},
    {'id': 8, 'uid': 1002, 'username': 'guest', 'builtin': false, 'smb': false},
  ],
  'group.query': [
    {'id': 9, 'gid': 0, 'group': 'wheel', 'builtin': true, 'users': []},
    {
      'id': 7,
      'gid': 1000,
      'group': 'media',
      'builtin': false,
      'users': ['matt'],
    },
    {
      'id': 10,
      'gid': 1001,
      'group': 'family',
      'builtin': false,
      'users': ['anna'],
    },
  ],
  'certificate.query': [
    {
      'id': 1,
      'name': 'Cupola',
      'issuer': 'self-signed',
      'expired': false,
      'until': _in(const Duration(days: 300)),
    },
    {
      'id': 2,
      'name': 'web',
      'issuer': 'external',
      'expired': false,
      'until': _ctimeIn(const Duration(days: 200)),
    },
  ],
  'mail.config': {'outgoingserver': 'smtp.example.com', 'user': 'matt'},
  'update.check_available': {'status': 'UNAVAILABLE'},
  'alertservice.query': [
    {'id': 1, 'name': 'Mail', 'type': 'Mail', 'enabled': true},
    {'id': 2, 'name': 'Slack', 'type': 'Slack', 'enabled': false},
  ],
  'system.ntpserver.query': [
    {'id': 1, 'address': '0.debian.pool.ntp.org'},
    {'id': 2, 'address': '1.debian.pool.ntp.org'},
    {'id': 3, 'address': 'time.cloudflare.com'},
  ],
};

/// Settled, on 25.10 with an update to 25.10.1 (`update.status` answers, so the
/// 25.04 read is never made), one certificate expiring in 21 days, and no mail
/// server set up.
Map<String, Object?> trueNasSystemAttentionWorld() => {
  ...trueNasSystemSettledWorld(),
  'update.status': {
    'code': 'NORMAL',
    'status': {
      'current_version': {
        'train': 'TrueNAS-SCALE-Fangtooth',
        'profile': 'stable',
        'matches_profile': true,
      },
      'new_version': {
        'version': '25.10.1',
        'manifest': null,
        'release_notes': null,
        'release_notes_url': null,
      },
    },
    'error': null,
    'update_download_progress': null,
  },
  'certificate.query': [
    {
      'id': 1,
      'name': 'Cupola',
      'issuer': 'self-signed',
      'expired': false,
      'until': _ctimeIn(const Duration(days: 21)),
    },
    {
      'id': 2,
      'name': 'web',
      'issuer': 'external',
      'expired': false,
      'until': _in(const Duration(days: 200)),
    },
  ],
  'mail.config': <String, Object?>{},
};

/// Settled, on 25.10, with the update check failed: the server answers
/// `ERROR` with `ENOPKG` (no release on the profile), as the middleware does
/// for a refused check, not as a JSON-RPC error frame.
Map<String, Object?> trueNasSystemUpdateFailedWorld() => {
  ...trueNasSystemSettledWorld(),
  'system.version': 'TrueNAS-SCALE-25.10.1',
  'system.info': {'hostname': 'nas', 'version': '25.10.1'},
  'update.status': {
    'code': 'ERROR',
    'status': null,
    'error': {
      'errname': 'ENOPKG',
      'reason': '[ENOPKG] No releases match specified update profile',
    },
    'update_download_progress': null,
  },
};

/// Settled, on 25.10, with 25.10.1 downloading at 40 percent.
Map<String, Object?> trueNasSystemUpdateDownloadingWorld() => {
  ...trueNasSystemSettledWorld(),
  'system.version': 'TrueNAS-SCALE-25.10.1',
  'system.info': {'hostname': 'nas', 'version': '25.10.1'},
  'update.status': {
    'code': 'NORMAL',
    'status': {
      'current_version': {'profile': 'stable', 'matches_profile': true},
      'new_version': {
        'version': '25.10.1',
        'manifest': null,
        'release_notes': null,
        'release_notes_url': null,
      },
    },
    'error': null,
    'update_download_progress': {
      'percent': 40,
      'description': 'Downloading update',
      'version': '25.10.1',
    },
  },
};

/// Settled, on 25.10.6, with 25.10.7 on offer and its release notes.
Map<String, Object?> trueNasSystemUpdateAvailableWorld() => {
  ...trueNasSystemSettledWorld(),
  'system.version': 'TrueNAS-SCALE-25.10.6',
  'system.info': {'hostname': 'nas', 'version': '25.10.6'},
  'update.status': {
    'code': 'NORMAL',
    'status': {
      'current_version': {
        'train': 'STABLE',
        'profile': 'stable',
        'matches_profile': true,
      },
      'new_version': {
        'version': '25.10.7',
        'manifest': {'train': 'STABLE'},
        'release_notes': null,
        'release_notes_url':
            'https://www.truenas.com/docs/release-notes/25.10.7',
      },
    },
    'error': null,
    'update_download_progress': null,
  },
};

/// On 25.10.6 with the 25.10.7 install running at 62 percent: the job was
/// started earlier, so the page finds it on open.
Map<String, Object?> trueNasSystemUpdateInstallingWorld() => {
  ...trueNasSystemUpdateAvailableWorld(),
  'core.get_jobs': [
    {
      'id': 9,
      'method': 'update.run',
      'state': 'RUNNING',
      'arguments': [
        {'version': '25.10.7', 'resume': false, 'reboot': false},
      ],
      'progress': {'percent': 62, 'description': 'Running pre-checks'},
      'error': null,
    },
  ],
};

/// On 25.10.6 with the 25.10.7 install failing: the job's own error, which the
/// page shows under the fault line with Retry. The install starts from a tap.
Map<String, Object?> trueNasSystemInstallFailedWorld() => {
  ...trueNasSystemUpdateAvailableWorld(),
  'update.run': 9,
  'core.get_jobs': [
    {
      'id': 9,
      'method': 'update.run',
      'state': 'FAILED',
      'arguments': [
        {'version': '25.10.7', 'resume': false, 'reboot': false},
      ],
      'progress': {'percent': 40, 'description': 'Verifying update.sqsh'},
      'error': '[EFAULT] Checksum mismatch for update.sqsh',
    },
  ],
};

/// The 25.10.7 install is applied: `update.status` reports the reboot, and
/// the last install job names the release.
Map<String, Object?> trueNasSystemUpdateRestartWorld() => {
  ...trueNasSystemSettledWorld(),
  'system.version': 'TrueNAS-SCALE-25.10.6',
  'system.info': {'hostname': 'nas', 'version': '25.10.6'},
  'update.status': {
    'code': 'ERROR',
    'status': null,
    'error': {
      'errname': 'EREBOOTREQUIRED',
      'reason':
          '[EREBOOTREQUIRED] System update was already applied, system reboot is required.',
    },
    'update_download_progress': null,
  },
  'core.get_jobs': [
    {
      'id': 8,
      'method': 'update.run',
      'state': 'SUCCESS',
      'arguments': [
        {'version': '25.10.7', 'resume': false, 'reboot': false},
      ],
      'progress': {'percent': 100, 'description': 'Update completed'},
      'error': null,
    },
  ],
};

/// The restart-needed world, with the reboot refused out loud.
Map<String, Object?> trueNasSystemUpdateRestartRefusedWorld() => {
  ...trueNasSystemUpdateRestartWorld(),
  'system.reboot': const TrueNasRpcException(
    '[EACCES] You do not have permission to reboot',
  ),
};

String _in(Duration ahead) => DateTime.now().add(ahead).toIso8601String();

const _weekdayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _monthNames = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// [ahead] from now, as the 25.04 middleware sends a date: Python's `ctime()`
/// in local time, the day space-padded to two places.
String _ctimeIn(Duration ahead) {
  final at = DateTime.now().add(ahead);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${_weekdayNames[at.weekday - 1]} ${_monthNames[at.month - 1]} '
      '${at.day.toString().padLeft(2)} '
      '${two(at.hour)}:${two(at.minute)}:${two(at.second)} ${at.year}';
}

/// Twelve services in the order `service.query` lists them; [running] names
/// the ones that run and are enabled.
List<Map<String, Object?>> _services({required Set<String> running}) {
  const names = [
    'cifs',
    'nfs',
    'ssh',
    'iscsitarget',
    'snmp',
    'ups',
    'ftp',
    'rsync',
    's3',
    'webdav',
    'nvmet',
    'smartd',
  ];
  return [
    for (var i = 0; i < names.length; i++)
      {
        'id': i + 1,
        'service': names[i],
        'state': running.contains(names[i]) ? 'RUNNING' : 'STOPPED',
        'enable': running.contains(names[i]),
      },
  ];
}

/// A machine whose Network page has every figure: a name and a domain, an
/// IPv4 and an IPv6 gateway, three name servers, and three interfaces: one on a
/// fixed address (`enp3s0`, the address Cupola reaches it at), one with no
/// address and no link (`enp1s0`), and a bridge on DHCP (`br0`).
Map<String, Object?> trueNasNetworkWorld() => {
  ...trueNasSystemSettledWorld(),
  'network.configuration.config': {
    'hostname': 'nas',
    'domain': 'local',
    'ipv4gateway': '192.168.1.1',
    'ipv6gateway': 'fe80::1',
    'nameserver1': '192.168.1.1',
    'nameserver2': '1.1.1.1',
    'nameserver3': '',
  },
  'interface.query': [
    {
      'name': 'enp3s0',
      'type': 'PHYSICAL',
      'ipv4_dhcp': false,
      'ipv6_auto': false,
      'mtu': 1500,
      'aliases': [
        {'type': 'INET', 'address': '192.168.1.10', 'netmask': 24},
        {'type': 'INET6', 'address': 'fe80::10', 'netmask': 64},
      ],
      'state': {
        'link_state': 'LINK_STATE_UP',
        'aliases': [
          {'type': 'INET', 'address': '192.168.1.10', 'netmask': 24},
          {'type': 'INET6', 'address': 'fe80::10', 'netmask': 64},
        ],
      },
    },
    {
      'name': 'enp1s0',
      'type': 'PHYSICAL',
      'ipv4_dhcp': true,
      'ipv6_auto': false,
      'state': {'link_state': 'LINK_STATE_DOWN', 'aliases': <Object>[]},
    },
    {
      'name': 'br0',
      'type': 'BRIDGE',
      'ipv4_dhcp': true,
      'ipv6_auto': false,
      'state': {
        'link_state': 'LINK_STATE_UP',
        'aliases': [
          {'type': 'INET', 'address': '192.168.1.20', 'netmask': 24},
        ],
      },
    },
  ],
};

/// Answers the reads of the System page from [world]. With [unreachable], every
/// read but the power card's `system.info` fails, the way a server that stopped
/// answering does.
class TrueNasSystemCatalogBackend extends TrueNasWsClient {
  TrueNasSystemCatalogBackend(this.world, {this.unreachable = false})
    : super(baseUrl: 'https://nas.catalog', apiKey: 'catalog');

  final Map<String, Object?> world;
  final bool unreachable;

  Object? _answer(String method) {
    // A world may refuse the reboot out loud: the page then shows the refusal
    // instead of waiting for a return that cannot happen.
    if (method == 'system.reboot' && world[method] is TrueNasRpcException) {
      throw world[method] as TrueNasRpcException;
    }
    if (unreachable && method != 'system.info' && method != 'system.version') {
      throw StateError('catalog: the server does not answer');
    }
    // A 25.04 world has no `update.status`: the server says so, as the
    // middleware does, and the read falls back to `update.check_available`.
    if (method == 'update.status' && !world.containsKey(method)) {
      throw const TrueNasRpcException(
        '[ENOMETHOD] Method update.status not found',
        unknownMethod: true,
      );
    }
    return world[method];
  }

  @override
  Future<dynamic> call(
    String method, [
    List<dynamic> params = const [],
    Duration? timeout,
  ]) async => _answer(method);

  @override
  Future<dynamic> callJob(
    String method, [
    List<dynamic> params = const [],
    TrueNasJobProgress? onProgress,
    Duration timeout = const Duration(minutes: 5),
    Duration pollInterval = const Duration(seconds: 1),
  ]) async => _answer(method);
}

/// The overrides every scene of the System page shares: a configured
/// connection and a key that may write. The client is per scene: a scene
/// carries its world through [trueNasSystemWorldOverride], since a provider
/// may be overridden only once per container.
Future<List<Override>> trueNasSystemOverrides() async => [
  ...await settingsScopeOverrides(configured: const [ServiceKey.truenas]),
  capabilityOverride({trueNasConnectionId: const CapabilityGrant.readWrite()}),
];

/// The System page's client for a scene's own [world].
Override trueNasSystemWorldOverride(
  Map<String, Object?> world, {
  bool unreachable = false,
}) => truenasClientProvider.overrideWithValue(
  TrueNasSystemCatalogBackend(world, unreachable: unreachable),
);

/// The phone's shell for the System tab: the page under the status bar, with
/// the tab host the router mounts it in.
Widget trueNasSystemPhone(Widget screen) => trueNasPhone(
  Scaffold(
    backgroundColor: Colors.transparent,
    extendBody: true,
    body: TrueNasTabHost(
      tab: ServiceTab.system,
      view: null,
      topPadding: ServiceOverviewPage.hostedTopPadding,
      child: screen,
    ),
  ),
);

/// The System tab on a wide window, under the service's bar, with no views
/// bar (the tab has no views).
Widget trueNasSystemWindowTab(Widget screen) => ServiceHomeScreen(
  service: ServiceKey.truenas,
  child: ServiceTabScaffold(
    service: ServiceKey.truenas,
    tab: ServiceTab.system,
    child: Scaffold(
      backgroundColor: Colors.transparent,
      body: TrueNasTabHost(
        tab: ServiceTab.system,
        view: null,
        topPadding: ServiceOverviewPage.hostedTopPadding,
        child: screen,
      ),
    ),
  ),
);
