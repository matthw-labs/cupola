/// What Cupola may do on one Proxmox VE connection.
///
/// Two locks, and both have to be open. [PveControl] is Cupola's own: how far
/// the person lets the app go on this connection, which starts at looking and
/// is held by the client itself, so no screen can get past it. [PvePermissions]
/// is the server's: the privileges the token carries, read back from Proxmox.
library;

import 'package:flutter/foundation.dart';

import 'package:cupola/core/utils/dynamic_map_utils.dart';

/// How far Cupola goes on one connection. Every new connection only [look]s.
enum PveControl {
  /// Reads. The client sends nothing that changes the server.
  look,

  /// The everyday commands: start, stop, take a snapshot, run a backup.
  /// Nothing here deletes data or edits a configuration.
  operate,

  /// Everything the token may do: create, edit, delete, consoles, and the
  /// administration of the nodes and the datacenter.
  full;

  /// Whether a call that needs [needed] may be sent.
  bool allows(PveControl needed) => index >= needed.index;

  static PveControl fromName(String? name) =>
      values.where((level) => level.name == name).firstOrNull ?? look;
}

/// The control level a call needs, from its verb and its path under
/// `/api2/json`.
///
/// A closed list of what [PveControl.operate] may send, and everything else
/// that is not a read needs [PveControl.full]: a route nobody listed is held
/// back, never let through. Two reads are held back too, because they hand out
/// what is inside a machine rather than facts about it.
///
/// [parameters] are what goes with it, when they are known: a backup is an
/// everyday thing until it also deletes the older ones, which Proxmox does
/// unless it is told not to.
PveControl pveControlFor(
  String method,
  String path, {
  Map<String, Object?>? parameters,
}) {
  final verb = method.toUpperCase();
  if (verb == 'GET') {
    return _guardedReads.any((route) => route.hasMatch(path))
        ? PveControl.full
        : PveControl.look;
  }
  if (parameters != null && _backup.hasMatch(path)) {
    final keepsAll =
        '${parameters['remove']}' == '0' &&
        !parameters.containsKey('prune-backups');
    if (!keepsAll) return PveControl.full;
  }
  return _everyday.any((rule) => rule.$1 == verb && rule.$2.hasMatch(path))
      ? PveControl.operate
      : PveControl.full;
}

final RegExp _backup = RegExp(r'^/nodes/[^/]+/vzdump$');

final List<RegExp> _guardedReads = [
  RegExp(r'/agent/file-read$'),
  RegExp(r'/file-restore/download$'),
  RegExp(r'/vncwebsocket$'),
];

final List<(String, RegExp)> _everyday = [
  (
    'POST',
    RegExp(
      r'^/nodes/[^/]+/(qemu|lxc)/\d+/status/'
      r'(start|stop|shutdown|reboot|reset|suspend|resume)$',
    ),
  ),
  ('POST', RegExp(r'^/nodes/[^/]+/(qemu|lxc)/\d+/snapshot$')),
  ('POST', RegExp(r'^/nodes/[^/]+/(startall|stopall|suspendall)$')),
  ('POST', _backup),
  ('POST', RegExp(r'^/nodes/[^/]+/replication/[^/]+/schedule_now$')),
  ('POST', RegExp(r'^/nodes/[^/]+/apt/update$')),
  // Stops a running task. Finished ones are left alone by the server.
  ('DELETE', RegExp(r'^/nodes/[^/]+/tasks/[^/]+$')),
];

/// The privileges a token carries, path by path, as `GET /access/permissions`
/// answers them: `{"/vms": {"VM.Audit": 1}}`.
///
/// Proxmox keeps permissions on a tree. A path with entries of its own replaces
/// what its parents gave, and an entry marked 0 stops at its own path.
@immutable
class PvePermissions {
  const PvePermissions(this._paths);

  factory PvePermissions.fromJson(Object? body) {
    final paths = <String, Map<String, bool>>{};
    for (final MapEntry(:key, :value)
        in (mapOrNull(body) ?? const {}).entries) {
      paths[key] = {
        for (final entry in (mapOrNull(value) ?? const {}).entries)
          entry.key: '${entry.value}' == '1',
      };
    }
    return PvePermissions(paths);
  }

