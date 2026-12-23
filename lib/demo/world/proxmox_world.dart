/// The household's Proxmox cluster, `home`: two nodes, what runs on them, and
/// everything the visitor changes there (`fakes/proxmox_fake.dart`).
///
/// A house of its own machines rather than the demo's other services drawn
/// again: Home Assistant, a Docker host, a password vault whose backup failed
/// last night, a Windows that is off, a template.
library;

import 'dart:math' as math;

/// Proxmox's own shape of a row.
typedef PveMap = Map<String, Object?>;

const _gb = 1024 * 1024 * 1024;

/// A node of the cluster.
class WorldPveNode {
  const WorldPveNode(
    this.name, {
    required this.address,
    required this.model,
    required this.threads,
    required this.cores,
    required this.memory,
    required this.disk,
    required this.pool,
    required this.load,
    required this.up,
  });

  final String name;
  final String address;
  final String model;
  final int threads;
  final int cores;

  /// In bytes, and so are [disk], its root, and [pool], its `local-lvm`.
  final int memory;
  final int disk;
  final int pool;

  /// The share of its processor in use, about which it wanders.
  final double load;
  final Duration up;
}

const worldPveNodes = [
  WorldPveNode(
    'pve',
    address: '192.168.1.10',
    model: '12th Gen Intel(R) Core(TM) i5-12500T',
    threads: 12,
    cores: 6,
    memory: 64 * _gb,
    disk: 94 * _gb,
    pool: 794 * _gb,
    load: 0.17,
    up: Duration(days: 41, hours: 6),
  ),
  WorldPveNode(
    'pve2',
    address: '192.168.1.11',
    model: 'Intel(R) N100',
    threads: 4,
    cores: 4,
    memory: 16 * _gb,
    disk: 68 * _gb,
    pool: 337 * _gb,
    load: 0.08,
    up: Duration(days: 41, hours: 5),
  ),
];

/// A VM or a container, as it stands now.
class WorldPveGuest {
  WorldPveGuest(
    this.vmid,
    this.node,
    this.config, {
    required this.isVm,
    this.state = 'stopped',
    this.startedAt,
    this.load = 0,
    this.memoryShare = 0,
    this.diskShare = 0,
  });

  final int vmid;
  String node;
  final bool isVm;

  /// `running`, `paused`, `suspended` or `stopped`.
  String state;
  DateTime? startedAt;
  double load;
  double memoryShare;

  /// The share of its disk a container fills. A VM's is not Proxmox's to know.
  double diskShare;

  /// Its file under `/etc/pve`, key by key.
  final PveMap config;

  /// Newest last, each a row of the snapshot list.
  final List<PveMap> snapshots = [];

  String get kind => isVm ? 'qemu' : 'lxc';
  String get path => '/nodes/$node/$kind/$vmid';
  String get name =>
      '${config[isVm ? 'name' : 'hostname'] ?? (isVm ? 'VM $vmid' : 'CT$vmid')}';
  bool get isTemplate => '${config['template'] ?? 0}' == '1';
  bool get isUp => state == 'running' || state == 'paused';
  bool get hasAgent => isUp && isVm && '${config['agent']}'.startsWith('1');

  int get threads =>
      (int.tryParse('${config['cores'] ?? 1}') ?? 1) *
      (int.tryParse('${config['sockets'] ?? 1}') ?? 1);
  int get memory =>
      (int.tryParse('${config['memory'] ?? 512}') ?? 512) * 1024 * 1024;

  /// The size of its first disk, read off its line.
  int get disk {
    final line = '${config['scsi0'] ?? config['sata0'] ?? config['rootfs']}';
    final size = RegExp(r'size=(\d+)G').firstMatch(line);
    return (int.tryParse(size?.group(1) ?? '') ?? 8) * _gb;
  }

  void start(DateTime now) {
    state = 'running';
    startedAt = now;
    if (load == 0) load = 0.03;
    if (memoryShare == 0) memoryShare = 0.32;
  }

  void stop() {
    state = 'stopped';
    startedAt = null;
  }

  PveMap row(DateTime now) => {
    'id': '$kind/$vmid',
    'type': kind,
    'vmid': vmid,
    'name': name,
    'node': node,
    'status': isUp ? 'running' : 'stopped',
    'template': isTemplate ? 1 : 0,
    'uptime': _uptime(now),
    'cpu': _cpu(now),
    'maxcpu': threads,
    'mem': _mem,
    'maxmem': memory,
    'disk': isVm || !isUp ? 0 : (disk * diskShare).round(),
    'maxdisk': disk,
    'netin': isUp ? 48 * 1024 * 1024 * (vmid % 7 + 1) : 0,
    'netout': isUp ? 19 * 1024 * 1024 * (vmid % 5 + 1) : 0,
    'diskread': isUp ? 811 * 1024 * 1024 : 0,
    'diskwrite': isUp ? 1290 * 1024 * 1024 : 0,
    if (state == 'suspended') 'lock': 'suspended',
    'tags': ?config['tags'],
  };

