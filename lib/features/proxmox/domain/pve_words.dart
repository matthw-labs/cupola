/// What the rooms say of a guest, a node and a storage, in one place so a row,
/// a page and a screen reader say the same.
library;

import 'package:cupola/core/status/media_status.dart';
import 'package:cupola/core/utils/arr_activity_display.dart';
import 'package:cupola/core/utils/byte_format.dart';
import 'package:cupola/core/utils/duration_format.dart';
import 'package:cupola/core/utils/percent_format.dart';
import 'package:cupola/core/utils/string_utils.dart';
import 'package:cupola/features/proxmox/domain/models/pve_models.dart';

String pveCapital(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

/// `12% CPU`. Null where the machine did not say.
String? pveCpuWords(double? share) =>
    share == null ? null : '${formatPercent(share * 100)} CPU';

/// `2.1 of 4.0 GB`.
String? pveOfTotal(num? used, num? total) => switch ((used, total)) {
  (final used?, final total?) => formatBytesOfTotal(used, total),
  (final used?, null) => formatBytes(used),
  (null, final total?) => formatBytes(total),
  _ => null,
};

/// What a lock means: something is under way, or broke off and left it.
String pveLockWords(String lock) => switch (lock) {
  'backup' => 'Being backed up',
  'clone' => 'Being cloned',
  'create' => 'Being created',
  'destroyed' => 'Being deleted',
  'disk' => 'A disk is being changed',
  'fstrim' => 'Being trimmed',
  'migrate' => 'Being migrated',
  'mounted' => 'Mounted on the node',
  'rollback' => 'Being rolled back',
  'snapshot' => 'A snapshot is being taken',
  'snapshot-delete' => 'A snapshot is being deleted',
  'suspended' => 'Hibernated',
  'suspending' => 'Being hibernated',
  _ => 'Locked: $lock',
};

/// The one word of a guest's row.
String pveGuestStateWord(PveGuest guest) =>
    guest.isTemplate ? 'Template' : pveCapital(guest.state.word);

StatusTone pveGuestTone(PveGuest guest) => guest.hasFault
    ? StatusTone.warning
    : guest.isTemplate
    ? StatusTone.neutral
    : guest.state.tone;

/// The line under a guest's name: which one it is, and what it uses while it
/// runs. The node is said only where there are several.
String pveGuestDetail(PveGuest guest, {required bool severalNodes}) =>
    joinDisplayParts([
      guest.ref.label,
      if (severalNodes) guest.ref.node,
      if (guest.haState == 'error') 'high availability gave up on it',
      if (guest.lock case final lock? when lock != 'suspended')
        pveLockWords(lock),
      pveCpuWords(guest.cpu),
      if (guest.state.isUp) pveOfTotal(guest.memory, guest.maxMemory),
      ...guest.tags.take(3),
    ]);

/// How a node stands, for its row.
String pveNodeStateWord(PveNode node) => switch (node.online) {
  true => 'Running',
  false => 'Did not answer',
  null => 'Not known',
};

String pveNodeDetail(PveNode node, PveReading reading) {
  final guests = reading.guestsOn(node.name);
  final running = guests.where((guest) => guest.state.isUp).length;
  return joinDisplayParts([
    pveCpuWords(node.cpu),
    if (node.memory != null) pveOfTotal(node.memory, node.maxMemory),
    if (guests.isNotEmpty)
      '$running of ${countLabel(guests.length, 'guest')} running',
    if (node.uptime case final up?) 'up ${formatTimeSpan(up)}',
  ]);
}

/// `ZFS`, `Directory`: the kind of a storage in the words of Proxmox's own
/// page.
const Map<String, String> pveStorageKinds = {
  'btrfs': 'BTRFS',
  'cephfs': 'CephFS',
  'cifs': 'SMB',
  'dir': 'Directory',
  'esxi': 'ESXi',
  'iscsi': 'iSCSI',
  'iscsidirect': 'iSCSI direct',
  'lvm': 'LVM',
  'lvmthin': 'LVM thin',
  'nfs': 'NFS',
  'pbs': 'Backup Server',
  'rbd': 'Ceph RBD',
  'zfs': 'ZFS over iSCSI',
  'zfspool': 'ZFS',
};

String pveStorageKind(String? type) => pveStorageKinds[type] ?? type ?? '';

/// What a storage holds, by Proxmox's word for it.
const Map<String, String> pveContentWords = {
  'images': 'VM disks',
  'rootdir': 'Container disks',
  'backup': 'Backups',
  'iso': 'ISO images',
  'vztmpl': 'Container templates',
  'snippets': 'Snippets',
  'import': 'Images to import',
};

String pveStorageStateWord(PveStorage storage) => !storage.available
    ? 'Not available'
    : switch (storage.usedShare) {
        final share? => '${formatPercent(share * 100)} full',
        null => 'Available',
      };

String pveStorageDetail(PveStorage storage, {required bool severalNodes}) =>
    joinDisplayParts([
      pveStorageKind(storage.type),
      if (severalNodes) storage.shared ? 'shared' : storage.node,
      pveOfTotal(storage.used, storage.total),
    ]);
