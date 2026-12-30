/// What Cupola reads of a Proxmox VE cluster: its nodes, guests, storages and
/// tasks, as `/cluster/resources`, `/cluster/status` and `/cluster/tasks`
/// describe them.
library;

import 'package:flutter/foundation.dart';

import 'package:cupola/core/status/media_status.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';

/// A virtual machine or a container.
enum PveGuestKind {
  vm('qemu', 'VM'),
  container('lxc', 'CT');

  const PveGuestKind(this.wire, this.short);

  /// Its segment of the API's paths.
  final String wire;

  /// Proxmox's own short word: `VM 100`, `CT 101`.
  final String short;

  /// `virtual machine`, `container`: for sentences.
  String get noun => this == vm ? 'virtual machine' : 'container';

  /// `VM`, `container`: for labels, where the short word would be shouted.
  String get word => this == vm ? 'VM' : 'container';

  static PveGuestKind? fromWire(Object? wire) =>
      values.where((kind) => kind.wire == wire).firstOrNull;
}

/// Where a guest is: enough to ask Proxmox about it.
@immutable
class PveGuestRef {
  const PveGuestRef({
    required this.kind,
    required this.node,
    required this.vmid,
  });

  final PveGuestKind kind;
  final String node;
  final int vmid;

  /// Its path under `/api2/json`.
  String get path => '/nodes/$node/${kind.wire}/$vmid';

  /// Its path on the permission tree.
  String get aclPath => '/vms/$vmid';

  /// `VM 100`.
  String get label => '${kind.short} $vmid';

  @override
  bool operator ==(Object other) =>
      other is PveGuestRef &&
      other.kind == kind &&
      other.node == node &&
      other.vmid == vmid;

  @override
  int get hashCode => Object.hash(kind, node, vmid);

  @override
  String toString() => 'PveGuestRef($path)';
}

/// How a guest stands.
enum PveGuestState {
  running('running', StatusTone.success),

  /// What Proxmox calls paused: stopped where it is, its memory kept.
  paused('frozen', StatusTone.neutral),
  suspended('hibernated', StatusTone.neutral),
  stopped('stopped', StatusTone.neutral),
  unknown('not known', StatusTone.neutral);

  const PveGuestState(this.word, this.tone);

  final String word;
  final StatusTone tone;

  /// Whether its machine is up, paused included: it holds memory and its
  /// disks are in use.
  bool get isUp => this == running || this == paused;
}

@immutable
class PveGuest {
  const PveGuest({
    required this.ref,
    required this.name,
    required this.state,
    this.isTemplate = false,
    this.tags = const [],
    this.pool,
    this.lock,
    this.haState,
    this.cpu,
    this.cpus,
    this.memory,
    this.maxMemory,
    this.disk,
    this.maxDisk,
    this.uptime,
  });

  /// One row of `/cluster/resources`; null for a row of another kind.
  static PveGuest? fromJson(Map<String, dynamic> row) {
    final kind = PveGuestKind.fromWire(row['type']);
    final vmid = intOrNull(row['vmid']);
    final node = stringOrNull(row['node']);
    if (kind == null || vmid == null || node == null) return null;
    final up = row['status'] == 'running';
    return PveGuest(
      ref: PveGuestRef(kind: kind, node: node, vmid: vmid),
      // Proxmox lists a guest it cannot read by its number alone.
      name: stringOrNull(row['name']) ?? '${kind.short} $vmid',
      state: pveGuestState(
        status: stringOrNull(row['status']),
        lock: stringOrNull(row['lock']),
      ),
      isTemplate: intOrNull(row['template']) == 1,
      tags: pveTags(row['tags']),
      pool: stringOrNull(row['pool']),
      lock: stringOrNull(row['lock']),
      haState: stringOrNull(row['hastate']),
      cpu: up ? doubleOrNull(row['cpu']) : null,
      cpus: doubleOrNull(row['maxcpu']),
      memory: up ? intOrNull(row['mem']) : null,
      maxMemory: intOrNull(row['maxmem']),
      // Proxmox does not look inside a VM's disk and sends 0 for it.
      disk: _positive(row['disk']),
      maxDisk: _positive(row['maxdisk']),
      uptime: up ? _seconds(row['uptime']) : null,
    );
  }