  PveMap status(DateTime now) => {
    ...row(now),
    'cpus': threads,
    'ha': const {'managed': 0},
    if (isVm) 'qmpstatus': state == 'suspended' ? 'stopped' : state,
    if (isVm && isUp) 'running-qemu': '11.1.3',
    if (isVm && isUp) 'running-machine': 'pc-q35-11.1+pve0',
    if (isVm && '${config['agent']}'.startsWith('1')) 'agent': 1,
    if (config.containsKey('serial0')) 'serial': 1,
    if (!isVm) 'swap': 0,
    if (!isVm) 'maxswap': 512 * 1024 * 1024,
  }..removeWhere((key, _) => key == 'id' || key == 'node');

  int _uptime(DateTime now) => switch (startedAt) {
    final started? when isUp => math.max(0, now.difference(started).inSeconds),
    _ => 0,
  };

  double _cpu(DateTime now) =>
      state == 'running' ? _wander(load, now, vmid) : 0;
  int get _mem => isUp ? (memory * memoryShare).round() : 0;
}

/// A figure that moves a little round [value], the same at the same moment.
double _wander(double value, DateTime now, int seed) {
  final turn = now.millisecondsSinceEpoch / 1000 / 37 + seed;
  return value * (1 + 0.18 * math.sin(turn) + 0.09 * math.sin(turn * 2.7));
}

/// A task: what a write to Proxmox starts and answers the name of.
class WorldPveTask {
  WorldPveTask({
    required this.node,
    required this.type,
    required this.startedAt,
    required this.took,
    this.id = '',
    this.user = 'root@pam',
    this.outcome = 'OK',
    this.log = const [],
  });

  final String node;
  final String type;
  final String id;
  final String user;
  final DateTime startedAt;
  final Duration took;
  final String outcome;
  final List<String> log;

  late final String upid = [
    'UPID',
    node,
    _hex(0x1a2b + startedAt.millisecond * 7 + type.length),
    _hex(startedAt.millisecondsSinceEpoch ~/ 10 & 0xffffff),
    _hex(startedAt.millisecondsSinceEpoch ~/ 1000),
    type,
    id,
    user,
    '',
  ].join(':');

  static String _hex(int number) =>
      number.toRadixString(16).toUpperCase().padLeft(8, '0');

  DateTime get endedAt => startedAt.add(took);
  bool isRunning(DateTime now) => endedAt.isAfter(now);

  PveMap row(DateTime now) => {
    'upid': upid,
    'node': node,
    'type': type,
    'id': id,
    'user': user.split('!').first,
    if (user.contains('!')) 'tokenid': user.split('!').last,
    'starttime': startedAt.millisecondsSinceEpoch ~/ 1000,
    if (!isRunning(now)) 'endtime': endedAt.millisecondsSinceEpoch ~/ 1000,
    if (!isRunning(now)) 'status': outcome,
  };
}

/// The cluster as it stands: written once from the household, then changed by
/// whoever works on it.
class WorldPveHouse {
  WorldPveHouse(DateTime now)
    : guests = _guests(now),
      tasks = _tasks(now),
      lists = _lists(now),
      settings = _settings() {
    volumes = _volumes(now);
  }

  final List<WorldPveGuest> guests;

  /// Newest first.
  final List<WorldPveTask> tasks;

  /// What a storage holds, by `storage` or, for a storage each node has its
  /// own of, by `node/storage`.
  late final Map<String, List<PveMap>> volumes;

  /// The lists of the administration, by the path they are read at.
  final Map<String, List<PveMap>> lists;

  /// The settings that are one row, by the path they are read at.
  final Map<String, PveMap> settings;

  WorldPveGuest? guest(int? vmid) =>
      guests.where((guest) => guest.vmid == vmid).firstOrNull;

  int get nextId {
    var id = 100;
    while (guest(id) != null) {
      id++;
    }
    return id;
  }

  /// Starts a task that ends well a few seconds from [now].
  String run(
    String type,
    DateTime now, {
    required String node,
    String id = '',
    List<String> log = const [],
    Duration took = const Duration(seconds: 4),
  }) {
    final task = WorldPveTask(
      node: node,
      type: type,
      id: id,
      user: 'cupola@pve!phone',
      startedAt: now,
      took: took,
      log: log,
    );
    tasks.insert(0, task);
    return task.upid;
  }

  WorldPveTask? task(String upid) =>
      tasks.where((task) => task.upid == upid).firstOrNull;

  // ─── What the cluster says of itself ─────────────────────────────────────

  List<PveMap> resources(DateTime now) => [
    for (final guest in guests) guest.row(now),
    for (final node in worldPveNodes) nodeRow(node, now),
    for (final node in worldPveNodes)
      for (final storage in storagesOf(node))
        {
          'id': 'storage/${node.name}/${storage['storage']}',
          'type': 'storage',
          'node': node.name,
          'storage': storage['storage'],
          'plugintype': storage['type'],
          'content': storage['content'],
          'shared': storage['shared'],
          'status': 'available',
          'disk': storage['used'],
          'maxdisk': storage['total'],
        },
  ];

  PveMap nodeRow(WorldPveNode node, DateTime now) => {
    'id': 'node/${node.name}',
    'type': 'node',
    'node': node.name,
    'status': 'online',
    'level': '',
    'cpu': _wander(node.load, now, node.threads),
    'maxcpu': node.threads,
    'mem': _memoryOf(node),
    'maxmem': node.memory,
    'disk': (node.disk * 0.23).round(),
    'maxdisk': node.disk,
    'uptime': node.up.inSeconds,
  };