  /// Path to privilege to whether it goes on to what is under the path.
  final Map<String, Map<String, bool>> _paths;

  /// Whether the token has no privilege at all, which Proxmox gives one made
  /// with privilege separation and no permission of its own.
  bool get isEmpty => _paths.values.every((held) => held.isEmpty);

  /// Whether the token holds [privilege] on [path], its own entry first and
  /// then the nearest parent with one.
  bool has(String path, String privilege) {
    final own = _paths[path];
    if (own != null) return own.containsKey(privilege);
    var at = path;
    while (at != '/' && at.isNotEmpty) {
      final cut = at.lastIndexOf('/');
      at = cut <= 0 ? '/' : at.substring(0, cut);
      final held = _paths[at];
      if (held != null) return held[privilege] ?? false;
    }
    return false;
  }

  /// Whether the token holds one of [needs]: a need is a path and the
  /// privileges any of which will do.
  bool meets(PveNeed need) => need.anyOf.any(
    (privilege) => need.paths.any((path) => has(path, privilege)),
  );

  /// Every privilege held somewhere, sorted.
  List<String> get privileges =>
      {for (final held in _paths.values) ...held.keys}.toList()..sort();

  /// Whether the token can change anything at all.
  bool get canChangeSomething =>
      privileges.any((privilege) => !_readsOnly(privilege));

  /// Whether the token can hand out permissions, which is every permission:
  /// it can give itself the rest.
  bool get canGrantItself =>
      has('/', 'Permissions.Modify') || has('/access', 'Permissions.Modify');

  static bool _readsOnly(String privilege) =>
      privilege.endsWith('.Audit') || privilege == 'Sys.Syslog';

  @override
  bool operator ==(Object other) =>
      other is PvePermissions &&
      mapEquals(
        {for (final e in _paths.entries) e.key: e.value.toString()},
        {for (final e in other._paths.entries) e.key: e.value.toString()},
      );

  @override
  int get hashCode => Object.hashAll(_paths.keys);
}

/// What a control needs of the token: one of [anyOf] on one of [paths].
@immutable
class PveNeed {
  const PveNeed(this.paths, this.anyOf);

  /// One privilege on one path.
  PveNeed.on(String path, String privilege)
    : paths = [path],
      anyOf = [privilege];

  final List<String> paths;
  final List<String> anyOf;

  /// `VM.PowerMgmt on /vms/100`, for the sentence of a control that is held
  /// back.
  String get words => '${anyOf.first} on ${paths.first}';

  @override
  bool operator ==(Object other) =>
      other is PveNeed &&
      listEquals(paths, other.paths) &&
      listEquals(anyOf, other.anyOf);

  @override
  int get hashCode => Object.hash(Object.hashAll(paths), Object.hashAll(anyOf));
}

/// Why a control is held back, or that it is not.
sealed class PveHold {
  const PveHold();
}

/// Cupola is set to go less far than this needs.
final class PveHeldByControl extends PveHold {
  const PveHeldByControl(this.needed);

  final PveControl needed;
}

/// The token lacks a privilege.
final class PveHeldByToken extends PveHold {
  const PveHeldByToken(this.need);

  final PveNeed need;
}

/// Both locks of one connection.
@immutable
class PveAccess {
  const PveAccess({required this.control, this.permissions});

  final PveControl control;

  /// Null while they have not been read, or could not be. The server still
  /// answers for itself then, so nothing is held back on a guess.
  final PvePermissions? permissions;

  /// What holds back a control that needs [level] of Cupola and [need] of the
  /// token, or null when it may go. Cupola's own lock is named first: it is
  /// the one that can be opened from here.
  PveHold? hold(PveControl level, [PveNeed? need]) {
    if (!control.allows(level)) return PveHeldByControl(level);
    final held = permissions;
    if (need != null && held != null && !held.meets(need)) {
      return PveHeldByToken(need);
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is PveAccess &&
      other.control == control &&
      other.permissions == permissions;

  @override
  int get hashCode => Object.hash(control, permissions);
}
