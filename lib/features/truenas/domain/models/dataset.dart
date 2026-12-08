import 'package:cupola/core/utils/dynamic_map_utils.dart';

/// Reads the `parsed` (numeric) value out of a ZFS property object
/// (`{value, rawvalue, parsed, source}`), or a bare number.
int? _propInt(dynamic prop) {
  if (prop is Map) {
    return intOrNull(prop['parsed']) ?? intOrNull(prop['rawvalue']);
  }
  return intOrNull(prop);
}

/// Reads the display `value` out of a ZFS property object, or a bare string.
String? _propString(dynamic prop) {
  if (prop is Map) {
    return stringOrNull(prop['value']) ?? stringOrNull(prop['rawvalue']);
  }
  return stringOrNull(prop);
}

/// A ZFS dataset or zvol from `pool.dataset.query`.
class TrueNasDataset {
  final String id;
  final String name;
  final String pool;
  final String type; // FILESYSTEM | VOLUME
  final int? usedBytes;
  final int? availableBytes;
  final int? quotaBytes;
  final int? volsizeBytes;
  final String? compression;
  final String? compressionRatio;
  final String? recordsize;
  final String? dedup;
  final String? comments;
  final String? mountpoint;
  final bool encrypted;

  /// Whether an encrypted dataset's key is not loaded. Null when the server
  /// did not say, or when the dataset is not encrypted.
  final bool? locked;
  final List<TrueNasDataset> children;

  const TrueNasDataset({
    required this.id,
    required this.name,
    required this.pool,
    required this.type,
    this.usedBytes,
    this.availableBytes,
    this.quotaBytes,
    this.volsizeBytes,
    this.compression,
    this.compressionRatio,
    this.recordsize,
    this.dedup,
    this.comments,
    this.mountpoint,
    this.encrypted = false,
    this.locked,
    this.children = const [],
  });

  bool get isVolume => type.toUpperCase() == 'VOLUME';

  /// The trailing path segment (display name), e.g. `media` from `tank/media`.
  String get shortName {
    final idx = id.lastIndexOf('/');
    return idx >= 0 ? id.substring(idx + 1) : id;
  }

  factory TrueNasDataset.fromJson(Map<String, dynamic> json) {
    final childrenJson = json['children'];
    final keyLoaded = json['key_loaded'];
    final children = <TrueNasDataset>[];
    if (childrenJson is List) {
      for (final child in childrenJson) {
        final map = mapOrNull(child);
        if (map != null) children.add(TrueNasDataset.fromJson(map));
      }
    }
    return TrueNasDataset(
      id: stringOrNull(json['id']) ?? stringOrNull(json['name']) ?? '',
      name: stringOrNull(json['name']) ?? '',
      pool: stringOrNull(json['pool']) ?? '',
      type: stringOrNull(json['type']) ?? 'FILESYSTEM',
      usedBytes: _propInt(json['used']),
      availableBytes: _propInt(json['available']),
      quotaBytes: _propInt(json['quota']),
      volsizeBytes: _propInt(json['volsize']),
      compression: _propString(json['compression']),
      compressionRatio: _propString(json['compressratio']),
      recordsize: _propString(json['recordsize']),
      dedup: _propString(json['deduplication']) ?? _propString(json['dedup']),
      comments: _propString(json['comments']),
      mountpoint: stringOrNull(json['mountpoint']),
      encrypted: json['encrypted'] == true,
      // The middleware derives `locked` from `key_loaded`; read the flag when
      // it is there, and the key state when only that is.
      locked: switch ((json['locked'], keyLoaded)) {
        (final bool locked, _) => locked,
        (_, final bool loaded) => !loaded,
        _ => null,
      },
      children: children,
    );
  }
}

/// A ZFS snapshot from `zfs.snapshot.query` / `pool.snapshot.query`.
///
/// The list call reads names only (`select: ['name']`), so a list row carries
/// just [id], [name] and [dataset]; its used space and creation date come from
/// the one-snapshot read, see `getSnapshotDetail`.
class TrueNasSnapshot {
  final String id;
  final String name;
  final String dataset;
  final int? usedBytes;
  final int? createdMs;