  int _memoryOf(WorldPveNode node) =>
      guests
          .where((guest) => guest.node == node.name)
          .fold(0, (sum, guest) => sum + guest._mem) +
      (node.memory * 0.06).round();

  PveMap nodeStatus(WorldPveNode node, DateTime now) {
    final used = _memoryOf(node);
    final cpu = _wander(node.load, now, node.threads);
    return {
      'uptime': node.up.inSeconds,
      'cpu': cpu,
      'wait': 0.002,
      'pveversion': 'pve-manager/9.3.1/4cbab754a7da645d',
      'kversion': 'Linux 6.17.9-1-pve #1 SMP PREEMPT_DYNAMIC',
      'current-kernel': const {
        'release': '6.17.9-1-pve',
        'version': '#1 SMP PREEMPT_DYNAMIC',
        'machine': 'x86_64',
        'sysname': 'Linux',
      },
      'boot-info': const {'mode': 'efi', 'secureboot': 0},
      'memory': {
        'total': node.memory,
        'used': used,
        'free': node.memory - used,
        'available': node.memory - used,
      },
      'swap': const {'total': 8 * _gb, 'used': 0, 'free': 8 * _gb},
      'rootfs': {
        'total': node.disk,
        'used': (node.disk * 0.23).round(),
        'free': (node.disk * 0.77).round(),
        'avail': (node.disk * 0.72).round(),
      },
      'loadavg': [
        (cpu * node.threads).toStringAsFixed(2),
        (node.load * node.threads).toStringAsFixed(2),
        (node.load * node.threads * 0.9).toStringAsFixed(2),
      ],
      'cpuinfo': {
        'model': node.model,
        'cpus': node.threads,
        'cores': node.cores,
        'sockets': 1,
        'hvm': '1',
      },
      'ksm': const {'shared': 0},
    };
  }

  /// The storages of [node], as it lists them.
  List<PveMap> storagesOf(WorldPveNode node) => [
    for (final storage in lists['/storage']!)
      if (_isOn(storage, node.name))
        switch (storage['storage']) {
          'local' => _storage(storage, node.disk, 0.23),
          'local-lvm' => _storage(
            storage,
            node.pool,
            node.name == 'pve' ? 0.58 : 0.31,
          ),
          'nas' => _storage(storage, 14 * 1024 * _gb, 0.72),
          _ => _storage(storage, 400 * _gb, 0.02),
        },
  ];

  static bool _isOn(PveMap storage, String node) {
    final nodes = '${storage['nodes'] ?? ''}';
    return nodes.isEmpty || nodes.split(',').contains(node);
  }

  static PveMap _storage(PveMap storage, int total, double share) => {
    'storage': storage['storage'],
    'type': storage['type'],
    'content': storage['content'],
    'shared': const {'nfs', 'cifs', 'pbs'}.contains(storage['type']) ? 1 : 0,
    'active': 1,
    'enabled': 1,
    'total': total,
    'used': (total * share).round(),
    'avail': (total * (1 - share)).round(),
    'used_fraction': share,
  };

  /// The volumes of [storage] as [node] sees them.
  List<PveMap> volumesOf(String node, String storage) => volumes.putIfAbsent(
    storage == 'nas' ? storage : '$node/$storage',
    () => [],
  );

  /// A point a minute, or as far apart as [frame] asks: what the graphs read.
  List<PveMap> history(
    DateTime now, {
    required String frame,
    required PveMap Function(DateTime at, double turn) point,
  }) {
    final step = switch (frame) {
      'day' => const Duration(minutes: 30),
      'week' => const Duration(hours: 3),
      'month' => const Duration(hours: 12),
      'year' => const Duration(days: 7),
      _ => const Duration(minutes: 1),
    };
    return [
      for (var i = 59; i >= 0; i--)
        {
          'time': now.subtract(step * i).millisecondsSinceEpoch ~/ 1000,
          ...point(now.subtract(step * i), 60.0 - i),
        },
    ];
  }

  // ─── What the household has ──────────────────────────────────────────────

