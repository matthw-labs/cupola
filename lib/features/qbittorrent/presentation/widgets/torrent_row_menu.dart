import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/status/lexicon.dart';
import 'package:cupola/features/qbittorrent/domain/models/torrent.dart';
import 'package:cupola/features/qbittorrent/domain/queue_order.dart';
import 'package:cupola/features/qbittorrent/presentation/qbittorrent_actions.dart';
import 'package:cupola/features/qbittorrent/presentation/qbittorrent_provider.dart';
import 'package:cupola/features/qbittorrent/presentation/widgets/torrent_delete_dialog.dart';

/// The row's trailing ⋯: one torrent's commands, without opening its page.
///
/// The same menu Transmission's queue draws, over the commands qBittorrent's
/// detail page has carried all along: the two torrent clients should not make
/// one of them open a page and an Actions tab to stop a single torrent while
/// the other does it in place.
///
/// Nothing here is a new write. Every item runs the call its detail-page
/// control runs, through [runTorrentAction], and removal goes through the same
/// [showTorrentDeleteDialog] the page and the selection bar open: the files
/// question is asked in one place, in one shape.
class TorrentRowMenu extends ConsumerWidget {
  const TorrentRowMenu({
    super.key,
    required this.torrent,
    this.queueOrdering = false,
  });

  final Torrent torrent;

  /// Whether the server is ordering its queue, from the list the row belongs to
  /// ([qbittorrentQueueOrderingAvailable]): the moves are only offered when they
  /// can work, because the API answers 409 for every one of them while queueing
  /// is switched off. The screen passes it down rather than this menu reading
  /// the list again.
  final bool queueOrdering;

  /// A stopped torrent offers Resume; anything else offers Stop. The same
  /// reading of the state the detail page's Actions tab makes.
  bool get _stopped => torrent.parsedState == TorrentState.paused;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hashes = [torrent.hash];
    return PopupMenuButton<String>(
      icon: const Icon(Symbols.more_vert_rounded, size: DesignTokens.sizeIcon),
      tooltip: 'Actions for ${torrent.name}',
      onSelected: (value) {
        switch (value) {
          case 'start':
            runTorrentAction(
              context,
              ref,
              action: (service) => service.resumeTorrents(hashes),
              successMessage: 'Resumed',
              failureMessage: 'Could not resume the torrent',
              invalidate: [torrentsProvider, allTorrentsProvider],
            );
          case 'stop':
            runTorrentAction(
              context,
              ref,
              action: (service) => service.pauseTorrents(hashes),
              successMessage: StateWord.stopped.label,
              failureMessage: 'Could not stop the torrent',
              invalidate: [torrentsProvider, allTorrentsProvider],
            );
          case 'recheck':
            runTorrentAction(
              context,
              ref,
              action: (service) => service.recheck(torrent.hash),
              // Deliberately not "Rechecked": qBittorrent accepts the job and
              // re-checks for minutes or hours, so claiming the check is done
              // here would be false.
              successMessage: 'Recheck started',
              failureMessage: 'Could not recheck the torrent',
              invalidate: [torrentsProvider, allTorrentsProvider],
            );
          case 'peers':
            runTorrentAction(
              context,
              ref,
              action: (service) => service.reannounce(hashes),
              successMessage: 'Asked the trackers for more peers',
              failureMessage: 'Could not look for peers again',
              invalidate: [torrentsProvider, allTorrentsProvider],
            );
          case 'queue-top':
            _move(context, ref, QbittorrentQueueMove.top);
          case 'queue-up':
            _move(context, ref, QbittorrentQueueMove.up);
          case 'queue-down':
            _move(context, ref, QbittorrentQueueMove.down);
          case 'queue-bottom':
            _move(context, ref, QbittorrentQueueMove.bottom);
          case 'remove':
            _confirmRemove(context, ref);
        }
      },
      itemBuilder: (context) => [
        if (_stopped)
          const PopupMenuItem(value: 'start', child: Text('Resume'))
        else
          const PopupMenuItem(value: 'stop', child: Text('Stop')),
        const PopupMenuItem(value: 'recheck', child: Text('Force recheck')),
        const PopupMenuItem(
          value: 'peers',
          child: Text('Look for peers again'),
        ),
        // The four queue moves, behind a divider and only while the server is
        // ordering its queue: the API answers 409 for all four when it is not.
        if (queueOrdering) ...[
          const PopupMenuDivider(),
          for (final move in QbittorrentQueueMove.values)
            PopupMenuItem(value: 'queue-${move.name}', child: Text(move.label)),
        ],
        const PopupMenuItem(value: 'remove', child: Text('Remove…')),
      ],
    );
  }

  void _move(BuildContext context, WidgetRef ref, QbittorrentQueueMove move) {
    runTorrentQueueMove(
      context,
      ref,
      action: (service) => service.moveInQueue([torrent.hash], move),
      successMessage: switch (move) {
        QbittorrentQueueMove.top => 'Moved to the top of the queue',
        QbittorrentQueueMove.up => 'Moved up one place',
        QbittorrentQueueMove.down => 'Moved down one place',
        QbittorrentQueueMove.bottom => 'Moved to the bottom of the queue',
      },
    );
  }

  /// Asks before the torrent leaves qBittorrent, with the files as a separate,
  /// off-by-default choice: the same dialog the page's Actions tab opens.
  Future<void> _confirmRemove(BuildContext context, WidgetRef ref) async {
    final result = await showTorrentDeleteDialog(
      context: context,
      title: 'Remove torrent?',
      message: '"${torrent.name}" leaves qBittorrent.',
    );
    if (!result.confirmed || !context.mounted) return;
    await runTorrentAction(
      context,
      ref,
      action: (service) => service.deleteTorrents([
        torrent.hash,
      ], deleteFiles: result.deleteFiles),
      successMessage: result.deleteFiles
          ? 'Removed and files deleted'
          : 'Removed',
      failureMessage: 'Could not remove the torrent',
      invalidate: [torrentsProvider, allTorrentsProvider],
    );
  }
}