  final PveGuestRef ref;
  final String name;
  final PveGuestState state;

  /// A template is a mould for clones: it never runs.
  final bool isTemplate;
  final List<String> tags;
  final String? pool;

  /// What Proxmox is doing to it (`backup`, `migrate`, `snapshot`), or what a
  /// command that broke off left behind.
  final String? lock;

  /// The state the high-availability manager keeps for it.
  final String? haState;

  /// The share of its cores in use, 0 to 1. Null while it is not running.
  final double? cpu;
  final double? cpus;
  final int? memory;
  final int? maxMemory;
  final int? disk;
  final int? maxDisk;
  final Duration? uptime;

  int get vmid => ref.vmid;
  PveGuestKind get kind => ref.kind;

  /// Whether the high-availability manager has given up on it.
  bool get hasFault => haState == 'error' || lock == 'suspended-error';

  @override
  bool operator ==(Object other) =>
      other is PveGuest &&
      other.ref == ref &&
      other.name == name &&
      other.state == state &&
      other.isTemplate == isTemplate &&
      listEquals(other.tags, tags) &&
      other.pool == pool &&
      other.lock == lock &&
      other.haState == haState &&
      other.cpu == cpu &&
      other.cpus == cpus &&
      other.memory == memory &&
      other.maxMemory == maxMemory &&
      other.disk == disk &&
      other.maxDisk == maxDisk &&
      other.uptime == uptime;

  @override
  int get hashCode => Object.hash(ref, name, state, lock, cpu, memory, uptime);
}

/// The state behind Proxmox's `status`, `qmpstatus` and `lock`.
///
/// A paused VM still reads `running` in the cluster's list, and a hibernated
/// one reads `stopped` with a lock of its own.
PveGuestState pveGuestState({String? status, String? qmp, String? lock}) =>
    switch ((status, qmp, lock)) {
      (_, 'paused' || 'prelaunch', _) => PveGuestState.paused,
      ('stopped', _, 'suspended') => PveGuestState.suspended,
      ('running', _, _) => PveGuestState.running,
      ('stopped', _, _) => PveGuestState.stopped,
      _ => PveGuestState.unknown,
    };

/// `home;prod` as its tags. Older releases also took commas and spaces.
List<String> pveTags(Object? wire) => [
  for (final tag in '${wire ?? ''}'.split(RegExp(r'[;,\s]+')))
    if (tag.isNotEmpty) tag,
];

int? _positive(Object? wire) {
  final value = intOrNull(wire);
  return value == null || value <= 0 ? null : value;
}

Duration? _seconds(Object? wire) {
  final value = intOrNull(wire);
  return value == null || value <= 0 ? null : Duration(seconds: value);
}

@immutable
class PveNode {
  const PveNode({
    required this.name,
    required this.online,
    this.cpu,
    this.cpus,
    this.memory,
    this.maxMemory,
    this.disk,
    this.maxDisk,
    this.uptime,
    this.address,
    this.level,
  });

  static PveNode? fromJson(Map<String, dynamic> row) {
    final name = stringOrNull(row['node']);
    if (name == null) return null;
    final online = switch (row['status']) {
      'online' => true,
      'offline' => false,
      _ => null,
    };
    final up = online ?? false;
    return PveNode(
      name: name,
      online: online,
      cpu: up ? doubleOrNull(row['cpu']) : null,
      cpus: _positive(row['maxcpu']),
      memory: up ? _positive(row['mem']) : null,
      maxMemory: _positive(row['maxmem']),
      disk: up ? _positive(row['disk']) : null,
      maxDisk: _positive(row['maxdisk']),
      uptime: up ? _seconds(row['uptime']) : null,
      level: stringOrNull(row['level']),
    );
  }

  final String name;

