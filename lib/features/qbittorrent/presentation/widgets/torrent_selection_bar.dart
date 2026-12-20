import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/widgets/queue_selection_bar.dart';
import 'package:cupola/features/qbittorrent/presentation/qbittorrent_actions.dart';
import 'package:cupola/features/qbittorrent/presentation/qbittorrent_provider.dart';
import 'package:cupola/features/qbittorrent/presentation/widgets/torrent_delete_dialog.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// qBittorrent's selection bar: the four things qB can do to several torrents
/// at once, in the shared [QueueSelectionBar].
///
/// Resume, Force resume, Stop and Remove torrents: qBittorrent's own vocabulary,
/// which is why the four are here and Transmission's three are beside its own
/// queue. The layout, the words and the reflow at a large reading size are the
/// shared bar's; only the commands are this client's.
class TorrentSelectionBar extends ConsumerWidget {
  final VoidCallback onConfirmDelete;

  const TorrentSelectionBar({super.key, required this.onConfirmDelete});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedHashes = ref.watch(
      selectedTorrentHashesProvider(
        ref.watch(activeInstanceProvider(ServiceKey.qbittorrent))?.id ?? '',
      ),
    );
    if (selectedHashes.isEmpty) return const SizedBox.shrink();

    return QueueSelectionBar(
      count: selectedHashes.length,
      cancelKey: const ValueKey('torrent-selection-cancel'),
      onCancel: () {
        ref
                .read(
                  selectedTorrentHashesProvider(
                    ref
                            .read(
                              activeInstanceProvider(ServiceKey.qbittorrent),
                            )
                            ?.id ??
                        '',
                  ).notifier,
                )
                .state =
            {};
      },
      actions: _actions(context, ref, selectedHashes.toList()),
    );
  }

  List<Widget> _actions(
    BuildContext context,
    WidgetRef ref,
    List<String> hashes,
  ) {
    return [
      QueueSelectionAction(
        buttonKey: const ValueKey('torrent-selection-resume'),
        icon: Symbols.play_arrow_rounded,
        label: 'Resume',
        onPressed: () => runTorrentAction(
          context,
          ref,
          action: (service) => service.resumeTorrents(hashes),
          successMessage: 'Resumed',
          failureMessage: 'Could not resume',
          invalidate: [torrentsProvider, allTorrentsProvider],
        ),
      ),
      QueueSelectionAction(
        buttonKey: const ValueKey('torrent-selection-force-resume'),
        icon: Symbols.flash_on_rounded,
        label: 'Force resume',
        onPressed: () => runTorrentAction(
          context,
          ref,
          action: (service) => service.setForceStart(hashes, true),
          successMessage: 'Force started',
          failureMessage: 'Could not force resume the torrents',
          invalidate: [torrentsProvider, allTorrentsProvider],
        ),
      ),
      QueueSelectionAction(
        buttonKey: const ValueKey('torrent-selection-stop'),
        // See the detail screen's Stop: an action, not a fault.
        icon: Symbols.pause_rounded,
        label: 'Stop',
        onPressed: () => runTorrentAction(
          context,
          ref,
          action: (service) => service.pauseTorrents(hashes),
          failureMessage: 'Could not stop the torrents',
          invalidate: [torrentsProvider, allTorrentsProvider],
        ),
      ),
      QueueSelectionAction(
        buttonKey: const ValueKey('torrent-selection-delete'),
        // Neutral like its neighbours: the confirmation carries the weight, in
        // words. The fill is the low-emphasis one every quiet action uses, not
        // a tone: red means unreachable and nothing else.
        icon: Symbols.delete_rounded,
        label: 'Remove torrents',
        semanticLabel: 'Remove selected torrents',
        filled: true,
        onPressed: onConfirmDelete,
      ),
    ];
  }
}

Future<bool> confirmRemoveTorrents(
  BuildContext context,
  WidgetRef ref,
  Set<String> hashes,
) async {
  final count = hashes.length;
  final result = await showTorrentDeleteDialog(
    context: context,
    title: count > 1 ? 'Remove $count torrents?' : 'Remove this torrent?',
    message: count > 1 ? 'They leave qBittorrent.' : 'It leaves qBittorrent.',
    multi: count > 1,
  );
  if (!result.confirmed) return false;
  if (!context.mounted) return false;

  final plural = count > 1 ? 's' : '';
  final ok = await runTorrentAction(
    context,
    ref,
    action: (service) => service.deleteTorrents(
      hashes.toList(),
      deleteFiles: result.deleteFiles,
    ),
    successMessage: result.deleteFiles
        ? 'Removed $count torrent$plural and files'
        : 'Removed $count torrent$plural',
    failureMessage: 'Could not remove the torrents',
    invalidate: [torrentsProvider, allTorrentsProvider],
  );
  if (ok) {
    ref
            .read(
              selectedTorrentHashesProvider(
                ref.read(activeInstanceProvider(ServiceKey.qbittorrent))?.id ??
                    '',
              ).notifier,
            )
            .state =
        {};
  }
  return ok;
}
