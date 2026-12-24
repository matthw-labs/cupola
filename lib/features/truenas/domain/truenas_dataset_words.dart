import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/features/truenas/domain/models/dataset.dart';
import 'package:cupola/features/truenas/domain/truenas_words.dart';

/// One row of a dataset's "Used by" list: the sentence it reads, and the route
/// it opens (null when no page of this app shows that thing).
typedef TrueNasUsedBy = ({String label, String? route});

/// What the `virt` attachment means. TrueNAS keys containers and VMs on the
/// pool by that name, not by a machine: it means the pool holds their disks.
const _containersAndVms = 'Containers and VMs keep their disks here';

/// The "Used by" rows for [attachments], in the order TrueNAS gives them. A
/// share has no page of its own in this app (its edit sheet sits on the
/// Shares tab, keyed by nothing a route can name), so a share row is plain;
/// an app opens its page.
///
/// [appTitles] maps an app's id to its title, when the apps list has loaded:
/// an app reads its title, and its id until then. The route always uses the
/// id.
List<TrueNasUsedBy> datasetUsedBy(
  List<TrueNasDatasetAttachment> attachments, {
  Map<String, String> appTitles = const {},
}) {
  final rows = <TrueNasUsedBy>[];
  var sawVirtualization = false;
  for (final attachment in attachments) {
    final type = attachment.type.trim();
    if (type == 'Virtualization') {
      // One sentence whatever the name: the attachment is the pool itself.
      final named = attachment.names.any((name) => name.trim().isNotEmpty);
      if (named && !sawVirtualization) {
        sawVirtualization = true;
        rows.add((label: _containersAndVms, route: null));
      }
      continue;
    }
    for (final name in attachment.names) {
      final label = _usedByLabel(type, name, appTitles: appTitles);
      if (label == null) continue;
      rows.add((
        label: label,
        route: _isApp(type) && name.isNotEmpty
            ? ServiceRoutes.truenasApp(name)
            : null,
      ));
    }
  }
  return rows;
}

/// The question a delete of [dataset] asks before it runs: what is destroyed,
/// and what the server does to whatever uses it. It deletes the shares and
/// tasks on the dataset, and only stops the apps and VMs.
///
/// [attachments] null means that read failed: the question then says what
/// happens without the names, never that nothing uses the dataset.
({String title, String message, String confirmLabel}) datasetDeleteQuestion(
  TrueNasDataset dataset, {
  required bool hasChildren,
  required List<TrueNasDatasetAttachment>? attachments,
  Map<String, String> appTitles = const {},
}) {
  final id = dataset.id;
  final destroyed = hasChildren
      ? 'This permanently destroys "$id", every dataset under it, their '
            'snapshots and all their data. This cannot be undone.'
      : 'This permanently destroys "$id", its snapshots and all its data. '
            'This cannot be undone.';
  final uses = attachments == null
      ? const [
          'Could not read what uses it. Its shares and tasks are deleted too, '
              'and its apps and VMs stop.',
        ]
      : _whatADeleteTouches(attachments, appTitles: appTitles);
  return (
    title: 'Delete ${dataset.shortName}?',
    message: [destroyed, ...uses].join('\n\n'),
    confirmLabel: hasChildren
        ? 'Delete dataset and children'
        : 'Delete dataset',
  );
}

/// What a delete does to [attachments], a sentence for each kind of end.
List<String> _whatADeleteTouches(
  List<TrueNasDatasetAttachment> attachments, {
  required Map<String, String> appTitles,
}) {
  final deleted = <String>[];
  final stopped = <String>[];
  var holdsMachines = false;
  for (final attachment in attachments) {
    final type = attachment.type.trim();
    if (type == 'Virtualization') {
      holdsMachines |= attachment.names.any((name) => name.trim().isNotEmpty);
      continue;
    }
    final stops = _isApp(type) || type == 'VM' || type == 'Docker';
    for (final name in attachment.names) {
      final label = _usedByLabel(type, name, appTitles: appTitles);
      if (label != null) (stops ? stopped : deleted).add(label);
    }
  }
  return [
    if (deleted.isNotEmpty) 'Also deleted: ${deleted.join(', ')}.',
    if (stopped.isNotEmpty) 'Stopped: ${stopped.join(', ')}.',
    if (holdsMachines) '$_containersAndVms.',
  ];
}

bool _isApp(String type) => type.trim() == 'Apps';

