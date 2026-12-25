import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;

import 'package:material_symbols_icons/symbols.dart';
import 'package:cupola/core/utils/service_action.dart';

import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/utils/unit_space.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/home/data/home_live.dart';
import 'package:cupola/features/transmission/data/transmission_client.dart';
import 'package:cupola/features/transmission/domain/models/transmission_models.dart';
import 'package:cupola/features/transmission/presentation/transmission_provider.dart';

/// The providers a queue write moves, named once: the list, the daemon's
/// counters and its session settings.
///
/// Transmission's write methods return an empty `arguments` with no per-id
/// outcome and no echo of what was applied, so re-reading is the only way to
/// know what actually happened: every torrent command in the queue and on the
/// detail page passes these.
final transmissionReadAfterWrite = <ProviderOrFamily>[
  transmissionTorrentsProvider,
  transmissionStatsProvider,
  transmissionSessionProvider,
];

/// Runs a [TransmissionClient] mutation with the shared plumbing: resolve the
/// client, await [action], invalidate [invalidate] providers and report the
/// outcome. Returns whether the mutation was accepted.
///
/// Simpler than its NZBGet counterpart, and for a reason worth recording:
/// NZBGet signals a refused command by answering HTTP 200 with `{"result":
/// false}`, so its wrapper has to inspect the return value. Transmission never
/// does that. A refusal comes back as a `result` string that is not
/// `"success"`, and [TransmissionClient] has already turned that into a thrown
/// [TransmissionException] carrying the server's own words. So "did it work" is
/// exactly "did it throw", and there is no `_isRejection` equivalent to get
/// wrong.
///
/// The flip side, and the reason [invalidate] is not optional in practice:
/// Transmission's write methods return an empty `arguments` with no per-id
/// outcome and no echo of what was applied. Re-reading is the only way to know
/// what actually happened, so every caller passes the providers that answer
/// that question.
///
/// Transmission keeps its Basic credentials in the `Authorization` header and
/// never in the URL, and [TransmissionException.message] is always either a
/// static sentence or the server's own error string, so the `$e` interpolated
/// below cannot carry the password.
Future<bool> runTransmissionAction(
  BuildContext context,
  WidgetRef ref, {
  required Future<void> Function(TransmissionClient client) action,
  String? successMessage,
  required String failureMessage,
  List<ProviderOrFamily> invalidate = const [],
}) {
  final client = ref.read(transmissionClientProvider);
  return runServiceAction(
    context,
    ref,
    action: () => action(client),
    successMessage: successMessage,
    failureMessage: failureMessage,
    invalidate: invalidate,
    // A rejected command usually means the queue moved under us, and
    // re-reading is what shows the user what is there now.
    refreshOnFailure: true,
  );
}

/// What an attempt to add a torrent came to.
enum TransmissionAddVerdict {
  /// `torrent-added`.
  added,

  /// `torrent-duplicate`: `result` said `"success"`, and nothing was added.
  duplicate,

  /// The daemon read the request and refused it, in its own words.
  refused,

  /// The request never reached the RPC handler: no route, a TLS failure, the
  /// credentials or a whitelist turned it away, so nothing can have been
  /// added.
  notSent,

  /// The request may have arrived and no answer came back: a timeout, a 5xx,
  /// a reply this app could not read. The torrent may or may not be there.
  unconfirmed,
}

/// The sentence the Add torrent flow shows for a [TransmissionAddVerdict].
@immutable
class TransmissionAddReport {
  const TransmissionAddReport(this.verdict, this.message, {this.detail});