  /// Whether the cluster hears it. Null when the answering node cannot say
  /// (`unknown`, a node whose figures have not arrived yet).
  final bool? online;
  final double? cpu;
  final int? cpus;
  final int? memory;
  final int? maxMemory;
  final int? disk;
  final int? maxDisk;
  final Duration? uptime;

  /// Its address in the cluster's own list.
  final String? address;

  /// Its subscription's level, `` for none.
  final String? level;

  /// Red is a node the cluster does not hear: silence, like any server's.
  StatusTone get tone => switch (online) {
    true => StatusTone.success,
    false => StatusTone.error,
    null => StatusTone.neutral,
  };

  PveNode withAddress(String? address) => PveNode(
    name: name,
    online: online,
    cpu: cpu,
    cpus: cpus,
    memory: memory,
    maxMemory: maxMemory,
    disk: disk,
    maxDisk: maxDisk,
    uptime: uptime,
    address: address,
    level: level,
  );

  @override
  bool operator ==(Object other) =>
      other is PveNode &&
      other.name == name &&
      other.online == online &&
      other.cpu == cpu &&
      other.memory == memory &&
      other.disk == disk &&
      other.uptime == uptime &&
      other.address == address;

  @override
  int get hashCode => Object.hash(name, online, cpu, memory, disk, uptime);
}

/// One storage as one node sees it. A shared storage is listed by every node
/// that has it.
@immutable
class PveStorage {
  const PveStorage({
    required this.name,
    required this.node,
    this.type,
    this.content = const [],
    this.shared = false,
    this.available = true,
    this.used,
    this.total,
  });

  static PveStorage? fromJson(Map<String, dynamic> row) {
    final name = stringOrNull(row['storage']);
    final node = stringOrNull(row['node']);
    if (name == null || node == null) return null;
    final available = row['status'] == 'available';
    return PveStorage(
      name: name,
      node: node,
      type: stringOrNull(row['plugintype']),
      content: pveContentList(row['content']),
      shared: intOrNull(row['shared']) == 1,
      available: available,
      used: available ? intOrNull(row['disk']) : null,
      total: available ? _positive(row['maxdisk']) : null,
    );
  }

  final String name;
  final String node;

  /// `dir`, `zfspool`, `nfs`, `pbs`…
  final String? type;

  /// What it may hold: `images`, `rootdir`, `backup`, `iso`, `vztmpl`,
  /// `snippets`, `import`.
  final List<String> content;
  final bool shared;
  final bool available;
  final int? used;
  final int? total;

  /// The share in use, 0 to 1. Null when it did not say.
  double? get usedShare =>
      used == null || total == null || total == 0 ? null : used! / total!;

  /// Past this a storage needs somebody: guests on it stop writing when it is
  /// full. The same line the Storage card draws for a pool.
  static const double nearFullShare = 0.9;

  bool get isNearFull => (usedShare ?? 0) >= nearFullShare;

  bool holds(String kind) => content.contains(kind);

  /// Whether another machine lends it over the network.
  bool get isLent => const {
    'cifs',
    'esxi',
    'glusterfs',
    'iscsi',
    'iscsidirect',
    'nfs',
    'pbs',
    'zfs',
  }.contains(type);

  /// A storage Proxmox cannot reach is a fault of the storage, not silence of
  /// the server that says so.
  StatusTone get tone =>
      !available || isNearFull ? StatusTone.warning : StatusTone.success;

  @override
  bool operator ==(Object other) =>
      other is PveStorage &&
      other.name == name &&
      other.node == node &&
      other.type == type &&
      listEquals(other.content, content) &&
      other.shared == shared &&
      other.available == available &&
      other.used == used &&
      other.total == total;

  @override
  int get hashCode => Object.hash(name, node, available, used, total);
}

/// `iso,backup,images` in a fixed order: Proxmox sends it in any.
List<String> pveContentList(Object? wire) {
  final held = '${wire ?? ''}'.split(',').map((one) => one.trim()).toSet();
  return [
    for (final kind in kPveContentKinds)
      if (held.remove(kind)) kind,
    ...held.where((kind) => kind.isNotEmpty),
  ];
}

