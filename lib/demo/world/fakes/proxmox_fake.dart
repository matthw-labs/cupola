/// Proxmox VE over the cluster of `proxmox_world.dart`.
///
/// Every shape here is the one a live 9.3.1 answered with in December 2026,
/// cut to what the app reads. Lists and settings are kept by their path, so a
/// row added, changed or deleted through any page is there on the next read.
library;

import 'dart:math' as math;

import 'package:cupola/demo/world/config_profile.dart';
import 'package:cupola/demo/world/fake_socket.dart';
import 'package:cupola/demo/world/fakes/proxmox_consoles.dart';
import 'package:cupola/demo/world/profile_network.dart';
import 'package:cupola/demo/world/proxmox_world.dart';
import 'package:cupola/demo/world/service_fakes.dart';

class ProxmoxFake extends ServiceFake {
  const ProxmoxFake();

  static const _root = '/api2/json';

  @override
  NetworkReply refuseKey(NetworkRequest request) =>
      _refuse(401, 'Authentication failed!');

  @override
  NetworkReply refuseWrite(NetworkRequest request) =>
      _refuse(403, 'Permission check failed (/, Sys.Modify)');

  static NetworkReply _refuse(int status, String reason) =>
      NetworkReply.json({'message': '$reason\n', 'data': null}, status: status);

  static NetworkReply _data(Object? data, {int? total}) =>
      NetworkReply.json({'data': data, 'total': ?total});

  WorldPveHouse _house(ServerContext c) {
    WorldPveHouse made() => WorldPveHouse(c.now);
    return c.life?.proxmox(c.server.id, made) ?? made();
  }

  @override
  NetworkReply? answer(NetworkRequest request, ServerContext context) {
    if (!request.path.startsWith('$_root/')) return null;
    final call = _Call(_house(context), request, context);
    return request.method == 'GET' ? call.read() : call.write();
  }

  @override
  WebSocketPeer? upgrade(NetworkRequest request, ServerContext context) {
    if (!request.path.endsWith('/vncwebsocket')) return null;
    final parts = request.uri.pathSegments;
    final house = _house(context);
    final node = parts.length > 3 ? parts[3] : 'pve';
    final guest = parts.length > 5 ? house.guest(int.tryParse(parts[5])) : null;
    return request.query['port'] == '$_screenPort'
        ? PveScreenPeer(guest?.name ?? node)
        : PveShellPeer(guest?.name ?? node, isNode: guest == null);
  }
}

const _shellPort = 5900;
const _screenPort = 5901;

/// One request, read against the cluster.
class _Call {
  _Call(this.house, this.request, this.c)
    : parts = request.uri.pathSegments.skip(2).toList();

  final WorldPveHouse house;
  final NetworkRequest request;
  final ServerContext c;

  /// The path in pieces, without `/api2/json`.
  final List<String> parts;

  DateTime get now => c.now;
  String get path => '/${parts.join('/')}';
  Map<String, String> get query => request.query;

  late final WorldPveNode? node = parts.length > 1 && parts.first == 'nodes'
      ? worldPveNodes.where((node) => node.name == parts[1]).firstOrNull
      : null;

  /// The guest the path is about, and what follows it.
  late final WorldPveGuest? guest =
      node != null &&
          parts.length > 3 &&
          const {'qemu', 'lxc'}.contains(parts[2])
      ? house.guest(int.tryParse(parts[3]))
      : null;
  late final String rest = parts.skip(guest == null ? 2 : 4).join('/');

  static NetworkReply data(Object? data, {int? total}) =>
      ProxmoxFake._data(data, total: total);
  static NetworkReply refuse(int status, String reason) =>
      ProxmoxFake._refuse(status, reason);

  // ─── Reading ─────────────────────────────────────────────────────────────