  static List<WorldPveGuest> _guests(DateTime now) => [
    WorldPveGuest(
        100,
        'pve',
        {
          'name': 'home-assistant',
          'description': 'Home Assistant OS, with the Zigbee stick',
          'tags': 'home',
          'ostype': 'l26',
          'machine': 'q35',
          'bios': 'ovmf',
          'cpu': 'host',
          'cores': 2,
          'memory': '4096',
          'balloon': 2048,
          'agent': '1',
          'onboot': 1,
          'startup': 'order=1',
          'boot': 'order=scsi0',
          'scsihw': 'virtio-scsi-single',
          'efidisk0': 'local-lvm:vm-100-disk-0,efitype=4m,size=4M',
          'scsi0':
              'local-lvm:vm-100-disk-1,discard=on,iothread=1,size=32G,ssd=1',
          'net0': 'virtio=BC:24:11:2E:6F:01,bridge=vmbr0,firewall=1',
          'usb0': 'host=10c4:ea60',
          'vmgenid': '5d0f6c1e-6f0b-4a4a-9d5e-0f5c1b1b8a11',
        },
        isVm: true,
        state: 'running',
        startedAt: now.subtract(const Duration(days: 12, hours: 3)),
        load: 0.04,
        memoryShare: 0.61,
      )
      ..snapshots.add({
        'name': 'before-2026-12',
        'description': 'Before the December update',
        'snaptime': _seconds(now.subtract(const Duration(days: 12, hours: 4))),
        'vmstate': 0,
      }),
    WorldPveGuest(
      101,
      'pve',
      {
        'hostname': 'adguard',
        'tags': 'network',
        'ostype': 'debian',
        'arch': 'amd64',
        'cores': 1,
        'memory': 512,
        'swap': 512,
        'unprivileged': 1,
        'features': 'nesting=1',
        'onboot': 1,
        'startup': 'order=1',
        'rootfs': 'local-lvm:vm-101-disk-0,size=4G',
        'net0':
            'name=eth0,bridge=vmbr0,firewall=1,gw=192.168.1.1,'
            'hwaddr=BC:24:11:2E:6F:02,ip=192.168.1.53/24,type=veth',
      },
      isVm: false,
      state: 'running',
      startedAt: now.subtract(const Duration(days: 41, hours: 5)),
      load: 0.01,
      memoryShare: 0.28,
      diskShare: 0.41,
    ),
    WorldPveGuest(
      102,
      'pve',
      {
        'name': 'docker',
        'tags': 'docker;media',
        'ostype': 'l26',
        'machine': 'q35',
        'cpu': 'host',
        'cores': 8,
        'memory': '24576',
        'agent': '1,fstrim_cloned_disks=1',
        'onboot': 1,
        'boot': 'order=scsi0',
        'scsihw': 'virtio-scsi-single',
        'scsi0':
            'local-lvm:vm-102-disk-0,discard=on,iothread=1,size=200G,ssd=1',
        'net0': 'virtio=BC:24:11:2E:6F:03,bridge=vmbr0',
        'ide2': 'local-lvm:vm-102-cloudinit,media=cdrom',
        'ciuser': 'admin',
        'ipconfig0': 'ip=192.168.1.20/24,gw=192.168.1.1',
        'serial0': 'socket',
      },
      isVm: true,
      state: 'running',
      startedAt: now.subtract(const Duration(days: 23, hours: 9)),
      load: 0.22,
      memoryShare: 0.74,
    ),
    WorldPveGuest(
      103,
      'pve2',
      {
        'hostname': 'vaultwarden',
        'tags': 'home',
        'ostype': 'debian',
        'arch': 'amd64',
        'cores': 1,
        'memory': 1024,
        'swap': 512,
        'unprivileged': 1,
        'features': 'nesting=1',
        'onboot': 1,
        'rootfs': 'local-lvm:vm-103-disk-0,size=8G',
        'net0':
            'name=eth0,bridge=vmbr0,hwaddr=BC:24:11:2E:6F:04,ip=dhcp,type=veth',
      },
      isVm: false,
      state: 'running',
      startedAt: now.subtract(const Duration(days: 41, hours: 4)),
      load: 0.01,
      memoryShare: 0.22,
      diskShare: 0.34,
    ),
    WorldPveGuest(
      104,
      'pve2',
      {
        'hostname': 'paperless',
        'tags': 'home',
        'ostype': 'debian',
        'arch': 'amd64',
        'cores': 2,
        'memory': 3072,
        'swap': 512,
        'unprivileged': 1,
        'features': 'nesting=1',
        'onboot': 1,
        'rootfs': 'local-lvm:vm-104-disk-0,size=24G',
        'net0':
            'name=eth0,bridge=vmbr0,hwaddr=BC:24:11:2E:6F:05,ip=dhcp,type=veth',
      },
      isVm: false,
      state: 'running',
      startedAt: now.subtract(const Duration(days: 8, hours: 2)),
      load: 0.06,
      memoryShare: 0.55,
      diskShare: 0.62,
    ),
    WorldPveGuest(105, 'pve', {
      'name': 'windows-11',
      'tags': 'desktop',
      'ostype': 'win11',
      'machine': 'q35',
      'bios': 'ovmf',
      'cpu': 'host',
      'cores': 6,
      'memory': '16384',
      'agent': '1',
      'boot': 'order=scsi0',
      'scsihw': 'virtio-scsi-single',
      'efidisk0': 'local-lvm:vm-105-disk-0,efitype=4m,size=4M',
      'tpmstate0': 'local-lvm:vm-105-disk-1,size=4M,version=v2.0',
      'scsi0': 'local-lvm:vm-105-disk-2,discard=on,iothread=1,size=128G,ssd=1',
      'net0': 'virtio=BC:24:11:2E:6F:06,bridge=vmbr0',
    }, isVm: true),
    WorldPveGuest(9000, 'pve', {
      'name': 'debian-13-cloud',
      'ostype': 'l26',
      'template': 1,
      'cores': 2,
      'memory': '2048',
      'agent': '1',
      'boot': 'order=scsi0',
      'scsihw': 'virtio-scsi-single',
      'scsi0': 'local-lvm:base-9000-disk-0,discard=on,size=16G',
      'ide2': 'local-lvm:vm-9000-cloudinit,media=cdrom',
      'net0': 'virtio=BC:24:11:2E:6F:07,bridge=vmbr0',
      'serial0': 'socket',
    }, isVm: true),
  ];