const List<String> kPveContentKinds = [
  'images',
  'rootdir',
  'backup',
  'iso',
  'vztmpl',
  'snippets',
  'import',
];

/// How a node can be called: a host name, with nothing a path reads.
final RegExp _nodeName = RegExp(r'^[A-Za-z0-9][A-Za-z0-9-]*$');

/// One task: Proxmox does everything that takes time as one.
@immutable
class PveTask {
  const PveTask({
    required this.upid,
    required this.node,
    required this.type,
    this.id,
    this.user,
    this.startedAt,
    this.endedAt,
    this.outcome,
  });

  static PveTask? fromJson(Map<String, dynamic> row) {
    final upid = stringOrNull(row['upid']);
    final node = stringOrNull(row['node']);
    if (upid == null || node == null) return null;
    final user = stringOrNull(row['user']);
    final token = stringOrNull(row['tokenid']);
    return PveTask(
      upid: upid,
      node: node,
      type: stringOrNull(row['type']) ?? 'task',
      id: stringOrNull(row['id']),
      user: user == null || token == null ? user : '$user!$token',
      startedAt: _epoch(row['starttime']),
      endedAt: _epoch(row['endtime']),
      outcome: stringOrNull(row['status']),
    );
  }

  /// `UPID:node:pid:pstart:starttime:type:id:user:`, read apart: what a
  /// command answers before the task is in any list.
  static PveTask? fromUpid(String upid) {
    final parts = upid.split(':');
    if (parts.length < 8 || parts.first != 'UPID') return null;
    // A link can carry one, and the node goes into the path that is asked:
    // nothing that is not a node's name may.
    if (!_nodeName.hasMatch(parts[1])) return null;
    final started = int.tryParse(parts[4], radix: 16);
    return PveTask(
      upid: upid,
      node: parts[1],
      type: parts[5],
      id: parts[6].isEmpty ? null : parts[6],
      user: parts[7],
      startedAt: started == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(started * 1000),
    );
  }

  final String upid;
  final String node;

  /// `vzdump`, `qmstart`, `vzmigrate`…
  final String type;

  /// What it was about: a guest's number, a storage, nothing.
  final String? id;
  final String? user;
  final DateTime? startedAt;
  final DateTime? endedAt;

  /// `OK`, `WARNINGS: 2`, or the sentence it failed with. Null while running.
  final String? outcome;

  bool get isRunning => endedAt == null && outcome == null;
  bool get succeeded => outcome == 'OK';
  bool get hasWarnings => outcome?.startsWith('WARNINGS') ?? false;

  /// Whether it ended badly. A task somebody stopped was stopped on purpose.
  bool get failed => !isRunning && !succeeded && !hasWarnings && !wasStopped;

  bool get wasStopped =>
      outcome == 'stopped' ||
      outcome == 'unexpected status' ||
      (outcome?.contains('interrupted by signal') ?? false);

  Duration? get took => startedAt == null || endedAt == null
      ? null
      : endedAt!.difference(startedAt!);

  StatusTone get tone => switch (this) {
    PveTask(isRunning: true) => StatusTone.info,
    PveTask(succeeded: true) => StatusTone.success,
    PveTask(wasStopped: true) => StatusTone.neutral,
    _ => StatusTone.warning,
  };

  /// The guest it was about, when [id] is a guest's number.
  int? get vmid => int.tryParse(id ?? '');

  @override
  bool operator ==(Object other) =>
      other is PveTask && other.upid == upid && other.outcome == outcome;

  @override
  int get hashCode => Object.hash(upid, outcome);
}

DateTime? _epoch(Object? wire) {
  final seconds = intOrNull(wire);
  return seconds == null || seconds <= 0
      ? null
      : DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
}

/// Everything one look at the cluster holds, from one pass of reads, so no two
/// tabs can disagree about a guest.
@immutable
class PveReading {
  const PveReading({
    required this.nodes,
    required this.guests,
    required this.storages,
    this.tasks = const [],
    this.clusterName,
    this.quorate,
  });