/// The sentence for one attachment, or null when there is nothing to say.
String? _usedByLabel(
  String type,
  String name, {
  required Map<String, String> appTitles,
}) {
  final kind = switch (type) {
    'SMB Share' => 'SMB share',
    'NFS Share' => 'NFS share',
    'iSCSI Extent' => 'iSCSI extent',
    'NVMe-oF Namespace' => 'NVMe-oF namespace',
    'Apps' => 'App',
    'VM' => 'VM',
    'Replication' => 'Replication task',
    'CloudSync Task' => 'Cloud sync task',
    'Rsync Task' => 'Rsync task',
    'Snapshot Task' => 'Snapshot task',
    'Docker' => 'Docker',
    final other => other,
  };
  // A row names the thing: without a name there is nothing to say.
  final trimmedName = name.trim();
  if (trimmedName.isEmpty) return null;
  final title = _isApp(type) ? appTitles[trimmedName]?.trim() : null;
  final shown = title != null && title.isNotEmpty ? title : trimmedName;
  return kind.isEmpty ? shown : '$kind $shown';
}

/// The access a mode's permission bits grant, in words. Execute is left out:
/// on a dataset's mountpoint it is the right to enter a folder, which the
/// words for read and write already imply for anyone who can use the share.
///
/// [acl] set means an access list decides, and the bits do not say who can
/// do what, so the words say so instead.
String datasetAccessWord(int mode, {bool acl = false}) {
  if (acl) return 'Set by an access list';
  final owner = (mode >> 6) & 7;
  final group = (mode >> 3) & 7;
  final others = mode & 7;
  if (owner == 0 && group == 0 && others == 0) return 'No one has access';
  if (owner == group && group == others) return 'Everyone ${_bitsWord(owner)}';
  if (owner == group) {
    return 'Owner and group ${_bitsWord(owner)}; '
        'others ${_bitsWord(others)}';
  }
  if (group == others) {
    return 'Owner ${_bitsWord(owner)}; '
        'group and others ${_bitsWord(group)}';
  }
  return 'Owner ${_bitsWord(owner)}; '
      'group ${_bitsWord(group)}; '
      'others ${_bitsWord(others)}';
}

/// One class's read and write bits (the 3-bit value [bits]) in words.
String _bitsWord(int bits) {
  final read = bits & 4 != 0;
  final write = bits & 2 != 0;
  return switch ((read, write)) {
    (true, true) => 'read and write',
    (true, false) => 'read',
    (false, true) => 'write',
    _ => 'none',
  };
}

/// The owner as `user · group`: the names, or the numeric ids when a name
/// does not resolve on the server.
String datasetOwnerWord(TrueNasFileStat stat) {
  final user = stat.user ?? stat.uid?.toString() ?? '—';
  final group = stat.group ?? stat.gid?.toString() ?? '—';
  return '$user$dotSeparator$group';
}

/// The encryption row: `Not encrypted`, or the key state of an encrypted
/// dataset. Locked is a neutral state (the key is simply not loaded), not a
/// fault.
String datasetEncryptionWord({required bool encrypted, bool? locked}) {
  if (!encrypted) return 'Not encrypted';
  return switch (locked) {
    true => 'Encrypted\u00A0· locked',
    false => 'Encrypted\u00A0· unlocked',
    null => 'Encrypted',
  };
}

/// Compression and ratio on one line: `LZ4 · 1.02×`. The server's `1.02x`
/// reads with the multiplication sign. Null when neither is known.
String? datasetCompressionWord(String? compression, String? ratio) {
  final parts = [
    if (compression != null && compression.trim().isNotEmpty)
      compressionWord(compression),
    if (ratio != null && ratio.trim().isNotEmpty) _ratioWord(ratio.trim()),
  ];
  return parts.isEmpty ? null : parts.join(dotSeparator);
}

String _ratioWord(String ratio) =>
    ratio.endsWith('x') ? '${ratio.substring(0, ratio.length - 1)}×' : ratio;

/// The header line under a dataset's name: its used and available space, from
/// the sizes the page already formatted. Null when neither is known.
String? datasetSpaceLine({String? used, String? available}) {
  final parts = [
    if (used != null) '$used used',
    if (available != null) '$available available',
  ];
  return parts.isEmpty ? null : parts.join(dotSeparator);
}

/// The web UI path of a dataset's permissions editor. An access list is
/// edited by TrueNAS's ACL editor, which takes the mountpoint as its `path`
/// query: `/ui/datasets/acl/edit?path=/mnt/tank/media`. Otherwise the simple
/// editor, under `/ui/datasets/<id>/permissions/edit`, where the id is one
/// path segment, so its slashes are escaped: `tank/media` reads
/// `tank%2Fmedia`.
String datasetPermissionsPath(
  String datasetId, {
  String? mountpoint,
  bool acl = false,
}) {
  if (acl && mountpoint != null && mountpoint.isNotEmpty) {
    return '/ui/datasets/acl/edit?path=${Uri.encodeQueryComponent(mountpoint)}';
  }
  return '/ui/datasets/${Uri.encodeComponent(datasetId)}/permissions/edit';
}