  /// Read from the add's outcome, or from what it threw.
  ///
  /// "Did it work" is not "did it throw" here, which is why this flow does not
  /// go through [runTransmissionAction]: a duplicate is a success on the wire
  /// and a failure to the user, and a timeout is a failure on the wire that may
  /// still have added the torrent. Each gets its own sentence, and none of them
  /// is "Torrent added".
  factory TransmissionAddReport.from({
    ({TransmissionTorrent? torrent, bool isDuplicate})? outcome,
    Object? error,
  }) {
    if (error == null && outcome != null) {
      return outcome.isDuplicate
          ? TransmissionAddReport(
              TransmissionAddVerdict.duplicate,
              'Already in Transmission',
              detail: outcome.torrent?.name,
            )
          : const TransmissionAddReport(
              TransmissionAddVerdict.added,
              'Torrent added',
            );
    }
    if (error is TransmissionException) {
      if (error.rejectedByDaemon) {
        return TransmissionAddReport(
          TransmissionAddVerdict.refused,
          'Transmission refused the torrent',
          detail: error.message,
        );
      }
      return switch (error.reason) {
        ServiceFailureReason.unreachable ||
        ServiceFailureReason.unreachableAtBoth ||
        ServiceFailureReason.tls ||
        ServiceFailureReason.plainHttp ||
        ServiceFailureReason.noSecureConnection ||
        ServiceFailureReason.localNetworkBlocked ||
        ServiceFailureReason.unauthorized ||
        ServiceFailureReason.addressRefused ||
        // The password never left the device's storage.
        ServiceFailureReason.secretUnread ||
        // Seerr's own two: never Transmission's, refused before anything
        // reached the daemon if they ever were.
        ServiceFailureReason.sessionEnded ||
        ServiceFailureReason.setupUnfinished ||
        ServiceFailureReason.csrfRefused ||
        // Away from the only network that reaches the daemon: never sent.
        ServiceFailureReason.onlyAtHome ||
        ServiceFailureReason.notFound ||
        ServiceFailureReason.redirected ||
        // The gateway answered in the daemon's place: nothing reached it.
        ServiceFailureReason.accessGateway ||
        ServiceFailureReason.insecureTransport => TransmissionAddReport(
          TransmissionAddVerdict.notSent,
          'The torrent was not added',
          detail: error.message,
        ),
        ServiceFailureReason.timeout ||
        ServiceFailureReason.serverError ||
        ServiceFailureReason.invalidResponse ||
        ServiceFailureReason.unknown => TransmissionAddReport(
          TransmissionAddVerdict.unconfirmed,
          _unconfirmed,
          detail: error.message,
        ),
      };
    }
    return TransmissionAddReport(
      TransmissionAddVerdict.unconfirmed,
      _unconfirmed,
      detail: error == null ? null : failureDiagnostic(error),
    );
  }

  static const _unconfirmed =
      'Transmission did not confirm the add. Check the queue before adding it '
      'again.';

  final TransmissionAddVerdict verdict;
  final String message;

  /// The daemon's words, the transport's, or the duplicate's name.
  final String? detail;
}

/// Hands [link] (or [file]) to the daemon and says what came of it; see
/// [TransmissionAddReport.from]. The queue is re-read whatever the outcome.
///
/// [file], when given, is a `.torrent` file's bytes and [link] is ignored.
/// [downloadDir] is the folder the torrent lands in, on the daemon's
/// filesystem, and [labels] the labels it wears from the first tick: both are
/// left to the daemon's own defaults when null or empty.
Future<TransmissionAddVerdict> runTransmissionAdd(
  BuildContext context,
  WidgetRef ref,
  String link, {
  Uint8List? file,
  String? downloadDir,
  List<String>? labels,
  List<ProviderOrFamily> invalidate = const [],
}) async {
  // Not [ref] after the `await`: it dies with the page that asked.
  final container = ProviderScope.containerOf(context, listen: false);
  TransmissionAddReport report;
  try {
    final client = ref.read(transmissionClientProvider);
    try {
      report = TransmissionAddReport.from(
        outcome: file != null
            ? await client.addTorrentFile(
                file,
                downloadDir: downloadDir,
                labels: labels,
              )
            : await client.addTorrent(
                link,
                downloadDir: downloadDir,
                labels: labels,
              ),
      );
    } catch (e) {
      report = TransmissionAddReport.from(error: e);
    }
  } catch (e) {
    // No client, so no request left the device.
    report = TransmissionAddReport(
      TransmissionAddVerdict.notSent,
      'The torrent was not added',
      detail: 'Transmission is not set up here, so nothing was sent.',
    );
  }
  for (final provider in invalidate) {
    container.invalidate(provider);
  }
  // The Home and Activity read the queue rather than watching it, so a torrent
  // that was added is missing from both until their own poll: the other three
  // clients' adds re-read it here, and this one used to leave it to the clock.
  readDownloadsAfterWrite(container, invalidate);
  if (context.mounted) {
    switch (report.verdict) {
      case TransmissionAddVerdict.added:
        SnackBarHelper.success(context, report.message);
      case TransmissionAddVerdict.duplicate:
        SnackBarHelper.info(context, report.message, detail: report.detail);
      case TransmissionAddVerdict.refused ||
          TransmissionAddVerdict.notSent ||
          TransmissionAddVerdict.unconfirmed:
        SnackBarHelper.error(context, report.message, detail: report.detail);
    }
  }
  return report.verdict;
}