  NetworkReply? read() {
    if (guest != null) return _readGuest(guest!);
    if (house.settings[path] case final settings?) {
      return data({...settings, 'digest': 'da39a3ee5e6b4b0d'});
    }
    if (house.lists[path] case final rows?) {
      return data([for (final row in _filtered(rows)) _dated(path, rows, row)]);
    }
    if (node != null) return _readNode(node!);
    if (_found(path) case (final rows?, final row?)) {
      return data(_dated(path.substring(0, path.lastIndexOf('/')), rows, row));
    }
    return switch (path) {
      '/version' => data(const {
        'version': '9.3.1',
        'release': '9.3',
        'repoid': '4cbab754a7da645d',
      }),
      '/nodes' => data([
        for (final node in worldPveNodes) house.nodeRow(node, now),
      ]),
      '/cluster/status' => data([
        {
          'type': 'cluster',
          'id': 'cluster',
          'name': 'home',
          'nodes': worldPveNodes.length,
          'quorate': 1,
          'version': 2,
        },
        for (final (index, node) in worldPveNodes.indexed)
          {
            'type': 'node',
            'id': 'node/${node.name}',
            'name': node.name,
            'nodeid': index + 1,
            'ip': node.address,
            'local': index == 0 ? 1 : 0,
            'online': 1,
            'level': '',
          },
      ]),
      '/cluster/resources' => data([
        for (final row in house.resources(now))
          if (switch (query['type']) {
            null => true,
            'vm' => row['type'] == 'qemu' || row['type'] == 'lxc',
            final type => row['type'] == type,
          })
            row,
      ]),
      '/cluster/tasks' => data([
        for (final task in house.tasks.take(25)) task.row(now),
      ]),
      '/cluster/nextid' => data('${house.nextId}'),
      '/access/permissions' => data({
        '/': {
          for (final privilege
              in (c.behaviour == PlainBehaviour.readOnly
                      ? worldPveAuditPrivileges
                      : worldPveAllPrivileges)
                  .split(','))
            privilege: 1,
        },
      }),
      '/cluster/backup-info/not-backed-up' => data(const <Object?>[]),
      '/cluster/log' => data([
        for (final (index, task) in house.tasks.indexed)
          if (!task.isRunning(now))
            {
              'id': '$index:${task.node}',
              'uid': '$index',
              'node': task.node,
              'time': task.endedAt.millisecondsSinceEpoch ~/ 1000,
              'user': task.user,
              'tag': 'pvedaemon',
              'pid': 1000 + index,
              'pri': task.outcome == 'OK' ? 6 : 3,
              'msg':
                  'end task ${task.upid}${task.outcome == 'OK' ? ' OK' : ' ${task.outcome}'}',
            },
      ]),
      '/cluster/ha/status/current' => data(const [
        {
          'id': 'quorum',
          'type': 'quorum',
          'node': 'pve',
          'quorate': 1,
          'status': 'OK',
        },
      ]),
      '/cluster/firewall/macros' => data([
        for (final (macro, words) in const [
          ('DNS', 'Domain Name System traffic (upd and tcp)'),
          ('HTTP', 'Hypertext Transfer Protocol (WWW)'),
          ('HTTPS', 'Hypertext Transfer Protocol (WWW) over SSL'),
          ('Ping', 'ICMP echo request'),
          ('SMB', 'Microsoft SMB traffic'),
          ('SSH', 'Secure shell traffic'),
        ])
          {'macro': macro, 'descr': words},
      ]),
      '/cluster/san/status' => data(const {'luns': <Object?>[], 'nodes': {}}),
      '/cluster/config/join' => data({
        'config_digest': 'da39a3ee5e6b4b0d',
        'preferred_node': 'pve',
        'nodelist': house.lists['/cluster/config/nodes'],
        'totem': const {'cluster_name': 'home', 'secauth': 'on'},
      }),
      '/cluster/ha/groups' => refuse(
        500,
        'cannot index groups: ha groups have been migrated to rules',
      ),
      _ when parts.contains('ceph') => _noCeph(),
      // A list nobody has put anything in.
      _ when _isList(path) => data(const <Object?>[]),
      _ => null,
    };
  }

  static NetworkReply _noCeph() =>
      refuse(500, 'binary not installed: /usr/bin/ceph-mon');

  /// Whether [path] is one of the lists a household may well have empty.
  static bool _isList(String path) =>
      RegExp(
        r'^/cluster/(ha|sdn|mapping|jobs|metrics|replication|acme|multipath|qemu)'
        r'(/|$)',
      ).hasMatch(path) ||
      RegExp(
        r'^/(cluster|nodes/[^/]+)(/(qemu|lxc)/\d+)?/firewall/',
      ).hasMatch(path) ||
      RegExp(r'^/access/(users/[^/]+/token|tfa/[^/]+)$').hasMatch(path);

  List<PveMap> _filtered(List<PveMap> rows) {
    // A bridge is what the forms ask the network for.
    if (query['type'] == 'any_bridge') {
      return [
        for (final row in rows)
          if (row['type'] == 'bridge') row,
      ];
    }
    return rows;
  }