  const TrueNasSnapshot({
    required this.id,
    required this.name,
    required this.dataset,
    this.usedBytes,
    this.createdMs,
  });

  factory TrueNasSnapshot.fromJson(Map<String, dynamic> json) {
    final props = mapOrNull(json['properties']);
    final created = props?['creation'];
    int? createdMs;
    if (created is Map) {
      final parsed = created['parsed'];
      if (parsed is Map) {
        // TrueNAS serialises ZFS timestamps as `{'$date': <ms since epoch>}`,
        // the same shape `alert.list` uses. Discarding it (the previous
        // behaviour) left every snapshot with no creation date at all.
        createdMs = intOrNull(parsed[r'$date']);
      } else {
        // A bare `parsed` is epoch *seconds*.
        final seconds = intOrNull(parsed);
        if (seconds != null) createdMs = seconds * 1000;
      }
    }
    // A full name is `dataset@snapshot`; the list shape carries the parts as
    // their own keys, and either way the pieces are read the same.
    final fullName = stringOrNull(json['name']) ?? '';
    final at = fullName.indexOf('@');
    return TrueNasSnapshot(
      id: stringOrNull(json['id']) ?? fullName,
      name:
          stringOrNull(json['snapshot_name']) ??
          (at >= 0 ? fullName.substring(at + 1) : fullName),
      dataset:
          stringOrNull(json['dataset']) ??
          (at >= 0 ? fullName.substring(0, at) : ''),
      usedBytes: _propInt(props?['used']),
      createdMs: createdMs,
    );
  }
}

/// Newest name first, the order TrueNAS's own snapshot page reads. Names that
/// are automatic timestamps (`auto-2026-12-08_00-00`) sort newest first by
/// their text; a manual name sorts among them by its plain text. Equal names
/// keep the server's order (a stable sort over the indexes).
List<TrueNasSnapshot> snapshotsByNameNewestFirst(
  List<TrueNasSnapshot> snapshots,
) {
  final order = List<int>.generate(snapshots.length, (i) => i)
    ..sort((a, b) {
      final byName = snapshots[b].name.compareTo(snapshots[a].name);
      return byName != 0 ? byName : a.compareTo(b);
    });
  return [for (final i in order) snapshots[i]];
}

/// One thing that uses a dataset, from `pool.dataset.attachments`: a share
/// service ([type], e.g. `SMB Share`), the service's key ([service]), and the
/// names of the attachments under it (a share's path, an app's name, a VM's).
class TrueNasDatasetAttachment {
  final String type;
  final String? service;
  final List<String> names;

  const TrueNasDatasetAttachment({
    required this.type,
    this.service,
    this.names = const [],
  });

  factory TrueNasDatasetAttachment.fromJson(Map<String, dynamic> json) {
    final raw = json['attachments'];
    return TrueNasDatasetAttachment(
      type: stringOrNull(json['type']) ?? '',
      service: stringOrNull(json['service']),
      names: raw is List
          ? [for (final name in raw) ?stringOrNull(name)]
          : const [],
    );
  }
}

/// The parts of `filesystem.stat` the dataset page reads: who owns the
/// mountpoint, its permission bits, and whether an access list is set (then
/// the bits do not describe the access).
class TrueNasFileStat {
  final int mode;
  final int? uid;
  final int? gid;
  final String? user;
  final String? group;
  final bool acl;

  const TrueNasFileStat({
    required this.mode,
    this.uid,
    this.gid,
    this.user,
    this.group,
    this.acl = false,
  });

  factory TrueNasFileStat.fromJson(Map<String, dynamic> json) {
    final mode = intOrNull(json['mode']);
    if (mode == null) {
      throw const FormatException('filesystem.stat without a mode');
    }
    return TrueNasFileStat(
      mode: mode,
      uid: intOrNull(json['uid']),
      gid: intOrNull(json['gid']),
      user: stringOrNull(json['user']),
      group: stringOrNull(json['group']),
      acl: json['acl'] == true,
    );
  }
}
