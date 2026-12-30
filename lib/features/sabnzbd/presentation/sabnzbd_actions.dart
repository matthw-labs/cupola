import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;

import 'package:cupola/core/utils/service_action.dart';

import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/features/sabnzbd/data/sabnzbd_client.dart';
import 'package:cupola/features/sabnzbd/presentation/sabnzbd_provider.dart';

/// Runs a [SabnzbdClient] mutation with the shared plumbing: resolve the client,
/// await [action], invalidate [invalidate] providers on success and report the
/// outcome via [SnackBarHelper].
///
/// [SabnzbdClient] always throws a [SabnzbdException] whose message has been run
/// through [redactSabnzbdSecrets], so interpolating the error below can never
/// leak the API key that SABnzbd carries in the request URL (security §10.2 #7).
Future<bool> runSabnzbdAction(
  BuildContext context,
  WidgetRef ref, {
  required Future<void> Function(SabnzbdClient client) action,
  String? successMessage,
  required String failureMessage,
  List<ProviderOrFamily> invalidate = const [],
}) {
  final client = ref.read(sabnzbdClientProvider);
  return runServiceAction(
    context,
    ref,
    action: () => action(client),
    successMessage: successMessage,
    failureMessage: failureMessage,
    invalidate: invalidate,
    refreshOnFailure: true,
  );
}

/// Runs one bulk queue command and reports what SABnzbd actually acted on.
///
/// The reply names the jobs it acted on (`nzo_ids`), and that set can be
/// smaller than the request when a job finishes between the last poll and the
/// tap. Reporting the whole selection as done then would clear jobs that were
/// never removed. So the ids acted on are returned (empty when the call
/// failed, in which case [runServiceAction] has already said so), the full
/// [successMessage] is said only when the acted-on set covers the request,
/// and [partialMessage] says the partial outcome otherwise. A reply naming
/// no job at all is a failure, said through the error path.
Future<List<String>> runSabnzbdBulkAction(
  BuildContext context,
  WidgetRef ref, {
  required Future<List<String>> Function(SabnzbdClient client) action,
  required List<String> requestedIds,
  required String successMessage,
  required String Function(int actedCount, int requestedCount) partialMessage,
  required String failureMessage,
  List<ProviderOrFamily> invalidate = const [],
}) async {
  final client = ref.read(sabnzbdClientProvider);
  final say = outcomeSayer(context);
  var acted = <String>[];
  final ok = await runServiceAction(
    context,
    ref,
    action: () async {
      acted = await action(client);
      if (acted.isEmpty) {
        throw SabnzbdException(
          'SABnzbd acted on none of the ${requestedIds.length} jobs',
          refusedByService: true,
        );
      }
    },
    successMessage: null,
    failureMessage: failureMessage,
    invalidate: invalidate,
    refreshOnFailure: true,
  );
  if (!ok) return const [];
  final requested = requestedIds.toSet();
  final done = [
    for (final id in acted)
      if (requested.contains(id)) id,
  ];
  if (done.length >= requested.length) {
    say((at) => SnackBarHelper.success(at, successMessage));
    return done;
  }
  say(
    (at) =>
        SnackBarHelper.info(at, partialMessage(done.length, requested.length)),
  );
  return done;
}