  static int _seconds(DateTime moment) => moment.millisecondsSinceEpoch ~/ 1000;

  /// Last night at half past two, in the visitor's own night.
  static DateTime _night(DateTime now, {int back = 0}) {
    final local = now.toLocal();
    final tonight = DateTime(local.year, local.month, local.day, 2, 30);
    final last = tonight.isAfter(local)
        ? tonight.subtract(const Duration(days: 1))
        : tonight;
    return last.subtract(Duration(days: back));
  }

  static List<WorldPveTask> _tasks(DateTime now) {
    final night = _night(now);
    return [
      WorldPveTask(
        node: 'pve',
        type: 'aptupdate',
        startedAt: night.add(const Duration(hours: 1, minutes: 12)),
        took: const Duration(seconds: 9),
        log: const ['starting apt-get update', 'Reading package lists...'],
      ),
      WorldPveTask(
        node: 'pve2',
        type: 'vzdump',
        id: '103',
        startedAt: night.add(const Duration(minutes: 30)),
        took: const Duration(seconds: 14),
        outcome: 'job errors',
        log: const [
          'INFO: starting new backup job: vzdump 103 --storage nas --mode snapshot',
          'INFO: Starting Backup of VM 103 (lxc)',
          'INFO: status = running',
          'INFO: CT Name: vaultwarden',
          'INFO: create storage snapshot \'vzdump\'',
          'ERROR: Backup of VM 103 failed - command \'mount -o ro,noload '
              '/dev/dm-9 /mnt/vzsnap0//\' failed: exit code 32',
          'INFO: Backup job finished with errors',
          'TASK ERROR: job errors',
        ],
      ),
      for (final (node, minutes) in const [('pve', 17), ('pve2', 6)])
        WorldPveTask(
          node: node,
          type: 'vzdump',
          startedAt: night,
          took: Duration(minutes: minutes),
          log: [
            'INFO: starting new backup job: vzdump --all 1 --storage nas',
            'INFO: Backup job finished successfully',
            'TASK OK',
          ],
        ),
      WorldPveTask(
        node: 'pve',
        type: 'qmsnapshot',
        id: '100',
        user: 'root@pam',
        startedAt: now.subtract(const Duration(days: 12, hours: 4)),
        took: const Duration(seconds: 3),
        log: const ['snapshotting \'drive-scsi0\'', 'TASK OK'],
      ),
      WorldPveTask(
        node: 'pve2',
        type: 'vzstart',
        id: '104',
        startedAt: now.subtract(const Duration(days: 8, hours: 2)),
        took: const Duration(seconds: 2),
        log: const ['TASK OK'],
      ),
    ]..sort((a, b) => b.startedAt.compareTo(a.startedAt));
  }

  Map<String, List<PveMap>> _volumes(DateTime now) => {
    'nas': [
      for (final guest in guests)
        if (!guest.isTemplate)
          // The vault's last one is two nights old: the newer one failed.
          for (var back = guest.vmid == 103 ? 1 : 0; back < 4; back++)
            _backup(guest, _night(now, back: back)),
      for (final (file, size) in const [
        ('debian-13.2.0-amd64-netinst.iso', 0.78),
        ('ubuntu-26.04-live-server-amd64.iso', 3.1),
        ('Win11_25H2_English_x64.iso', 7.2),
        ('virtio-win-0.1.285.iso', 0.74),
      ])
        {
          'volid': 'nas:iso/$file',
          'content': 'iso',
          'format': 'iso',
          'size': (size * _gb).round(),
          'ctime': _seconds(now.subtract(const Duration(days: 64))),
        },
    ],
    for (final node in const ['pve', 'pve2'])
      '$node/local': [
        {
          'volid': 'local:vztmpl/debian-13-standard_13.1-2_amd64.tar.zst',
          'content': 'vztmpl',
          'format': 'tzst',
          'size': 124 * 1024 * 1024,
          'ctime': _seconds(now.subtract(const Duration(days: 80))),
        },
      ],
    for (final node in const ['pve', 'pve2'])
      '$node/local-lvm': [
        for (final guest in guests)
          if (guest.node == node)
            for (final MapEntry(:key, :value) in guest.config.entries)
              if (RegExp(r'^(scsi|efidisk|tpmstate|rootfs)').hasMatch(key) &&
                  '$value'.startsWith('local-lvm:'))
                {
                  'volid': '$value'.split(',').first,
                  'content': guest.isVm ? 'images' : 'rootdir',
                  'format': 'raw',
                  'vmid': guest.vmid,
                  'size': guest.disk,
                  'ctime': _seconds(now.subtract(const Duration(days: 120))),
                },
      ],
  };

  static PveMap _backup(WorldPveGuest guest, DateTime at) {
    String two(int number) => '$number'.padLeft(2, '0');
    final stamp =
        '${at.year}_${two(at.month)}_${two(at.day)}-'
        '${two(at.hour)}_${two(at.minute)}_08';
    final kind = guest.kind;
    return {
      'volid':
          'nas:backup/vzdump-$kind-${guest.vmid}-$stamp.'
          '${guest.isVm ? 'vma' : 'tar'}.zst',
      'content': 'backup',
      'subtype': kind,
      'format': guest.isVm ? 'vma.zst' : 'tar.zst',
      'vmid': guest.vmid,
      'size': guest.disk ~/ 9,
      'ctime': _seconds(at),
      'notes': guest.name,
      'protected': 0,
    };
  }

