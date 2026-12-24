/// What of a Proxmox needs somebody: one list for the Overview, for the Home
/// and for what the Stack counts, so they cannot disagree.
library;

import 'package:flutter/foundation.dart';

import 'package:cupola/core/status/media_status.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/domain/pve_words.dart';

enum PveConcernKind { quorum, node, guest, storage, backup }

@immutable
class PveConcern {
  const PveConcern({
    required this.kind,
    required this.title,
    required this.detail,
    this.tone = StatusTone.warning,
    this.guest,
    this.node,
    this.storage,
    this.task,
  });

  final PveConcernKind kind;
  final String title;

  /// What is wrong with it, without its name: `its last backup failed`.
  final String detail;
  final StatusTone tone;
  final PveGuest? guest;
  final PveNode? node;
  final PveStorage? storage;
  final PveTask? task;

  /// What tells it from the others of its kind. Not its name: two guests can
  /// share one, and every node has a storage called `local`.
  String get identity => switch (kind) {
    PveConcernKind.quorum || PveConcernKind.node => title,
    PveConcernKind.guest => '${guest?.vmid ?? title}',
    PveConcernKind.storage => switch (storage) {
      final storage? when !storage.shared => '${storage.node}/${storage.name}',
      _ => title,
    },
    PveConcernKind.backup => task?.upid ?? title,
  };

  /// The whole of it in one sentence, for where it stands alone.
  String get headline => switch (kind) {
    PveConcernKind.quorum => '$title has too few nodes in agreement',
    PveConcernKind.node => 'The cluster cannot reach node $title',
    PveConcernKind.guest =>
      guest?.haState == 'error'
          ? 'High availability gave up on $title'
          : 'Hibernating $title did not finish',
    PveConcernKind.storage =>
      storage?.available ?? true
          ? 'Storage $title is almost full'
          : 'Storage $title is out of reach',
    PveConcernKind.backup =>
      task?.vmid == null
          ? 'The last backup on ${task?.node ?? title} failed'
          : 'The last backup of $title failed',
  };

  /// Proxmox's own sentence, where it gave one that says more than that it
  /// failed. A backup of several guests ends in `job errors`, and why is only
  /// in its log.
  String? get reason => switch (task?.outcome) {
    'job errors' => null,
    final outcome => outcome,
  };

  /// The page that shows it.
  String get route => switch (kind) {
    PveConcernKind.quorum => ServiceRoutes.proxmoxSystem,
    PveConcernKind.node => ServiceRoutes.proxmoxNode(node?.name ?? title),
    PveConcernKind.guest => switch (guest) {
      final guest? => ServiceRoutes.proxmoxGuest(guest.vmid),
      null => ServiceRoutes.proxmoxGuests,
    },
    PveConcernKind.storage => switch (storage) {
      final storage? => ServiceRoutes.proxmoxStore(
        storage.name,
        node: storage.node,
      ),
      null => ServiceRoutes.proxmoxStorage,
    },
    PveConcernKind.backup => switch (task) {
      final task? => ServiceRoutes.proxmoxTask(task.upid),
      null => ServiceRoutes.proxmoxTasks,
    },
  };

  @override
  bool operator ==(Object other) =>
      other is PveConcern &&
      other.kind == kind &&
      other.identity == identity &&
      other.title == title &&
      other.detail == detail;

  @override
  int get hashCode => Object.hash(kind, identity, title, detail);
}

/// The faults in [reading], the ones that reach furthest first.
List<PveConcern> pveConcerns(PveReading reading) => [
  if (reading.quorate == false)
    PveConcern(
      kind: PveConcernKind.quorum,
      title: reading.clusterName ?? 'The cluster',
      detail: 'too few nodes agree, so nothing can be changed',
    ),
  for (final node in reading.nodes)
    if (node.online == false)
      PveConcern(
        kind: PveConcernKind.node,
        title: node.name,
        detail: 'the cluster cannot reach it',
        tone: StatusTone.error,
        node: node,
      ),
  for (final guest in reading.guests)
    if (guest.hasFault)
      PveConcern(
        kind: PveConcernKind.guest,
        title: guest.name,
        detail: guest.haState == 'error'
            ? 'high availability gave up on it'
            : 'hibernating it did not finish',
        guest: guest,
      ),
  for (final storage in reading.distinctStorages)
    // Every storage of a node that is off is out of reach, and the node says
    // so already.
    if (reading.node(storage.node)?.online ?? true)
      if (!storage.available || storage.isNearFull)
        PveConcern(
          kind: PveConcernKind.storage,
          title: storage.name,
          detail: storage.available
              ? pveStorageStateWord(storage)
              : 'the node cannot reach it',
          storage: storage,
        ),
  for (final task in pveFailedBackups(reading.tasks))
    PveConcern(
      kind: PveConcernKind.backup,
      title: switch (task.vmid) {
        final vmid? => reading.guest(vmid)?.name ?? 'Guest $vmid',
        null => 'Backup on ${task.node}',
      },
      detail: 'its last backup failed',
      task: task,
    ),
];

/// The backups that failed and were not made up for: the last one of each
/// guest or job, where it did not go well.
List<PveTask> pveFailedBackups(List<PveTask> tasks) {
  final seen = <String>{};
  return [
    // Newest first, so the first of each is its last.
    for (final task in tasks)
      if (task.type == 'vzdump' &&
          !task.isRunning &&
          !task.wasStopped &&
          seen.add(task.id ?? task.node) &&
          task.failed)
        task,
  ];
}
