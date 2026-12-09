import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;

import 'package:cupola/core/utils/service_action.dart';

import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/features/home/data/home_live.dart';
import 'package:cupola/features/qbittorrent/data/qbittorrent_service.dart';
import 'package:cupola/features/qbittorrent/presentation/qbittorrent_provider.dart';

/// Runs a [QbittorrentService] mutation with the plumbing every action
/// button shares: resolve the service, await [action], invalidate the
/// [invalidate] providers on success and report the outcome via
/// [SnackBarHelper].
///
/// Shows [successMessage] on success (when non-null) and the error-styled
/// `"$failureMessage: <error>"` on failure. Returns `true` when the action
/// completed without throwing so callers can chain follow-up work (clearing a
/// selection, popping a screen) only on success.
Future<bool> runTorrentAction(
  BuildContext context,
  WidgetRef ref, {
  required Future<void> Function(QbittorrentService service) action,
  String? successMessage,
  required String failureMessage,
  List<ProviderOrFamily> invalidate = const [],
}) {
  final service = ref.read(qbittorrentServiceProvider);
  return runServiceAction(
    context,
    ref,
    action: () => action(service),
    successMessage: successMessage,
    failureMessage: failureMessage,
    invalidate: invalidate,
    refreshOnFailure: true,
  );
}

/// Runs one move in qBittorrent's own queue and says what came of it.
///
/// **The 409 is not a fault.** The WebUI API's four priority sections document
/// a single refusal: **409 when torrent queueing is not enabled**. That is a
/// setting someone turned off, often in another client while this page was
/// open, and it reads as one calm sentence naming it rather than as an error
/// about the torrent. The queue is read again either way: a write whose outcome
/// is unknown (a timeout after it was sent) may have landed, so it is read back
/// rather than repeated.
///
/// **No Retry**, deliberately, and unlike [runTorrentAction]: a move is not
/// idempotent. "Move up" sent twice moves the torrent up two places, so a
/// timeout that may have landed must be read back, never offered again. What
/// the person sees after the read is the queue as it now is, a tap away from
/// the move they meant.
Future<bool> runTorrentQueueMove(
  BuildContext context,
  WidgetRef ref, {
  required Future<void> Function(QbittorrentService service) action,
  required String successMessage,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final say = outcomeSayer(context);
  void readAgain() {
    container.invalidate(allTorrentsProvider);
    container.invalidate(torrentsProvider);
    readDownloadsAfterWrite(container, [allTorrentsProvider]);
  }

  try {
    await action(ref.read(qbittorrentServiceProvider));
    readAgain();
    say((at) => SnackBarHelper.success(at, successMessage));
    return true;
  } catch (e) {
    readAgain();
    if (e is DioException && e.response?.statusCode == 409) {
      say(
        (at) => SnackBarHelper.info(
          at,
          'qBittorrent is not ordering its queue',
          detail:
              'Turn on Torrent queueing in qBittorrent\'s BitTorrent settings '
              'to move torrents in the queue.',
        ),
      );
      return false;
    }
    say(
      (at) => SnackBarHelper.error(at, 'Could not move the torrent', detail: e),
    );
    return false;
  }
}