  static Map<String, List<PveMap>> _lists(DateTime now) => {
    '/storage': [
      {
        'storage': 'local',
        'type': 'dir',
        'path': '/var/lib/vz',
        'content': 'backup,iso,vztmpl,snippets',
      },
      {
        'storage': 'local-lvm',
        'type': 'lvmthin',
        'thinpool': 'data',
        'vgname': 'pve',
        'content': 'images,rootdir',
      },
      {
        'storage': 'nas',
        'type': 'nfs',
        'server': 'nas.home.arpa',
        'export': '/mnt/tank/proxmox',
        'path': '/mnt/pve/nas',
        'content': 'backup,iso',
        'prune-backups': 'keep-daily=7,keep-weekly=4',
        'shared': 1,
      },
    ],
    '/cluster/backup': [
      {
        'id': 'backup-nightly',
        'type': 'vzdump',
        'enabled': 1,
        'all': 1,
        'exclude': '103',
        'schedule': '02:30',
        'storage': 'nas',
        'mode': 'snapshot',
        'compress': 'zstd',
        'comment': 'Everything, every night',
        'next-run': _seconds(_night(now).add(const Duration(days: 1))),
      },
      {
        'id': 'backup-vault',
        'type': 'vzdump',
        'enabled': 1,
        'vmid': '103',
        'schedule': '03:00',
        'storage': 'nas',
        'mode': 'snapshot',
        'compress': 'zstd',
        'comment': 'The vault, on its own',
        'next-run': _seconds(
          _night(now).add(const Duration(days: 1, minutes: 30)),
        ),
      },
    ],
    '/access/users': [
      {'userid': 'root@pam', 'enable': 1, 'expire': 0, 'realm-type': 'pam'},
      {
        'userid': 'cupola@pve',
        'enable': 1,
        'expire': 0,
        'realm-type': 'pve',
        'comment': 'The app on the phone',
      },
    ],
    '/access/users/root@pam/token': [],
    '/access/users/cupola@pve/token': [
      {'tokenid': 'phone', 'privsep': 1, 'expire': 0},
    ],
    '/access/groups': [
      {
        'groupid': 'admins',
        'comment': 'Who looks after the house',
        'users': '',
      },
    ],
    '/access/roles': [
      for (final (role, privileges) in _roles)
        {'roleid': role, 'privs': privileges, 'special': 1},
    ],
    '/access/acl': [
      {
        'path': '/',
        'type': 'token',
        'ugid': 'cupola@pve!phone',
        'roleid': 'Administrator',
        'propagate': 1,
      },
    ],
    '/access/domains': [
      {
        'realm': 'pam',
        'type': 'pam',
        'comment': 'Linux PAM standard authentication',
      },
      {
        'realm': 'pve',
        'type': 'pve',
        'comment': 'Proxmox VE authentication server',
      },
    ],
    '/access/tfa': [
      {'userid': 'root@pam', 'totp-locked': 0},
    ],
    '/access/tfa/root@pam': [
      {
        'id': 'totp:home',
        'type': 'totp',
        'description': 'Phone',
        'created': _seconds(now.subtract(const Duration(days: 200))),
        'enable': 1,
      },
    ],
    '/pools': [
      {'poolid': 'home', 'comment': 'What the house stands on'},
    ],
    '/cluster/config/nodes': [
      for (final (index, node) in worldPveNodes.indexed)
        {
          'node': node.name,
          'name': node.name,
          'nodeid': '${index + 1}',
          'quorum_votes': '1',
          'ring0_addr': node.address,
        },
    ],
    '/cluster/notifications/targets': [
      {
        'name': 'mail-to-root',
        'type': 'sendmail',
        'origin': 'builtin',
        'comment': 'Send mails to root@pam\'s email address',
      },
    ],
    '/cluster/notifications/matchers': [
      {
        'name': 'default-matcher',
        'origin': 'builtin',
        'mode': 'all',
        'target': ['mail-to-root'],
        'comment': 'Route all notifications to mail-to-root',
      },
    ],
    '/cluster/sdn/ipams': [
      {'ipam': 'pve', 'type': 'pve'},
    ],
    '/cluster/acme/plugins': [
      {'plugin': 'standalone', 'type': 'standalone'},
    ],
    '/cluster/firewall/groups': [
      {'group': 'web', 'comment': 'HTTP and HTTPS'},
    ],
    '/cluster/firewall/aliases': [
      {'name': 'house', 'cidr': '192.168.1.0/24', 'comment': 'Every device'},
    ],
    '/cluster/firewall/rules': [
      {
        'type': 'in',
        'action': 'ACCEPT',
        'macro': 'SSH',
        'source': 'dc/house',
        'enable': 1,
        'pos': 0,
        'comment': 'From inside the house only',
      },
      {
        'type': 'in',
        'action': 'ACCEPT',
        'proto': 'tcp',
        'dport': '8006',
        'source': 'dc/house',
        'enable': 1,
        'pos': 1,
        'comment': 'The web interface',
      },
    ],
    for (final node in worldPveNodes) ..._nodeLists(node, now),
  };