  NetworkReply? _readNode(WorldPveNode node) {
    final here = '/nodes/${node.name}';
    switch (parts.skip(2).toList()) {
      case ['status']:
        return data(house.nodeStatus(node, now));
      case ['rrddata']:
        return data(
          house.history(
            now,
            frame: query['timeframe'] ?? 'hour',
            point: (at, turn) {
              final row = house.nodeRow(node, at);
              final status = house.nodeStatus(node, at);
              return {
                'cpu': row['cpu'],
                'maxcpu': node.threads,
                'iowait': 0.002 + 0.001 * math.sin(turn / 5),
                'loadavg': (row['cpu']! as double) * node.threads,
                'memused': row['mem'],
                'memtotal': node.memory,
                'memavailable': node.memory - (row['mem']! as int),
                'rootused': (status['rootfs']! as Map)['used'],
                'roottotal': node.disk,
                'netin': 420000 + 180000 * math.sin(turn / 4),
                'netout': 230000 + 90000 * math.sin(turn / 3),
                'pressurecpusome': 1.2 + math.sin(turn / 6),
                'pressureiosome': 0.4,
                'pressurememorysome': 0,
              };
            },
          ),
        );
      case ['time']:
        return data({
          'timezone': 'Europe/Amsterdam',
          'time': now.millisecondsSinceEpoch ~/ 1000,
          'localtime':
              now.millisecondsSinceEpoch ~/ 1000 + now.timeZoneOffset.inSeconds,
        });
      case ['tasks']:
        final asked = int.tryParse(query['vmid'] ?? '');
        final rows = [
          for (final task in house.tasks)
            if (task.node == node.name &&
                (asked == null || task.id == '$asked') &&
                (query['errors'] != '1' || task.outcome != 'OK') &&
                (query['typefilter'] == null ||
                    task.type == query['typefilter']))
              task.row(now),
        ];
        return data(_page(rows), total: rows.length);
      case ['tasks', final upid, 'status']:
        final task = house.task(upid);
        if (task == null) {
          // A world that keeps nothing still ends what it was asked to do.
          return data({
            'upid': upid,
            'node': node.name,
            'type': upid.split(':').elementAtOrNull(5) ?? 'task',
            'id': upid.split(':').elementAtOrNull(6) ?? '',
            'user': 'cupola@pve',
            'status': 'stopped',
            'exitstatus': 'OK',
          });
        }
        final running = task.isRunning(now);
        return data({
          ...task.row(now),
          'status': running ? 'running' : 'stopped',
          if (!running) 'exitstatus': task.outcome,
        });
      case ['tasks', final upid, 'log']:
        final task = house.task(upid);
        final lines = [
          ...?task?.log,
          if (task != null && !task.isRunning(now) && task.log.isEmpty)
            'TASK OK',
        ];
        return _lines(lines);
      case ['storage']:
        return data([
          for (final storage in house.storagesOf(node))
            if (query['content'] == null ||
                '${storage['content']}'.split(',').contains(query['content']))
              storage,
        ]);
      case ['storage', final storage, final what]:
        final row = house
            .storagesOf(node)
            .where((row) => row['storage'] == storage)
            .firstOrNull;
        if (row == null) {
          return refuse(500, "storage '$storage' does not exist");
        }
        return switch (what) {
          'status' => data(row),
          'content' => data([
            for (final volume in house.volumesOf(node.name, storage))
              if ((query['content'] == null ||
                      volume['content'] == query['content']) &&
                  (query['vmid'] == null ||
                      '${volume['vmid']}' == query['vmid']))
                volume,
          ]),
          'prunebackups' => data([
            for (final volume in house.volumesOf(node.name, storage))
              if (volume['content'] == 'backup')
                {
                  'volid': volume['volid'],
                  'vmid': volume['vmid'],
                  'type': volume['subtype'],
                  'ctime': volume['ctime'],
                  'mark': 'keep',
                },
          ]),
          'rrddata' => data(
            house.history(
              now,
              frame: query['timeframe'] ?? 'hour',
              point: (at, turn) => {
                'used': (row['used']! as int) * (0.985 + turn / 4000),
                'total': row['total'],
              },
            ),
          ),
          _ => null,
        };
      case ['storage', final storage, 'content', ...final name]:
        final id = name.join('/');
        final volume = house
            .volumesOf(node.name, storage)
            .where((row) => row['volid'] == id)
            .firstOrNull;
        return volume == null
            ? refuse(500, "volume '$id' does not exist")
            : data({...volume, 'path': '/mnt/pve/$storage/$id'});
      case ['vzdump', 'extractconfig']:
        final vmid = RegExp(
          r'-(\d+)-',
        ).firstMatch(query['volume'] ?? '')?.group(1);
        final guest = house.guest(int.tryParse(vmid ?? ''));
        return data(
          [
            for (final entry in (guest?.config ?? const {}).entries)
              '${entry.key}: ${entry.value}',
          ].join('\n'),
        );
      case ['disks', 'lvm']:
        return data({
          'leaf': 0,
          'children': [
            {
              'name': 'pve',
              'leaf': 0,
              'size': node.pool + node.disk,
              'free': 16 * 1024 * 1024 * 1024,
              'lvcount': 3,
              'children': [
                {
                  'name': '/dev/nvme0n1p3',
                  'leaf': 1,
                  'size': node.pool + node.disk,
                  'free': 16 * 1024 * 1024 * 1024,
                },
              ],
            },
          ],
        });
      case ['disks', 'smart']:
        return data(const {
          'health': 'PASSED',
          'type': 'text',
          'text':
              'SMART/Health Information (NVMe Log 0x02)\n'
              'Critical Warning:                   0x00\n'
              'Temperature:                        41 Celsius\n'
              'Available Spare:                    100%\n'
              'Percentage Used:                    4%\n'
              'Power On Hours:                     6,412\n'
              'Media and Data Integrity Errors:    0\n',
        });
      case ['apt', 'repositories']:
        return data(_repositories);
      case ['apt', 'changelog']:
        return data(
          '${query['name']} (${query['version'] ?? 'next'}) stable; '
          'urgency=medium\n\n  * fixes and small improvements\n',
        );
      case ['apt', 'history']:
        return data(const <Object?>[]);
      case ['netstat']:
        return data([
          for (final guest in house.guests)
            if (guest.node == node.name && guest.isUp)
              {
                'vmid': '${guest.vmid}',
                'dev': 'net0',
                'in': '${48 * 1024 * 1024 * (guest.vmid % 7 + 1)}',
                'out': '${19 * 1024 * 1024 * (guest.vmid % 5 + 1)}',
              },
        ]);
      case ['report']:
        return data(
          '==== general system info ====\n\n# hostname\n${node.name}\n\n'
          '# pveversion --verbose\nproxmox-ve: 9.3.0\npve-manager: 9.3.1\n',
        );
      case ['syslog']:
        return _lines([
          for (var i = 0; i < 40; i++)
            '${_stamp(now.subtract(Duration(minutes: 3 * (40 - i))))} '
                '${node.name} ${_logLines[i % _logLines.length]}',
        ]);
      case ['firewall', 'log']:
        return _lines(const ['0 5 - starting pvefw logger']);
      case ['access-log']:
        return data({
          'entries': [
            for (final (index, uri) in const [
              '/api2/json/cluster/resources',
              '/api2/json/cluster/status',
              '/api2/json/cluster/tasks',
              '/api2/json/version',
            ].indexed)
              {
                'uri': uri,
                'method': 'GET',
                'status': 200,
                'client': '192.168.1.58',
                'auth-id': 'cupola@pve!phone',
                'size': 1840,
                'time': now.millisecondsSinceEpoch ~/ 1000 - index,
              },
          ],
        });
      case ['aplinfo']:
        return data([
          for (final (template, version, section, words) in const [
            (
              'debian-13-standard_13.1-2_amd64.tar.zst',
              '13.1-2',
              'system',
              'Debian 13 Trixie (standard)',
            ),
            (
              'alpine-3.22-default_20260617_amd64.tar.xz',
              '20260617',
              'system',
              'LXC default image for alpine 3.22 (20260617)',
            ),
            (
              'ubuntu-26.04-standard_26.04-1_amd64.tar.zst',
              '26.04-1',
              'system',
              'Ubuntu 26.04 (standard)',
            ),
            (
              'debian-12-turnkey-nextcloud_18.1-1_amd64.tar.gz',
              '18.1-1',
              'turnkeylinux',
              'TurnKey Nextcloud',
            ),
          ])
            {
              'template': template,
              'package': template.split('_').first,
              'version': version,
              'section': section,
              'headline': words,
              'description': words,
              'type': 'lxc',
              'os': template.split('-').first,
              'location': 'http://download.proxmox.com/images/$template',
            },
        ]);
      case ['capabilities', 'qemu', 'cpu']:
        return data([
          for (final model in const [
            'host',
            'x86-64-v2-AES',
            'x86-64-v3',
            'kvm64',
          ])
            {'name': model, 'custom': 0, 'vendor': 'default'},
        ]);
      case ['capabilities', 'qemu', 'machines']:
        return data([
          for (final type in const ['q35', 'i440fx'])
            {'id': 'pc-$type-11.1', 'type': type, 'version': '11.1'},
        ]);
      case ['scan', ...]:
      case ['san', ...]:
      case ['replication']:
      case ['sdn', ...]:
        return data(const <Object?>[]);
      case ['ceph', ...]:
        return _noCeph();
      case ['qemu'] || ['lxc']:
        return data([
          for (final guest in house.guests)
            if (guest.node == node.name && guest.kind == parts[2])
              guest.row(now),
        ]);
    }
    if (_found(path) case (final rows?, final row?)) {
      return data(_dated(path.substring(0, path.lastIndexOf('/')), rows, row));
    }
    return path.startsWith('$here/firewall/') ? data(const <Object?>[]) : null;
  }