  factory PveReading.fromJson({
    required Object? resources,
    Object? status,
    Object? tasks,
  }) {
    final rows = mapRows(resources);
    final cluster = mapRows(status);
    final addresses = {
      for (final row in cluster)
        if (row['type'] == 'node') row['name']: stringOrNull(row['ip']),
    };
    final named = cluster.where((row) => row['type'] == 'cluster').firstOrNull;
    return PveReading(
      nodes: [
        for (final row in rows)
          if (row['type'] == 'node')
            ?PveNode.fromJson(row)?.withAddress(addresses[row['node']]),
      ]..sort((a, b) => a.name.compareTo(b.name)),
      guests: [for (final row in rows) ?PveGuest.fromJson(row)]
        ..sort((a, b) => a.vmid.compareTo(b.vmid)),
      storages:
          [
            for (final row in rows)
              if (row['type'] == 'storage') ?PveStorage.fromJson(row),
          ]..sort((a, b) {
            final byName = a.name.compareTo(b.name);
            return byName != 0 ? byName : a.node.compareTo(b.node);
          }),
      tasks: [for (final row in mapRows(tasks)) ?PveTask.fromJson(row)]
        ..sort(
          (a, b) => (b.startedAt ?? DateTime(0)).compareTo(
            a.startedAt ?? DateTime(0),
          ),
        ),
      clusterName: stringOrNull(named?['name']),
      quorate: named == null ? null : intOrNull(named['quorate']) == 1,
    );
  }

  final List<PveNode> nodes;
  final List<PveGuest> guests;
  final List<PveStorage> storages;

  /// The newest tasks of the whole cluster, newest first.
  final List<PveTask> tasks;

  /// Null for a node on its own.
  final String? clusterName;

  /// Whether enough nodes agree for the cluster to change anything. Null for a
  /// node on its own, which has nobody to ask.
  final bool? quorate;

  PveGuest? guest(int vmid) =>
      guests.where((guest) => guest.vmid == vmid).firstOrNull;

  PveNode? node(String name) =>
      nodes.where((node) => node.name == name).firstOrNull;

  List<PveGuest> guestsOn(String node) => [
    for (final guest in guests)
      if (guest.ref.node == node) guest,
  ];

  /// The guests that run, templates left out: a template never does.
  int get runningCount =>
      guests.where((guest) => guest.state.isUp && !guest.isTemplate).length;

  int get machineCount => guests.where((guest) => !guest.isTemplate).length;

  /// The storages once each: a shared one is listed by every node, and is one
  /// disk to fill. A node that reaches it speaks for it, before one that is
  /// up and does not, before one that is off.
  List<PveStorage> get distinctStorages {
    final spokesman = <String, PveStorage>{};
    for (final storage in storages) {
      if (!storage.shared) continue;
      final held = spokesman[storage.name];
      if (held == null || _reach(storage) > _reach(held)) {
        spokesman[storage.name] = storage;
      }
    }
    return [
      for (final storage in storages)
        if (!storage.shared || identical(spokesman[storage.name], storage))
          storage,
    ];
  }

  int _reach(PveStorage storage) => storage.available
      ? 2
      : node(storage.node)?.online ?? true
      ? 1
      : 0;

  /// The cluster's processor use, weighed by each node's cores. Null when no
  /// node said.
  double? get cpuShare {
    var used = 0.0;
    var cores = 0;
    for (final node in nodes) {
      if (node.cpu == null || node.cpus == null) continue;
      used += node.cpu! * node.cpus!;
      cores += node.cpus!;
    }
    return cores == 0 ? null : used / cores;
  }

  int? get memoryUsed => _sum((node) => node.memory);

  /// Of the nodes that said how much is in use, so the two are of the same
  /// machines.
  int? get memoryTotal =>
      _sum((node) => node.memory == null ? null : node.maxMemory);

  int? _sum(int? Function(PveNode) of) {
    final figures = [for (final node in nodes) ?of(node)];
    return figures.isEmpty ? null : figures.reduce((a, b) => a + b);
  }