  static Map<String, List<PveMap>> _nodeLists(
    WorldPveNode node,
    DateTime now,
  ) => {
    '/nodes/${node.name}/network': [
      {
        'iface': 'vmbr0',
        'type': 'bridge',
        'method': 'static',
        'method6': 'manual',
        'address': node.address,
        'netmask': '24',
        'cidr': '${node.address}/24',
        'gateway': '192.168.1.1',
        'bridge_ports': 'enp1s0',
        'bridge_stp': 'off',
        'bridge_fd': '0',
        'bridge_vlan_aware': 1,
        'autostart': 1,
        'active': 1,
        'priority': 2,
        'families': ['inet'],
      },
      {
        'iface': 'enp1s0',
        'type': 'eth',
        'method': 'manual',
        'method6': 'manual',
        'active': 1,
        'exists': 1,
        'priority': 1,
        'families': ['inet'],
      },
    ],
    '/nodes/${node.name}/services': [
      for (final (service, words) in const [
        ('chrony', 'chrony, an NTP client/server'),
        ('corosync', 'Corosync Cluster Engine'),
        ('cron', 'Regular background program processing daemon'),
        ('postfix', 'Postfix Mail Transport Agent'),
        ('pve-cluster', 'The Proxmox VE cluster filesystem'),
        ('pve-firewall', 'Proxmox VE firewall'),
        ('pve-ha-crm', 'PVE Cluster HA Resource Manager Daemon'),
        ('pve-ha-lrm', 'PVE Local HA Resource Manager Daemon'),
        ('pvedaemon', 'PVE API Daemon'),
        ('pveproxy', 'PVE API Proxy Server'),
        ('pvescheduler', 'Proxmox VE scheduler'),
        ('pvestatd', 'PVE Status Daemon'),
        ('spiceproxy', 'PVE SPICE Proxy Server'),
        ('sshd', 'OpenBSD Secure Shell server'),
      ])
        {
          'service': service,
          'name': service,
          'desc': words,
          'state': 'running',
          'active-state': 'active',
          'unit-state': 'enabled',
        },
    ],
    '/nodes/${node.name}/disks/list': [
      {
        'devpath': '/dev/nvme0n1',
        'type': 'nvme',
        'model': node.name == 'pve'
            ? 'Samsung SSD 990 PRO 1TB'
            : 'WD Blue SN580',
        'serial': node.name == 'pve' ? 'S6Z1NF0W412345' : '23451R800123',
        'vendor': 'unknown',
        'size': node.pool + node.disk + 9 * _gb,
        'health': 'PASSED',
        'wearout': node.name == 'pve' ? 96 : 99,
        'used': 'LVM',
        'gpt': 1,
        'rpm': 0,
        'wwn': 'eui.002538414144a0b1',
      },
    ],
    '/nodes/${node.name}/disks/lvmthin': [
      {
        'lv': 'data',
        'vg': 'pve',
        'lv_size': node.pool,
        'used': (node.pool * 0.58).round(),
        'metadata_size': 8 * _gb,
        'metadata_used': (0.4 * _gb).round(),
      },
    ],
    '/nodes/${node.name}/disks/directory': [],
    '/nodes/${node.name}/disks/zfs': [],
    '/nodes/${node.name}/apt/update': [
      for (final (package, from, to, title) in const [
        (
          'pve-manager',
          '9.3.1',
          '9.3.2',
          'Proxmox Virtual Environment Management Tools',
        ),
        (
          'proxmox-kernel-6.17',
          '6.17.9-1',
          '6.17.11-1',
          'Latest Proxmox Kernel Image',
        ),
        (
          'openssl',
          '3.5.4-1~deb13u1',
          '3.5.4-1~deb13u2',
          'Secure Sockets Layer toolkit',
        ),
      ])
        {
          'Package': package,
          'Title': title,
          'Description': title,
          'OldVersion': from,
          'Version': to,
          'Arch': 'amd64',
          'Origin': package == 'openssl' ? 'Debian' : 'Proxmox',
          'Priority': 'optional',
          'Section': 'admin',
        },
    ],
    '/nodes/${node.name}/apt/versions': [
      for (final (package, version) in const [
        ('proxmox-ve', '9.3.0'),
        ('pve-manager', '9.3.1'),
        ('proxmox-kernel-6.17', '6.17.9-1'),
        ('qemu-server', '9.3.4'),
        ('pve-container', '6.3.1'),
        ('lxc-pve', '6.0.5-3'),
        ('pve-qemu-kvm', '11.1.3-1'),
      ])
        {
          'Package': package,
          'Version': version,
          'OldVersion': version,
          'CurrentState': 'Installed',
          'Section': 'admin',
          if (package == 'proxmox-ve') 'RunningKernel': '6.17.9-1-pve',
        },
    ],
    '/nodes/${node.name}/certificates/info': [
      for (final (file, subject, days) in [
        ('pve-root-ca.pem', 'Proxmox Virtual Environment', 3288),
        ('pve-ssl.pem', '${node.name}.home.arpa', 361),
      ])
        {
          'filename': file,
          'subject':
              '/OU=PVE Cluster Node/O=Proxmox Virtual Environment/CN=$subject',
          'issuer': '/CN=Proxmox Virtual Environment/O=PVE Cluster Manager CA',
          'san': [
            if (file == 'pve-ssl.pem') ...[node.name, subject, node.address],
          ],
          'notbefore': _seconds(now.subtract(const Duration(days: 362))),
          'notafter': _seconds(now.add(Duration(days: days))),
          'public-key-type': 'rsaEncryption',
          'public-key-bits': file == 'pve-ssl.pem' ? 2048 : 4096,
          'fingerprint': List.filled(32, 'A7').join(':'),
        },
    ],
    '/nodes/${node.name}/hardware/usb': [
      if (node.name == 'pve')
        {
          'busnum': 1,
          'devnum': 4,
          'port': 3,
          'vendid': '10c4',
          'prodid': 'ea60',
          'manufacturer': 'Silicon Labs',
          'product': 'Sonoff Zigbee 3.0 USB Dongle Plus',
          'speed': '12',
          'class': 0,
          'level': 1,
        },
    ],
    '/nodes/${node.name}/hardware/pci': [
      {
        'id': '0000:00:02.0',
        'class': '0x030000',
        'vendor': '0x8086',
        'device': '0x4690',
        'vendor_name': 'Intel Corporation',
        'device_name': 'AlderLake-S GT1',
        'iommugroup': 0,
      },
      {
        'id': '0000:01:00.0',
        'class': '0x020000',
        'vendor': '0x8086',
        'device': '0x125c',
        'vendor_name': 'Intel Corporation',
        'device_name': 'Ethernet Controller I226-V',
        'iommugroup': 14,
      },
    ],
  };