  NetworkReply? _readGuest(WorldPveGuest guest) {
    if (guest.node != node?.name) {
      return refuse(
        500,
        "Configuration file 'nodes/${node?.name}/"
        "${guest.isVm ? 'qemu-server' : 'lxc'}/${guest.vmid}.conf' does not "
        'exist',
      );
    }
    switch (rest) {
      case 'status/current':
        return data(guest.status(now));
      case 'config':
        return data({...guest.config, 'digest': _digest});
      case 'pending':
        return data([
          for (final entry in guest.config.entries)
            {'key': entry.key, 'value': entry.value},
          {'key': 'digest', 'value': _digest},
        ]);
      case 'snapshot':
        return data([
          ...guest.snapshots,
          {
            'name': 'current',
            'description': 'You are here!',
            'parent': ?guest.snapshots.lastOrNull?['name'],
            'running': guest.isUp ? 1 : 0,
            'digest': _digest,
          },
        ]);
      case 'rrddata':
        return data(
          house.history(
            now,
            frame: query['timeframe'] ?? 'hour',
            point: (at, turn) {
              final row = guest.row(at);
              return {
                'cpu': row['cpu'],
                'maxcpu': row['maxcpu'],
                'mem': row['mem'],
                'maxmem': row['maxmem'],
                'disk': row['disk'],
                'maxdisk': row['maxdisk'],
                'netin': guest.isUp ? 21000 + 9000 * math.sin(turn / 4) : 0,
                'netout': guest.isUp ? 14000 + 6000 * math.sin(turn / 3) : 0,
                'diskread': guest.isUp ? 3000 : 0,
                'diskwrite': guest.isUp ? 26000 + 9000 * math.sin(turn) : 0,
              };
            },
          ),
        );
      case 'interfaces':
        return data([
          if (guest.isUp)
            {
              'name': 'eth0',
              'hwaddr': _part('net0', 'hwaddr')?.toLowerCase(),
              'inet': '${_address(guest)}/24',
              'ip-addresses': [
                {
                  'ip-address': _address(guest),
                  'ip-address-type': 'inet',
                  'prefix': '24',
                },
              ],
            },
        ]);
      case 'cloudinit':
        return data([
          for (final key in const ['ciuser', 'ipconfig0', 'nameserver'])
            if (guest.config[key] case final value?)
              {'key': key, 'value': value},
        ]);
      case 'cloudinit/dump':
        return data('#cloud-config\nhostname: ${guest.name}\n');
      case 'firewall/options':
        return data(const {'enable': 1, 'digest': _digest});
      case 'firewall/log':
        return _lines(const []);
      case 'migrate':
        return data({
          'running': guest.isUp ? 1 : 0,
          'allowed_nodes': [
            for (final node in worldPveNodes)
              if (node.name != guest.node) node.name,
          ],
          'local_disks': const <Object?>[],
          'local_resources': const <Object?>[],
        });
      case 'feature':
        return data(const {
          'hasFeature': 1,
          'nodes': ['pve', 'pve2'],
        });
      case final name when name.startsWith('snapshot/'):
        return data({...guest.config, 'digest': _digest});
      case final agent when agent.startsWith('agent/'):
        return _agent(guest, agent.substring('agent/'.length));
      case final list when list.startsWith('firewall/'):
        final rows = house.lists[path] ?? const <PveMap>[];
        return data([for (final row in rows) _dated(path, rows, row)]);
    }
    return null;
  }

  static const _digest = 'da39a3ee5e6b4b0d';

  String? _part(String key, String name) =>
      RegExp('$name=([^,]+)').firstMatch('${guest?.config[key]}')?.group(1);

  static String _address(WorldPveGuest guest) =>
      '192.168.1.${guest.vmid - 80 > 0 && guest.vmid < 250 ? guest.vmid - 80 : 99}';

