import 'package:dio/dio.dart';

import 'package:cupola/core/capability/permission_refusal.dart';
import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/core/network/write_outcome.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/domain/pve_access.dart';

/// Proxmox answered, and the answer was no.
///
/// Its own sentence is shown as it wrote it: `VM 100 already running` says
/// more than any status. From 9 on it is in the body; before, only in the
/// status line, so both are read.
class PveRefused
    implements
        Exception,
        HasFailureReason,
        HasFailureDetail,
        HasPermissionRefusal,
        ServiceRefusedWrite {
  const PveRefused({
    required this.status,
    required this.message,
    this.fields = const {},
    this.missing,
  });

  final int status;
  final String message;

  /// What it says of single parameters, by their names: a form puts each under
  /// its field.
  final Map<String, String> fields;

  /// The privilege it asked for, when that is what was missing.
  final PveNeed? missing;

  @override
  ServiceFailureReason get reason => switch (status) {
    401 => ServiceFailureReason.unauthorized,
    // The token is right and holds less than this needs. The fix is a
    // permission in Proxmox, never the token typed again.
    403 => ServiceFailureReason.unknown,
    _ => ServiceFailureReason.unknown,
  };

  @override
  bool get isPermissionRefusal => status == 403;

  @override
  String get failureDetail => switch (this) {
    PveRefused(:final missing?) =>
      'This token needs ${missing.words}. Add it in Proxmox under Datacenter, '
          'Permissions.',
    PveRefused(status: 401) =>
      'Proxmox refused the API token. Check the token ID and its secret, and '
          'that it has not expired.',
    PveRefused(:final fields) when fields.isNotEmpty => [
      for (final entry in fields.entries) '${entry.key}: ${entry.value}',
    ].join('\n'),
    _ => message,
  };

  @override
  String toString() => 'PveRefused($status, $message)';
}

/// Proxmox answered, but the node the call was about did not answer it.
class PveNodeUnanswered
    implements Exception, HasFailureReason, HasFailureDetail {
  const PveNodeUnanswered(this.node);

  final String? node;

  @override
  ServiceFailureReason get reason => ServiceFailureReason.serverError;

  @override
  String get failureDetail =>
      'Proxmox answered, and ${node ?? 'the node this is about'} did not '
      'answer it.';

  @override
  String toString() => 'PveNodeUnanswered($node)';
}

/// A task Proxmox took on and did not finish well. The task has the whole log.
class PveTaskFailed
    implements
        Exception,
        HasFailureReason,
        HasFailureDetail,
        ServiceRefusedWrite {
  const PveTaskFailed(this.task);

  final PveTask task;

  @override
  ServiceFailureReason get reason => ServiceFailureReason.unknown;

  @override
  String get failureDetail =>
      task.outcome ?? 'The task ended without saying how.';

  @override
  String toString() => 'PveTaskFailed(${task.type}, ${task.outcome})';
}

/// The client would not send it: the connection is set to go less far.
class PveHeldBack
    implements
        Exception,
        HasFailureReason,
        HasFailureDetail,
        ServiceRefusedWrite {
  const PveHeldBack(this.needed);

  final PveControl needed;

  @override
  ServiceFailureReason get reason => ServiceFailureReason.unknown;

  @override
  String get failureDetail => pveControlSentence(needed);

  @override
  String toString() => 'PveHeldBack(${needed.name})';
}

/// The sentence of a control Cupola's own lock holds back.
String pveControlSentence(PveControl needed) => switch (needed) {
  PveControl.full =>
    'This needs full control. Allow it in System, What Cupola may do.',
  _ =>
    'Cupola is set to look only on this Proxmox. Allow everyday commands in '
        'System, What Cupola may do.',
};

/// The address is http://, and the token would cross the network in clear.
class PveInsecureTransport
    implements
        Exception,
        HasFailureReason,
        HasFailureDetail,
        ServiceRefusedWrite {
  const PveInsecureTransport();

  static const explanation =
      'An API token can run your machines, so Cupola does not send it over '
      'http://. Proxmox serves https:// on port 8006; a self-signed '
      'certificate works, and Cupola offers to trust it when you test the '
      'connection.';

  @override
  ServiceFailureReason get reason => ServiceFailureReason.insecureTransport;

  @override
  String get failureDetail => 'Proxmox needs an https:// address. $explanation';

  @override
  String toString() => 'PveInsecureTransport()';
}

/// What Proxmox said in [error], or [error] itself when Proxmox did not speak:
/// silence, a certificate, a gateway's page keep the words the app has for
/// them.
Object pveFailureOf(DioException error, {required String path}) {
  final response = error.response;
  final status = response?.statusCode;
  if (response == null || status == null) return error;
  if (error.error is AccessGatewayAnswer) return error;
  final body = mapOrNull(response.data);
  // 595 to 599 are its own, for a node it could not ask on our behalf.
  if (status >= 595 && status <= 599) {
    return PveNodeUnanswered(
      RegExp(r'^/nodes/([^/]+)').firstMatch(path)?.group(1),
    );
  }
  final ours =
      (body?.containsKey('data') ?? false) ||
      (response.headers.value('server') ?? '').startsWith('pve-api-daemon');
  if (!ours) return error;

  final said =
      stringOrNull(body?['message']) ??
      stringOrNull(response.statusMessage) ??
      'Proxmox answered $status.';
  return PveRefused(
    status: status,
    message: _sentence(said),
    fields: {
      for (final entry in (mapOrNull(body?['errors']) ?? const {}).entries)
        entry.key: _sentence('${entry.value}'),
    },
    missing: status == 403 ? pveNeedIn(said) : null,
  );
}

/// Why there is nothing to show when the part of Proxmox [error] is about was
/// never put on this server: Ceph, ZFS. That is how the server is, not a fault.
/// Null for everything else.
String? pveAbsence(Object? error) {
  if (error is! PveRefused) return null;
  final said = error.message.toLowerCase();
  if (said.contains('ceph') &&
      (said.contains('not installed') ||
          said.contains('not initialized') ||
          said.contains('not fully configured'))) {
    return 'Ceph is not set up here.';
  }
  if (said.contains('zfsutils-linux not installed')) {
    return 'ZFS is not installed on this node.';
  }
  if (said.contains('ha groups have been migrated')) {
    return 'This Proxmox keeps its groups as HA rules.';
  }
  if (said.contains('not installed')) return error.failureDetail;
  return null;
}

/// The path and privileges of `Permission check failed (/vms/100,
/// VM.PowerMgmt)`. Null for a refusal worded otherwise.
PveNeed? pveNeedIn(String message) {
  final match = RegExp(r'\((/[^,)]*),\s*([^)]+)\)').firstMatch(message);
  if (match == null) return null;
  final privileges = match
      .group(2)!
      .split(RegExp(r'[|,\s]+'))
      .where((privilege) => privilege.contains('.'))
      .toList();
  if (privileges.isEmpty) return null;
  return PveNeed([match.group(1)!], privileges);
}

String _sentence(String text) =>
    text.trim().replaceAll(RegExp(r'\s*\n\s*'), ' ');