  @override
  bool operator ==(Object other) =>
      other is PveReading &&
      listEquals(other.nodes, nodes) &&
      listEquals(other.guests, guests) &&
      listEquals(other.storages, storages) &&
      listEquals(other.tasks, tasks) &&
      other.clusterName == clusterName &&
      other.quorate == quorate;

  @override
  int get hashCode => Object.hash(
    Object.hashAll(nodes),
    Object.hashAll(guests),
    clusterName,
    quorate,
  );
}

/// A guest as its own page reads it: `status/current`, which knows more than
/// the cluster's list.
@immutable
class PveGuestStatus {
  const PveGuestStatus({
    required this.state,
    this.name,
    this.cpu,
    this.cpus,
    this.memory,
    this.maxMemory,
    this.hostMemory,
    this.disk,
    this.maxDisk,
    this.swap,
    this.maxSwap,
    this.uptime,
    this.lock,
    this.agentEnabled = false,
    this.qemuVersion,
    this.machine,
    this.haManaged = false,
    this.haState,
    this.netIn,
    this.netOut,
    this.diskRead,
    this.diskWrite,
    this.hasSerial = false,
  });

  factory PveGuestStatus.fromJson(Object? body) {
    final row = mapOrNull(body) ?? const {};
    final ha = mapOrNull(row['ha']) ?? const {};
    final lock = stringOrNull(row['lock']);
    final state = pveGuestState(
      status: stringOrNull(row['status']),
      qmp: stringOrNull(row['qmpstatus']),
      lock: lock,
    );
    final up = state.isUp;
    return PveGuestStatus(
      state: state,
      name: stringOrNull(row['name']),
      cpu: up ? doubleOrNull(row['cpu']) : null,
      cpus: doubleOrNull(row['cpus']),
      memory: up ? intOrNull(row['mem']) : null,
      maxMemory: intOrNull(row['maxmem']),
      hostMemory: up ? _positive(row['memhost']) : null,
      disk: _positive(row['disk']),
      maxDisk: _positive(row['maxdisk']),
      swap: up ? intOrNull(row['swap']) : null,
      maxSwap: _positive(row['maxswap']),
      uptime: up ? _seconds(row['uptime']) : null,
      lock: lock,
      agentEnabled: intOrNull(row['agent']) == 1,
      qemuVersion: stringOrNull(row['running-qemu']),
      machine: stringOrNull(row['running-machine']),
      haManaged: intOrNull(ha['managed']) == 1,
      haState: stringOrNull(ha['state']),
      netIn: up ? intOrNull(row['netin']) : null,
      netOut: up ? intOrNull(row['netout']) : null,
      diskRead: up ? intOrNull(row['diskread']) : null,
      diskWrite: up ? intOrNull(row['diskwrite']) : null,
      hasSerial: intOrNull(row['serial']) == 1,
    );
  }

  final PveGuestState state;
  final String? name;
  final double? cpu;
  final double? cpus;
  final int? memory;
  final int? maxMemory;

  /// What the VM takes of the node's memory, overhead included.
  final int? hostMemory;
  final int? disk;
  final int? maxDisk;
  final int? swap;
  final int? maxSwap;
  final Duration? uptime;
  final String? lock;

  /// The VM is set to use the guest agent, which is not the agent answering.
  final bool agentEnabled;
  final String? qemuVersion;
  final String? machine;
  final bool haManaged;
  final String? haState;

  /// Bytes since it started.
  final int? netIn;
  final int? netOut;
  final int? diskRead;
  final int? diskWrite;

  /// Whether the VM has a serial port, which its text console needs.
  final bool hasSerial;
}

/// One saved state of a guest.
@immutable
class PveSnapshot {
  const PveSnapshot({
    required this.name,
    this.description,
    this.takenAt,
    this.parent,
    this.withMemory = false,
  });

  static PveSnapshot? fromJson(Map<String, dynamic> row) {
    final name = stringOrNull(row['name']);
    if (name == null) return null;
    return PveSnapshot(
      name: name,
      description: stringOrNull(row['description'])?.trim(),
      takenAt: _epoch(row['snaptime']),
      parent: stringOrNull(row['parent']),
      withMemory: intOrNull(row['vmstate']) == 1,
    );
  }