/// Asks for one torrent's own limit and writes it, in the API's KB/s.
///
/// The row menu and the detail page's Actions tab ask the same question, so
/// the dialog, its start value and the write live here once. The field
/// starts from the limit the daemon reported when there is one in force:
/// Transmission keeps the number while the `*Limited` flag is off, so a
/// limit that is switched off starts empty rather than at a figure that is
/// not being applied. Zero is how *no limit* is written, and a result that
/// is not a figure writes nothing rather than clearing a live limit.
Future<void> setTransmissionTorrentLimit(
  BuildContext context,
  WidgetRef ref,
  TransmissionTorrent torrent, {
  required bool isDownload,
}) async {
  final currentKb = isDownload ? torrent.downloadLimit : torrent.uploadLimit;
  final inForce = isDownload ? torrent.downloadLimited : torrent.uploadLimited;
  final result = await showSpeedLimitDialog(
    context,
    title: isDownload ? 'Download limit' : 'Upload limit',
    currentLimitBytes: inForce && currentKb > 0 ? currentKb * 1024 : 0,
  );
  if (result == null || !context.mounted) return;
  final bytes = result.bytesPerSecond;
  if (bytes == null) return;
  // Never rounded down to nothing: zero is how "no limit" is written.
  final kb = bytes == 0 ? 0 : math.max(1, (bytes / 1024).round());
  final label = kb == 0 ? 'cleared' : withUnit(kb, 'KB/s');
  await runTransmissionAction(
    context,
    ref,
    action: (c) => isDownload
        ? c.setSpeedLimits([torrent.rpcId], downloadKbPerSec: kb)
        : c.setSpeedLimits([torrent.rpcId], uploadKbPerSec: kb),
    successMessage: isDownload
        ? 'Download limit set to $label'
        : 'Upload limit set to $label',
    failureMessage: isDownload
        ? 'Could not set the download limit'
        : 'Could not set the upload limit',
    invalidate: transmissionReadAfterWrite,
  );
}

/// Confirms a removal, with deleting the downloaded files as a separate,
/// off-by-default choice.
///
/// Two decisions, not one. Removing a torrent from the daemon is recoverable:
/// re-add it and it re-checks. Deleting its data is not: Transmission unlinks
/// the files and nothing goes to a trash. Folding them into a single "Delete"
/// button is how people lose a library, so the destructive half is a checkbox
/// the user has to reach for, and once they do, the button's own words change
/// to *Remove and delete files*. Nothing turns red: red means unreachable and
/// nothing else.
///
/// Gives whether it was removed.
Future<bool> confirmRemoveTransmissionTorrent(
  BuildContext context,
  WidgetRef ref,
  TransmissionTorrent torrent,
) async {
  final result = await showAppConfirmDialog(
    context: context,
    icon: Symbols.delete_rounded,
    title: 'Remove ${torrent.name}?',
    message:
        'It stops downloading and leaves the list. The files it has already '
        'written stay on disk unless you also tick the box below.',
    confirmLabel: 'Remove torrent',
    confirmLabelFor: (checked) =>
        checked('deleteData') ? 'Remove and delete files' : 'Remove torrent',
    options: const [
      AppConfirmOption(
        key: 'deleteData',
        label: 'Also delete the downloaded files',
        subtitle:
            'Removes the data from the Transmission host. This cannot be '
            'undone.',
      ),
    ],
  );

  if (!result.confirmed || !context.mounted) return false;

  final deleteData = result.option('deleteData');
  return runTransmissionAction(
    context,
    ref,
    action: (c) =>
        c.removeTorrents([torrent.rpcId], deleteLocalData: deleteData),
    successMessage: deleteData ? 'Removed and files deleted' : 'Removed',
    failureMessage: 'Could not remove the torrent',
    invalidate: transmissionReadAfterWrite,
  );
}