  NetworkReply _agent(WorldPveGuest guest, String what) {
    if (!guest.hasAgent) return refuse(500, 'QEMU guest agent is not running');
    final result = switch (what) {
      'network-get-interfaces' => [
        {
          'name': 'eth0',
          'hardware-address': _part('net0', 'virtio')?.toLowerCase(),
          'ip-addresses': [
            {
              'ip-address': _address(guest),
              'ip-address-type': 'ipv4',
              'prefix': 24,
            },
          ],
        },
      ],
      'get-osinfo' => {
        'name': 'Debian GNU/Linux',
        'pretty-name': 'Debian GNU/Linux 13 (trixie)',
        'version': '13 (trixie)',
        'kernel-release': '6.12.57+deb13-amd64',
        'machine': 'x86_64',
      },
      'get-fsinfo' => [
        {
          'name': 'sda1',
          'mountpoint': '/',
          'type': 'ext4',
          'total-bytes': guest.disk,
          'used-bytes': (guest.disk * 0.47).round(),
          'disk': const <Object?>[],
        },
      ],
      'get-timezone' => {'zone': 'CET', 'offset': 3600},
      'get-users' => [
        {
          'user': 'admin',
          'login-time':
              now.subtract(const Duration(hours: 5)).millisecondsSinceEpoch /
              1000,
        },
      ],
      'info' => {
        'version': '10.0.2',
        'supported_commands': [
          for (final name in const [
            'guest-exec',
            'guest-fstrim',
            'guest-get-osinfo',
          ])
            {'name': name, 'enabled': true},
        ],
      },
      'exec-status' => null,
      'file-read' => null,
      _ => const {},
    };
    if (what == 'exec-status') {
      return data(const {
        'exited': 1,
        'exitcode': 0,
        'out-data':
            ' 09:41:07 up 23 days,  9:02,  1 user,  load average: 0.61\n',
      });
    }
    if (what == 'file-read') {
      return data({'content': '${guest.name}\n', 'truncated': 0});
    }
    return data({'result': result});
  }

  /// One page of [rows], as `start` and `limit` ask.
  List<T> _page<T>(List<T> rows) {
    final start = int.tryParse(query['start'] ?? '') ?? 0;
    final limit = int.tryParse(query['limit'] ?? '') ?? 50;
    return rows.skip(start).take(limit <= 0 ? rows.length : limit).toList();
  }

  NetworkReply _lines(List<String> lines) => data([
    for (final (index, line) in _page(lines.indexed.toList()))
      {'n': index + 1, 't': line},
  ], total: lines.length);