  final String name;
  final String? description;
  final DateTime? takenAt;
  final String? parent;

  /// Whether it holds the memory too, so a rollback resumes rather than boots.
  final bool withMemory;

  /// Proxmox lists the present as a snapshot called `current`.
  bool get isNow => name == 'current';
}

/// A file or a disk on a storage.
@immutable
class PveVolume {
  const PveVolume({
    required this.volid,
    required this.content,
    this.size,
    this.used,
    this.format,
    this.vmid,
    this.createdAt,
    this.notes,
    this.isProtected = false,
    this.verified,
    this.guestKind,
    this.encrypted = false,
  });

  static PveVolume? fromJson(Map<String, dynamic> row) {
    final volid = stringOrNull(row['volid']);
    if (volid == null) return null;
    final verification = mapOrNull(row['verification']);
    return PveVolume(
      volid: volid,
      content: stringOrNull(row['content']) ?? '',
      size: _positive(row['size']),
      used: _positive(row['used']),
      format: stringOrNull(row['format']),
      vmid: intOrNull(row['vmid']),
      createdAt: _epoch(row['ctime']),
      notes: stringOrNull(row['notes'])?.trim(),
      isProtected: intOrNull(row['protected']) == 1,
      verified: switch (verification?['state']) {
        'ok' => true,
        'failed' => false,
        _ => null,
      },
      guestKind: _backupKind(volid, stringOrNull(row['subtype'])),
      encrypted: row['encrypted'] != null,
    );
  }

  static PveGuestKind? _backupKind(String volid, String? subtype) =>
      PveGuestKind.fromWire(subtype) ??
      (volid.contains('vzdump-qemu-') || volid.contains('/vm/')
          ? PveGuestKind.vm
          : volid.contains('vzdump-lxc-') || volid.contains('/ct/')
          ? PveGuestKind.container
          : null);

  /// `local:backup/vzdump-qemu-100-2026_12_23-02_00_00.vma.zst`.
  final String volid;
  final String content;
  final int? size;
  final int? used;
  final String? format;
  final int? vmid;
  final DateTime? createdAt;
  final String? notes;
  final bool isProtected;

  /// What a Proxmox Backup Server found when it checked it. Null for a backup
  /// nobody checked.
  final bool? verified;
  final PveGuestKind? guestKind;
  final bool encrypted;

  String get storage => volid.split(':').first;

  /// The first line of its notes. Null when it has none.
  String? get notesLine => switch (notes?.split('\n').first.trim()) {
    null || '' => null,
    final line => line,
  };

  /// `VM 100`, by the number it was made of. Null when it has none.
  String? get guestLabel =>
      vmid == null ? null : '${guestKind?.short ?? 'Guest'} $vmid';

  /// The file's own name, without its storage and folder.
  String get fileName {
    final rest = volid.contains(':')
        ? volid.substring(volid.indexOf(':') + 1)
        : volid;
    // A Backup Server names a backup by its group and time, slashes included.
    if (rest.startsWith('backup/ct/') || rest.startsWith('backup/vm/')) {
      return rest.substring('backup/'.length);
    }
    return rest.split('/').last;
  }
}

/// One point of a graph.
@immutable
class PveSample {
  const PveSample(this.at, this.figures);

  static List<PveSample> listFromJson(Object? body) => [
    for (final row in mapRows(body))
      if (_epoch(row['time']) case final at?)
        PveSample(at, {
          for (final entry in row.entries)
            if (entry.key != 'time') entry.key: ?doubleOrNull(entry.value),
        }),
  ];

  final DateTime at;
  final Map<String, double> figures;

  /// Null where Proxmox recorded nothing: the machine was off, or not there.
  double? operator [](String name) => figures[name];
}

/// How far back a graph goes.
enum PveSpan {
  hour('Hour'),
  day('Day'),
  week('Week'),
  month('Month'),
  year('Year');

  const PveSpan(this.label);

  final String label;
}