  static Map<String, PveMap> _settings() => {
    '/cluster/options': {
      'keyboard': 'en-us',
      'mac_prefix': 'BC:24:11',
      'description': '',
    },
    '/cluster/firewall/options': {'enable': 0, 'policy_in': 'DROP'},
    for (final node in worldPveNodes) ...{
      '/nodes/${node.name}/dns': {
        'search': 'home.arpa',
        'dns1': '192.168.1.53',
        'dns2': '192.168.1.1',
      },
      '/nodes/${node.name}/config': {},
      '/nodes/${node.name}/hosts': {
        'data':
            '127.0.0.1 localhost.localdomain localhost\n'
            '${node.address} ${node.name}.home.arpa ${node.name}\n',
        'digest': 'c1f0a5e0',
      },
      '/nodes/${node.name}/firewall/options': {'enable': 1},
      '/nodes/${node.name}/subscription': {
        'status': 'notfound',
        'message': 'There is no subscription key',
        'serverid': '1F2E3D4C5B6A79881726354433221100',
        'url': 'https://www.proxmox.com/en/proxmox-virtual-environment/pricing',
      },
    },
  };
}

/// Proxmox's built-in roles, the ones a household reaches for.
const _roles = [
  ('Administrator', worldPveAllPrivileges),
  (
    'PVEVMAdmin',
    'VM.Allocate,VM.Audit,VM.Backup,VM.Clone,VM.Config.CDROM,VM.Config.CPU,'
        'VM.Config.Cloudinit,VM.Config.Disk,VM.Config.HWType,VM.Config.Memory,'
        'VM.Config.Network,VM.Config.Options,VM.Console,VM.Migrate,'
        'VM.PowerMgmt,VM.Snapshot,VM.Snapshot.Rollback',
  ),
  (
    'PVEVMUser',
    'VM.Audit,VM.Backup,VM.Config.CDROM,VM.Config.Cloudinit,VM.Console,'
        'VM.PowerMgmt',
  ),
  (
    'PVEDatastoreAdmin',
    'Datastore.Allocate,Datastore.AllocateSpace,Datastore.AllocateTemplate,'
        'Datastore.Audit',
  ),
  ('PVEAuditor', worldPveAuditPrivileges),
  ('NoAccess', ''),
];

const worldPveAuditPrivileges =
    'Datastore.Audit,Mapping.Audit,Pool.Audit,SDN.Audit,Sys.Audit,VM.Audit,'
    'VM.GuestAgent.Audit';

const worldPveAllPrivileges =
    'Datastore.Allocate,Datastore.AllocateSpace,Datastore.AllocateTemplate,'
    'Datastore.Audit,Group.Allocate,Mapping.Audit,Mapping.Modify,Mapping.Use,'
    'Permissions.Modify,Pool.Allocate,Pool.Audit,Realm.Allocate,'
    'Realm.AllocateUser,SDN.Allocate,SDN.Audit,SDN.Use,Sys.AccessNetwork,'
    'Sys.Audit,Sys.Console,Sys.Incoming,Sys.Modify,Sys.PowerMgmt,Sys.Syslog,'
    'User.Modify,VM.Allocate,VM.Audit,VM.Backup,VM.Clone,VM.Config.CDROM,'
    'VM.Config.CPU,VM.Config.Cloudinit,VM.Config.Disk,VM.Config.HWType,'
    'VM.Config.Memory,VM.Config.Network,VM.Config.Options,VM.Console,'
    'VM.GuestAgent.Audit,VM.GuestAgent.FileRead,VM.GuestAgent.FileSystemMgmt,'
    'VM.GuestAgent.FileWrite,VM.GuestAgent.Unrestricted,VM.Migrate,'
    'VM.PowerMgmt,VM.Replicate,VM.Snapshot,VM.Snapshot.Rollback';