  static String _stamp(DateTime at) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    String two(int number) => '$number'.padLeft(2, '0');
    final local = at.toLocal();
    return '${months[local.month - 1]} ${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
  }

  static const _logLines = [
    'pvedaemon[1187]: <cupola@pve!phone> successful auth for user',
    'pvescheduler[1322]: <root@pam> starting task',
    'chronyd[902]: Selected source 192.0.2.123',
    'systemd[1]: Starting apt-daily.service - Daily apt download activities...',
    'systemd[1]: Finished apt-daily.service - Daily apt download activities.',
    'pveproxy[1201]: worker 40122 started',
  ];

  static const _repositories = {
    'errors': <Object?>[],
    'infos': <Object?>[],
    'digest': _digest,
    'files': [
      {
        'path': '/etc/apt/sources.list.d/proxmox.sources',
        'file-type': 'sources',
        'repositories': [
          {
            'Types': ['deb'],
            'URIs': ['http://download.proxmox.com/debian/pve'],
            'Suites': ['trixie'],
            'Components': ['pve-no-subscription'],
            'Enabled': 1,
            'FileType': 'sources',
          },
        ],
      },
      {
        'path': '/etc/apt/sources.list.d/debian.sources',
        'file-type': 'sources',
        'repositories': [
          {
            'Types': ['deb'],
            'URIs': ['http://deb.debian.org/debian'],
            'Suites': ['trixie', 'trixie-updates'],
            'Components': ['main', 'contrib'],
            'Enabled': 1,
            'FileType': 'sources',
          },
        ],
      },
    ],
    'standard-repos': [
      {
        'handle': 'enterprise',
        'name': 'Enterprise',
        'description':
            'The stable repository, for who has a Proxmox subscription.',
      },
      {
        'handle': 'no-subscription',
        'name': 'No-Subscription',
        'status': 1,
        'description': 'For testing and for a household.',
      },
    ],
  };

  // ─── Writing ─────────────────────────────────────────────────────────────

  /// What was sent: the body of a POST or a PUT, the query of a DELETE.
  late final Map<String, String> sent = request.method == 'DELETE'
      ? query
      : request.headers['content-type']?.startsWith(
              'application/x-www-form-urlencoded',
            ) ??
            false
      ? request.form
      : const {};

  static const _paths = {'node', 'digest', 'delete', 'revert'};

  NetworkReply? write() {
    if (guest != null) return _writeGuest(guest!);
    final verb = request.method;
    if (node case final node?) {
      switch (parts.skip(2).toList()) {
        case ['termproxy']:
          return _console(node.name, _shellPort, 'vncshell');
        case ['status']:
          return data(null);
        case [final kind && ('qemu' || 'lxc')] when verb == 'POST':
          return _createGuest(node.name, isVm: kind == 'qemu');
        case ['vzdump']:
          return data(_backUp(node.name));
        case ['tasks', final upid]:
          final task = house.task(upid);
          if (task != null && task.isRunning(now)) house.tasks.remove(task);
          return data(null);
        case ['storage', final storage, 'content', ...final name]
            when name.isNotEmpty:
          final volumes = house.volumesOf(node.name, storage);
          final id = name.join('/');
          if (verb == 'DELETE') {
            volumes.removeWhere((row) => row['volid'] == id);
            return data(_task('imgdel', id: '', node: node.name));
          }
          for (final row in volumes) {
            if (row['volid'] == id) row.addAll(sent);
          }
          return data(null);
        case ['storage', final storage, final what]
            when what == 'download-url' || what == 'upload':
          final file = sent['filename'] ?? 'uploaded.iso';
          final content = sent['content'] ?? 'iso';
          house.volumesOf(node.name, storage).add({
            'volid': '$storage:$content/$file',
            'content': content,
            'format': content == 'iso' ? 'iso' : 'tzst',
            'size': 812 * 1024 * 1024,
            'ctime': now.millisecondsSinceEpoch ~/ 1000,
          });
          return data(_task('download', id: file, node: node.name));
        case ['aplinfo']:
          final storage = sent['storage'] ?? 'local';
          house.volumesOf(node.name, storage).add({
            'volid': '$storage:vztmpl/${sent['template']}',
            'content': 'vztmpl',
            'format': 'tzst',
            'size': 126 * 1024 * 1024,
            'ctime': now.millisecondsSinceEpoch ~/ 1000,
          });
          return data(_task('download', node: node.name));
        case ['services', final service, final what]:
          final up = what != 'stop';
          for (final row in house.lists['/nodes/${node.name}/services']!) {
            if (row['service'] == service) {
              row['state'] = up ? 'running' : 'dead';
              row['active-state'] = up ? 'active' : 'inactive';
            }
          }
          return data(_task('srv$what', id: service, node: node.name));
        case ['startall' || 'stopall' || 'suspendall' || 'migrateall']:
          for (final guest in house.guests) {
            if (guest.node != node.name || guest.isTemplate) continue;
            switch (parts[2]) {
              case 'startall' when '${guest.config['onboot']}' == '1':
                if (!guest.isUp) guest.start(now);
              case 'stopall':
                guest.stop();
            }
          }
          return data(_task(parts[2], node: node.name));
        case ['apt', 'update'] when verb == 'POST':
          return data(_task('aptupdate', node: node.name));
        case ['ceph', ...]:
          return _noCeph();
      }
    }
    if (parts.contains('bulk-action')) {
      final asked = {
        ...?request.uri.queryParametersAll['vms'],
        ..._repeated('vms'),
      };
      for (final guest in house.guests) {
        if (guest.isTemplate) continue;
        if (asked.isNotEmpty && !asked.contains('${guest.vmid}')) continue;
        switch (parts.last) {
          case 'start':
            if (!guest.isUp) guest.start(now);
          case 'shutdown':
            guest.stop();
          case 'suspend':
            if (guest.isUp && guest.isVm) guest.state = 'paused';
        }
      }
      return data(_task('bulk${parts.last}'));
    }
    return _keep(verb);
  }

  /// Every value of a key sent more than once, as Proxmox takes a list.
  List<String> _repeated(String key) => [
    for (final pair in request.body.split('&'))
      if (pair.startsWith('$key='))
        Uri.decodeQueryComponent(pair.substring(key.length + 1)),
  ];

  String _task(String type, {String id = '', String node = 'pve'}) =>
      house.run(type, now, node: node, id: id);

  NetworkReply _console(String node, int port, String type, {String id = ''}) =>
      data({
        'port': '$port',
        'ticket': 'PVEVNC:65A1B2C3::demo',
        'user': 'cupola@pve!phone',
        'upid': _task(type, id: id, node: node),
        if (port == _screenPort) 'password': 'demo1234',
      });

  /// Adds, changes or takes away a row of a list, or changes a settings page,
  /// by the path alone: what a list is called in Proxmox is where it is.
  NetworkReply _keep(String verb) {
    if (verb != 'POST') {
      if (_found(path) case (final rows?, final row?) when _isPlaced(path)) {
        return _keepPlaced(verb, rows, row);
      }
    }
    if (verb == 'PUT') {
      final settings =
          house.settings[path] ?? (_rowAt(path) == null ? {} : null);
      if (settings != null) {
        _merge(settings, sent);
        house.settings[path] = settings;
        return data(null);
      }
      if (path == '/access/acl') {
        _acl();
        return data(null);
      }
      _merge(_rowAt(path)!, sent);
      return data(null);
    }
    if (verb == 'DELETE') {
      final (rows, row) = _found(path);
      if (rows != null && row != null) rows.remove(row);
      return data(null);
    }
    final key = _idKeys.entries
        .where((entry) => RegExp(entry.key).hasMatch(path))
        .firstOrNull
        ?.value;
    // A thing to do rather than one to keep: a test, an unlock.
    if (key == null) return data(null);
    final rows = house.lists.putIfAbsent(path, () => []);
    if (key == 'pos') {
      rows.insert(0, {...sent, 'enable': sent['enable'] ?? '0'});
      _number(rows);
      return data(null);
    }
    // A new token is named by the path and answered with its secret.
    if (key == 'tokenid') return data(null);
    final id = sent[key] ?? '${path.split('/').last}-${rows.length + 1}';
    if (rows.any((row) => row[key] == id)) {
      return refuse(500, "'$id' already exists");
    }
    rows.add({...sent, key: id});
    return data(null);
  }

  void _acl() {
    final rows = house.lists['/access/acl']!;
    for (final (kind, key) in const [
      ('user', 'users'),
      ('group', 'groups'),
      ('token', 'tokens'),
    ]) {
      for (final who in (sent[key] ?? '').split(',')) {
        if (who.isEmpty) continue;
        for (final role in (sent['roles'] ?? '').split(',')) {
          rows.removeWhere(
            (row) =>
                row['path'] == sent['path'] &&
                row['ugid'] == who &&
                row['roleid'] == role,
          );
          if (sent['delete'] == '1') continue;
          rows.add({
            'path': sent['path'],
            'type': kind,
            'ugid': who,
            'roleid': role,
            'propagate': sent['propagate'] ?? '1',
          });
        }
      }
    }
  }

  static void _merge(PveMap row, Map<String, String> sent) {
    for (final gone in (sent['delete'] ?? '').split(',')) {
      row.remove(gone);
    }
    for (final entry in sent.entries) {
      if (!_paths.contains(entry.key)) row[entry.key] = entry.value;
    }
  }

  PveMap? _rowAt(String path) => _found(path).$2;

  /// [row] with the digest of its list, where a row is named by its place.
  PveMap _dated(String list, List<PveMap> rows, PveMap row) =>
      _keyOf(list) == 'pos' ? {...row, 'digest': _digestOf(rows)} : row;

  /// Whether [path] names a row by its place in its list.
  static bool _isPlaced(String path) =>
      _keyOf(path.substring(0, path.lastIndexOf('/'))) == 'pos';

  static String _digestOf(List<PveMap> rows) =>
      '$rows'.hashCode.toRadixString(16);

  static void _number(List<PveMap> rows) {
    for (final (index, row) in rows.indexed) {
      row['pos'] = index;
    }
  }

  /// A rule changed, moved or taken away by its place, or refused when the
  /// list is not the one the caller read.
  NetworkReply _keepPlaced(String verb, List<PveMap> rows, PveMap row) {
    if (sent['digest'] case final digest? when digest != _digestOf(rows)) {
      return refuse(
        500,
        'detected modified configuration - file changed by other user? '
        'Try again.',
      );
    }
    if (verb == 'DELETE') {
      rows.remove(row);
    } else if (int.tryParse(sent['moveto'] ?? '') case final to?) {
      // It lands before the row that has the place now.
      final from = rows.indexOf(row);
      rows
        ..insert(to.clamp(0, rows.length), row)
        ..removeAt(to <= from ? from + 1 : from);
    } else {
      _merge(row, sent);
    }
    _number(rows);
    return data(null);
  }

  /// The list [path] ends inside of, and its row there.
  (List<PveMap>?, PveMap?) _found(String path) {
    for (final entry in house.lists.entries) {
      if (!path.startsWith('${entry.key}/')) continue;
      final id = path.substring(entry.key.length + 1);
      for (final row in entry.value) {
        final key = _keyOf(entry.key);
        if (key != null && '${row[key]}' == id) return (entry.value, row);
      }
    }
    return (null, null);
  }

  static String? _keyOf(String list) => _idKeys.entries
      .where((entry) => RegExp(entry.key).hasMatch(list))
      .firstOrNull
      ?.value;

  /// Which key names a row of a list, by the path of the list.
  static const _idKeys = {
    r'^/storage$': 'storage',
    r'^/pools$': 'poolid',
    r'^/access/users$': 'userid',
    r'/token$': 'tokenid',
    r'^/access/groups$': 'groupid',
    r'^/access/roles$': 'roleid',
    r'^/access/domains$': 'realm',
    r'^/access/tfa/[^/]+$': 'id',
    r'^/cluster/backup$': 'id',
    r'^/cluster/jobs/realm-sync$': 'id',
    r'^/cluster/ha/resources$': 'sid',
    r'^/cluster/ha/rules$': 'rule',
    r'^/cluster/replication$': 'id',
    r'^/cluster/mapping/\w+$': 'id',
    r'^/cluster/metrics/server$': 'id',
    r'^/cluster/acme/plugins$': 'plugin',
    r'^/cluster/notifications/matchers$': 'name',
    r'^/cluster/notifications/targets$': 'name',
    r'^/cluster/qemu/custom-cpu-models$': 'cputype',
    r'^/cluster/sdn/zones$': 'zone',
    r'^/cluster/sdn/vnets$': 'vnet',
    r'^/cluster/sdn/controllers$': 'controller',
    r'^/cluster/sdn/dns$': 'dns',
    r'^/cluster/sdn/ipams$': 'ipam',
    r'/firewall/aliases$': 'name',
    r'/firewall/ipset$': 'name',
    r'/firewall/groups$': 'group',
    r'/firewall/(rules|groups/[^/]+)$': 'pos',
    r'/firewall/ipset/[^/]+$': 'cidr',
    r'^/nodes/[^/]+/network$': 'iface',
  };

  NetworkReply _createGuest(String node, {required bool isVm}) {
    final vmid = int.tryParse(sent['vmid'] ?? '');
    if (vmid == null) return refuse(400, 'Parameter verification failed.');
    if (house.guest(vmid) case final held?) {
      if (sent['force'] != '1') {
        return refuse(500, 'unable to create VM $vmid - it already exists');
      }
      house.guests.remove(held);
    }
    final config = <String, Object?>{
      for (final entry in sent.entries)
        if (!const {
          'vmid',
          'node',
          'start',
          'storage',
          'ostemplate',
          'archive',
          'password',
          'force',
          'unique',
        }.contains(entry.key))
          entry.key: _onDisk(entry.value, vmid),
    };
    final guest = WorldPveGuest(vmid, node, config, isVm: isVm, diskShare: 0.2);
    if (sent['start'] == '1') guest.start(now);
    house.guests.add(guest);
    return data(_task(isVm ? 'qmcreate' : 'vzcreate', id: '$vmid', node: node));
  }

  /// `local-lvm:32` as the line of a disk that was made.
  static String _onDisk(String value, int vmid) => value.replaceFirstMapped(
    RegExp(r'^([\w-]+):(\d+)(?=,|$)'),
    (match) => '${match[1]}:vm-$vmid-disk-0,size=${match[2]}G',
  );

  String _backUp(String node) {
    final wanted = (sent['vmid'] ?? '').split(',');
    final storage = sent['storage'] ?? 'nas';
    for (final guest in house.guests) {
      if (guest.node != node || !wanted.contains('${guest.vmid}')) continue;
      final at = now.toLocal();
      String two(int number) => '$number'.padLeft(2, '0');
      house.volumesOf(node, storage).insert(0, {
        'volid':
            '$storage:backup/vzdump-${guest.kind}-${guest.vmid}-${at.year}_'
            '${two(at.month)}_${two(at.day)}-${two(at.hour)}_'
            '${two(at.minute)}_${two(at.second)}.'
            '${guest.isVm ? 'vma' : 'tar'}.zst',
        'content': 'backup',
        'subtype': guest.kind,
        'format': guest.isVm ? 'vma.zst' : 'tar.zst',
        'vmid': guest.vmid,
        'size': guest.disk ~/ 9,
        'ctime': now.millisecondsSinceEpoch ~/ 1000,
        'notes': guest.name,
        'protected': 0,
      });
    }
    return house.run(
      'vzdump',
      now,
      node: node,
      id: wanted.length == 1 ? wanted.first : '',
      took: const Duration(seconds: 12),
      log: [
        'INFO: starting new backup job: vzdump ${wanted.join(' ')} '
            '--storage $storage --mode ${sent['mode'] ?? 'snapshot'}',
        'INFO: Backup job finished successfully',
        'TASK OK',
      ],
    );
  }

  NetworkReply? _writeGuest(WorldPveGuest guest) {
    final id = '${guest.vmid}';
    final kind = guest.isVm ? 'qm' : 'vz';
    String task(String type) => _task(type, id: id, node: guest.node);
    switch ((request.method, rest)) {
      case ('DELETE', ''):
        if (guest.isUp) {
          return refuse(500, 'VM $id is running - destroy failed');
        }
        house.guests.remove(guest);
        return data(task('${kind}destroy'));
      case ('POST', 'termproxy'):
        return _console(guest.node, _shellPort, 'vncproxy', id: id);
      case ('POST', 'vncproxy'):
        return _console(guest.node, _screenPort, 'vncproxy', id: id);
      case ('POST', final verb) when verb.startsWith('status/'):
        final what = verb.substring('status/'.length);
        if (what == 'start' && guest.isUp) {
          return refuse(500, 'VM $id already running');
        }
        switch (what) {
          case 'start' || 'reboot' || 'reset':
            guest.start(now);
          case 'resume':
            guest.state = 'running';
          case 'stop' || 'shutdown':
            guest.stop();
          case 'suspend' when sent['todisk'] == '1':
            guest
              ..stop()
              ..state = 'suspended';
          case 'suspend':
            guest.state = 'paused';
        }
        return data(task('$kind$what'));
      case (_, 'config'):
        _merge(guest.config, {
          for (final entry in sent.entries)
            entry.key: _onDisk(entry.value, guest.vmid),
        });
        return data(request.method == 'POST' ? task('qmconfig') : null);
      case ('PUT', 'resize'):
        final disk = sent['disk'];
        final size = sent['size'] ?? '';
        if (disk != null && guest.config[disk] is String) {
          final line = '${guest.config[disk]}';
          final was = int.tryParse(
            RegExp(r'size=(\d+)G').firstMatch(line)?.group(1) ?? '',
          );
          final said = int.tryParse(size.replaceAll(RegExp(r'\D'), '')) ?? 0;
          final next = size.startsWith('+') ? (was ?? 0) + said : said;
          guest.config[disk] = line.replaceFirst(
            RegExp(r'size=\d+G'),
            'size=${next}G',
          );
        }
        return data(task('resize'));
      case ('POST', 'snapshot'):
        guest.snapshots.add({
          'name': sent['snapname'] ?? 'snapshot',
          'description': sent['description'] ?? '',
          'snaptime': now.millisecondsSinceEpoch ~/ 1000,
          'vmstate': int.tryParse(sent['vmstate'] ?? '') ?? 0,
          'parent': ?guest.snapshots.lastOrNull?['name'],
        });
        return data(task('${kind}snapshot'));
      case (final verb, final path) when path.startsWith('snapshot/'):
        final name = parts[5];
        if (verb == 'DELETE') {
          guest.snapshots.removeWhere((row) => row['name'] == name);
          return data(task('${kind}delsnapshot'));
        }
        if (verb == 'PUT') {
          for (final row in guest.snapshots) {
            if (row['name'] == name) row.addAll(sent);
          }
          return data(null);
        }
        return data(task('${kind}rollback'));
      case ('POST', 'clone'):
        final newId = int.tryParse(sent['newid'] ?? '') ?? house.nextId;
        final name = sent[guest.isVm ? 'name' : 'hostname'];
        house.guests.add(
          WorldPveGuest(
            newId,
            sent['target'] ?? guest.node,
            {
              ...guest.config,
              guest.isVm ? 'name' : 'hostname': name ?? '${guest.name}-copy',
            }..remove('template'),
            isVm: guest.isVm,
            diskShare: guest.diskShare,
          ),
        );
        return data(task('${kind}clone'));
      case ('POST', 'template'):
        guest.config['template'] = 1;
        return data(null);
      case ('POST', 'migrate'):
        guest.node = sent['target'] ?? guest.node;
        return data(_task('${kind}migrate', id: id, node: node!.name));
      case ('POST', 'monitor'):
        return data(
          sent['command'] == 'info status' ? 'VM status: ${guest.state}' : '',
        );
      case ('POST', final agent) when agent.startsWith('agent/'):
        if (!guest.hasAgent) {
          return refuse(500, 'QEMU guest agent is not running');
        }
        return data(
          agent == 'agent/exec' ? const {'pid': 4242} : const {'result': {}},
        );
      case (final verb, final path) when path.startsWith('firewall/'):
        return _keep(verb);
      case ('POST', 'move_disk' || 'move_volume' || 'remote_migrate'):
        return data(task('${kind}move'));
    }
    return data(null);
  }
}
