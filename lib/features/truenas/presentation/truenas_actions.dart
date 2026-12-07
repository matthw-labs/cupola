import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;

import 'package:cupola/core/capability/capability_copy.dart';
import 'package:cupola/core/utils/service_action.dart';
import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/features/truenas/presentation/truenas_capability.dart';

/// Runs a TrueNAS mutation with the shared plumbing: await [action],
/// invalidate the [invalidate] providers on success, and report the outcome
/// via `SnackBarHelper`.
///
/// A thin alias over [runServiceAction], which the whole app shares; kept as a
/// named entry point because every TrueNAS action flow reads through it, and
/// that is what wires the refusal path once for every TrueNAS write: an
/// EACCES from the middleware marks the connection the pages read through as
/// read-only and raises the refusal toast instead of a failure.
///
/// [connectionId] names the connection the call goes to when it is not the
/// one the app reads by default (a Home card about another NAS). The
/// refusal path marks that connection, never the default one.
Future<bool> runTrueNasAction(
  BuildContext context,
  WidgetRef ref, {
  required Future<void> Function() action,
  String? successMessage,
  required String failureMessage,
  List<ProviderOrFamily> invalidate = const [],
  String? connectionId,
}) {
  return runServiceAction(
    context,
    ref,
    action: action,
    successMessage: successMessage,
    failureMessage: failureMessage,
    invalidate: invalidate,
    capability: CapabilityTarget(
      connectionId: connectionId ?? readTrueNasConnectionId(ref),
      copy: trueNasCapabilityCopy,
    ),
  );
}

/// Fires a TrueNAS call whose reply can never arrive, and reports it in the
/// present tense.
///
/// [runTrueNasAction] awaits the call before it says anything, which is right
/// for every write in the app except two. `system.shutdown` and `system.reboot`
/// are executed by tearing down the middleware that would have answered them:
/// the socket dies mid-call, so the awaited future resolves (if it resolves at
/// all) to a connection error. On that path the *only* reachable outcome is
/// the red "could not shut down" snack, printed while the NAS is shutting down
/// perfectly well.
///
/// So this one does not await. It fires, drops the future (with a catch, or a
/// dead socket would raise an unhandled async error in the zone), and reports
/// immediately, in the present tense, because "shutting down" is the only
/// thing anyone here can honestly claim. Nothing invalidates: every provider
/// behind this screen is about to be unreachable, and re-fetching them would
/// only race the shutdown to an error card.
///
/// It cannot learn a refusal either, since it never sees the reply; the power
/// controls are gated on the probe alone, which is safe because reboot and
/// shutdown are `FULL_ADMIN`-only and the probe reads that unambiguously.
void runTrueNasDetachedAction(
  BuildContext context, {
  required Future<void> Function() action,
  required String message,
}) {
  unawaited(
    action().catchError((Object _) {
      // Deliberately silent. A failure here is indistinguishable from success:
      // both look like a socket that stopped answering.
    }),
  );
  SnackBarHelper.info(context, message);
}
