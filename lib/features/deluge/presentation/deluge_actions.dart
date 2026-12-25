import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;

import 'package:material_symbols_icons/symbols.dart';
import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/core/utils/service_action.dart';
import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/utils/unit_space.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/deluge/data/deluge_client.dart';
import 'package:cupola/features/deluge/domain/models/deluge_models.dart';
import 'package:cupola/features/deluge/presentation/deluge_provider.dart';
import 'package:cupola/features/home/data/home_live.dart';

/// The provider a queue write moves, named once: the torrents, the speeds and
/// the labels are one read ([delugeSnapshotProvider]).
///
/// Deluge's write methods answer nothing about what was applied, so re-reading
/// is the only way to know what actually happened: every torrent command in the
/// queue and on the detail page passes this.
final delugeReadAfterWrite = <ProviderOrFamily>[delugeSnapshotProvider];

/// Runs a [DelugeClient] mutation with the shared plumbing: resolve the client,
/// await [action], invalidate [invalidate] providers and report the outcome.
/// Returns whether the mutation was accepted.
///
/// "Did it work" is exactly "did it throw": the refusals Deluge writes as a
/// result (`core.remove_torrents`' list of what stayed) are turned into a
/// [DelugeException] by the client.
///
/// Deluge takes its password in a body and its session in a cookie, never in
/// the URL, and [DelugeException.message] is always either a static sentence or
/// Deluge's own first line, so the error printed after [failureMessage] cannot
/// carry either.
Future<bool> runDelugeAction(
  BuildContext context,
  WidgetRef ref, {
  required Future<void> Function(DelugeClient client) action,
  String? successMessage,
  required String failureMessage,
  List<ProviderOrFamily> invalidate = const [],
}) {
  final client = ref.read(delugeClientProvider);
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
enum DelugeAddVerdict {
  added,

  /// It is in, without the label it was meant to wear.
  addedWithoutLabel,

  /// Deluge already had it, and nothing was added.
  duplicate,

  /// Deluge read the request and refused it, in its own words.
  refused,

  /// The request never reached the daemon: no route, a TLS failure, a wrong
  /// password, a Web UI with no daemon behind it. Nothing can have been added.
  notSent,

  /// The request may have arrived and no answer came back: a timeout, a 5xx,
  /// a reply this app could not read. The torrent may or may not be there.
  unconfirmed,
}

/// The sentence the Add torrent flow shows for a [DelugeAddVerdict].
@immutable
class DelugeAddReport {
  const DelugeAddReport(this.verdict, this.message, {this.detail});

  /// Read from the add's outcome, or from what it threw.
  ///
  /// "Did it work" is not "did it throw" here, which is why this flow does not
  /// go through [runDelugeAction]: a duplicate is not a failure of anything,
  /// a missing label is not a missing torrent, and a timeout may still have
  /// added it. Each gets its own sentence, and none of them is "Torrent
  /// added".
  factory DelugeAddReport.from({DelugeAddOutcome? outcome, Object? error}) {
    if (error == null && outcome != null) {
      if (outcome.isDuplicate) {
        return const DelugeAddReport(
          DelugeAddVerdict.duplicate,
          'Already in Deluge',
        );
      }
      return outcome.labelFailure == null
          ? const DelugeAddReport(DelugeAddVerdict.added, 'Torrent added')
          : DelugeAddReport(
              DelugeAddVerdict.addedWithoutLabel,
              'Torrent added without its label',
              detail: outcome.labelFailure,
            );
    }
    if (error is DelugeException) {
      if (error.rejectedByDaemon) {
        return DelugeAddReport(
          DelugeAddVerdict.refused,
          'Deluge refused the torrent',
          detail: error.message,
        );
      }
      return _landed(error)
          ? DelugeAddReport(
              DelugeAddVerdict.unconfirmed,
              _unconfirmed,
              detail: error.message,
            )
          : DelugeAddReport(
              DelugeAddVerdict.notSent,
              'The torrent was not added',
              detail: error.message,
            );
    }
    return DelugeAddReport(
      DelugeAddVerdict.unconfirmed,
      _unconfirmed,
      detail: error == null ? null : failureDiagnostic(error),
    );
  }

  /// Whether the add may have been carried out although it failed.
  static bool _landed(DelugeException error) {
    // The Web UI said so itself before the add was handed to anybody.
    if (error is DelugeDaemonDetached) return false;
    return switch (error.reason) {
      ServiceFailureReason.timeout ||
      ServiceFailureReason.serverError ||
      ServiceFailureReason.invalidResponse ||
      ServiceFailureReason.unknown => true,
      ServiceFailureReason.unreachable ||
      ServiceFailureReason.unreachableAtBoth ||
      ServiceFailureReason.tls ||
      ServiceFailureReason.plainHttp ||
      ServiceFailureReason.noSecureConnection ||
      ServiceFailureReason.localNetworkBlocked ||
      ServiceFailureReason.unauthorized ||
      ServiceFailureReason.addressRefused ||
      ServiceFailureReason.secretUnread ||
      ServiceFailureReason.sessionEnded ||
      ServiceFailureReason.setupUnfinished ||
      ServiceFailureReason.csrfRefused ||
      ServiceFailureReason.onlyAtHome ||
      ServiceFailureReason.notFound ||
      ServiceFailureReason.redirected ||
      ServiceFailureReason.accessGateway ||
      ServiceFailureReason.insecureTransport => false,
    };
  }

  static const _unconfirmed =
      'Deluge did not confirm the add. Check the queue before adding it again.';

  final DelugeAddVerdict verdict;
  final String message;

  /// Deluge's words, or the transport's.
  final String? detail;
}

/// Hands [link] (or [file]) to the daemon and says what came of it; see
/// [DelugeAddReport.from]. The queue is re-read whatever the outcome.
///
/// [file], when given, is a `.torrent` file's bytes and [link] is ignored.
/// [downloadLocation] is the folder the torrent lands in, on the daemon's
/// filesystem, left to the daemon's own default when null or empty, and
/// [label] the one label it wears, created when Deluge does not hold it yet.
Future<DelugeAddVerdict> runDelugeAdd(
  BuildContext context,
  WidgetRef ref,
  String link, {
  Uint8List? file,
  String? downloadLocation,
  String? label,
  List<ProviderOrFamily> invalidate = const [],
}) async {
  // Not [ref] after the `await`: it dies with the page that asked.
  final container = ProviderScope.containerOf(context, listen: false);
  DelugeAddReport report;
  try {
    final client = ref.read(delugeClientProvider);
    try {
      report = DelugeAddReport.from(
        outcome: file != null
            ? await client.addTorrentFile(
                file,
                downloadLocation: downloadLocation,
                label: label,
              )
            : await client.addTorrent(
                link,
                downloadLocation: downloadLocation,
                label: label,
              ),
      );
    } catch (e) {
      report = DelugeAddReport.from(error: e);
    }
  } catch (e) {
    // No client, so no request left the device.
    report = const DelugeAddReport(
      DelugeAddVerdict.notSent,
      'The torrent was not added',
      detail: 'Deluge is not set up here, so nothing was sent.',
    );
  }
  for (final provider in invalidate) {
    container.invalidate(provider);
  }
  // The Home and Activity read the queue rather than watching it, so without
  // this a torrent that was added is missing from both until their own poll.
  readDownloadsAfterWrite(container, invalidate);
  if (context.mounted) {
    switch (report.verdict) {
      case DelugeAddVerdict.added:
        SnackBarHelper.success(context, report.message);
      case DelugeAddVerdict.duplicate || DelugeAddVerdict.addedWithoutLabel:
        SnackBarHelper.info(context, report.message, detail: report.detail);
      case DelugeAddVerdict.refused ||
          DelugeAddVerdict.notSent ||
          DelugeAddVerdict.unconfirmed:
        SnackBarHelper.error(context, report.message, detail: report.detail);
    }
  }
  return report.verdict;
}

/// Asks for one torrent's own limit and writes it, in the API's KiB/s.
///
/// The row menu and the detail page's Actions tab ask the same question, so
/// the dialog, its start value and the write live here once. Zero is how *no
/// limit* is written, and a result that is not a figure writes nothing rather
/// than clearing a live limit.
Future<void> setDelugeTorrentLimit(
  BuildContext context,
  WidgetRef ref,
  DelugeTorrent torrent, {
  required bool isDownload,
}) => _setLimit(
  context,
  ref,
  title: isDownload ? 'Download limit' : 'Upload limit',
  currentKb: isDownload ? torrent.downloadLimitKb : torrent.uploadLimitKb,
  write: (client, kb) => isDownload
      ? client.setSpeedLimits([torrent.hash], downloadKbPerSec: kb)
      : client.setSpeedLimits([torrent.hash], uploadKbPerSec: kb),
  invalidate: delugeReadAfterWrite,
);

/// Asks for the daemon's global limit and writes it: the band's overflow menu
/// and the Session tab. Deluge has no second set of limits to switch to, so
/// this is where the other torrent clients keep their slow mode.
Future<void> setDelugeGlobalLimit(
  BuildContext context,
  WidgetRef ref, {
  required bool isDownload,
  required int? currentKb,
}) => _setLimit(
  context,
  ref,
  title: isDownload ? 'Global download limit' : 'Global upload limit',
  currentKb: currentKb ?? 0,
  write: (client, kb) => isDownload
      ? client.setSessionPreferences(downloadLimitKb: kb)
      : client.setSessionPreferences(uploadLimitKb: kb),
  invalidate: [delugeSessionProvider, delugeSnapshotProvider],
);

Future<void> _setLimit(
  BuildContext context,
  WidgetRef ref, {
  required String title,
  required int currentKb,
  required Future<void> Function(DelugeClient client, int kb) write,
  required List<ProviderOrFamily> invalidate,
}) async {
  final result = await showSpeedLimitDialog(
    context,
    title: title,
    currentLimitBytes: currentKb > 0 ? currentKb * 1024 : 0,
  );
  if (result == null || !context.mounted) return;
  final bytes = result.bytesPerSecond;
  if (bytes == null) return;
  // Never rounded down to nothing: zero is how "no limit" is written.
  final kb = bytes == 0 ? 0 : math.max(1, (bytes / 1024).round());
  await runDelugeAction(
    context,
    ref,
    action: (client) => write(client, kb),
    successMessage:
        '$title set to ${kb == 0 ? 'no limit' : withUnit(kb, 'KB/s')}',
    failureMessage:
        'Could not set the ${title[0].toLowerCase()}${title.substring(1)}',
    invalidate: invalidate,
  );
}

/// Confirms a removal, with deleting the downloaded files as a separate,
/// off-by-default choice.
///
/// Two decisions, not one. Removing a torrent from the daemon is recoverable:
/// re-add it and it re-checks. Deleting its data is not: Deluge unlinks the
/// files and nothing goes to a trash. Folding them into a single "Delete"
/// button is how people lose a library, so the destructive half is a checkbox
/// the user has to reach for, and once they do, the button's own words change
/// to *Remove and delete files*. Nothing turns red: red means unreachable and
/// nothing else.
///
/// Gives whether it was removed.
Future<bool> confirmRemoveDelugeTorrent(
  BuildContext context,
  WidgetRef ref,
  DelugeTorrent torrent,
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
            'Removes the data from the Deluge host. This cannot be '
            'undone.',
      ),
    ],
  );

  if (!result.confirmed || !context.mounted) return false;

  final deleteData = result.option('deleteData');
  return runDelugeAction(
    context,
    ref,
    action: (c) =>
        c.removeTorrents([torrent.hash], deleteLocalData: deleteData),
    successMessage: deleteData ? 'Removed and files deleted' : 'Removed',
    failureMessage: 'Could not remove the torrent',
    invalidate: delugeReadAfterWrite,
  );
}
