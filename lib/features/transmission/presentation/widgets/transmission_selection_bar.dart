import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/transmission/presentation/transmission_actions.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/transmission/presentation/transmission_provider.dart';

/// Transmission's selection bar: the three things its list calls can do to
/// several torrents at once, in the shared [QueueSelectionBar].
///
/// Three, not qBittorrent's four: this daemon has no force-resume for a list
/// (`torrent-start-now` is one torrent's flag, and no client method wraps it),
/// and the honest bar is the one whose cells are all real commands. Resume,
/// Stop and Remove are `torrent-start`, `torrent-stop` and `torrent-remove`,
/// each taking the whole selection in one call.
class TransmissionSelectionBar extends ConsumerWidget {
  const TransmissionSelectionBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(
      selectedTransmissionIdsProvider(
        ref.watch(activeInstanceProvider(ServiceKey.transmission))?.id ?? '',
      ),
    );
    if (selected.isEmpty) return const SizedBox.shrink();

    final ids = selected.toList();
    return QueueSelectionBar(
      count: ids.length,
      cancelKey: const ValueKey('transmission-selection-cancel'),
      onCancel: () {
        ref
                .read(
                  selectedTransmissionIdsProvider(
                    ref
                            .read(
                              activeInstanceProvider(ServiceKey.transmission),
                            )
                            ?.id ??
                        '',
                  ).notifier,
                )
                .state =
            {};
      },
      actions: [
        QueueSelectionAction(
          buttonKey: const ValueKey('transmission-selection-resume'),
          icon: Symbols.play_arrow_rounded,
          label: 'Resume',
          onPressed: () => runTransmissionAction(
            context,
            ref,
            action: (client) => client.start(ids),
            successMessage: 'Started',
            failureMessage: 'Could not start the torrents',
            invalidate: transmissionReadAfterWrite,
          ),
        ),
        QueueSelectionAction(
          buttonKey: const ValueKey('transmission-selection-stop'),
          // An action, not a fault: the glyph and the word are neutral.
          icon: Symbols.pause_rounded,
          label: 'Stop',
          onPressed: () => runTransmissionAction(
            context,
            ref,
            action: (client) => client.stop(ids),
            successMessage: 'Stopped',
            failureMessage: 'Could not stop the torrents',
            invalidate: transmissionReadAfterWrite,
          ),
        ),
        QueueSelectionAction(
          buttonKey: const ValueKey('transmission-selection-delete'),
          icon: Symbols.delete_rounded,
          label: 'Remove torrents',
          semanticLabel: 'Remove selected torrents',
          filled: true,
          onPressed: () => confirmRemoveTransmissionTorrents(context, ref, ids),
        ),
      ],
    );
  }
}

/// Asks before the selection leaves the daemon, with the files as a separate,
/// off-by-default choice.
///
/// The same two decisions the single-torrent removal asks in, and the same
/// dialog: removing a torrent is recoverable, deleting its data is not, and a
/// bulk button that folded them together is how a library goes missing.
Future<bool> confirmRemoveTransmissionTorrents(
  BuildContext context,
  WidgetRef ref,
  List<String> ids,
) async {
  final count = ids.length;
  final result = await showAppConfirmDialog(
    context: context,
    icon: Symbols.delete_rounded,
    title: count > 1 ? 'Remove $count torrents?' : 'Remove this torrent?',
    message: count > 1
        ? 'They stop downloading and leave the list. The files they have '
              'already written stay on disk unless you also tick the box below.'
        : 'It stops downloading and leaves the list. The files it has already '
              'written stay on disk unless you also tick the box below.',
    confirmLabel: count > 1 ? 'Remove torrents' : 'Remove torrent',
    // The files decision rewrites the verb's object, never the act: the
    // neutral fill stays, because red means unreachable and nothing else.
    confirmLabelFor: (checked) => checked('deleteData')
        ? 'Remove and delete files'
        : (count > 1 ? 'Remove torrents' : 'Remove torrent'),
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
  final plural = count > 1 ? 's' : '';
  final ok = await runTransmissionAction(
    context,
    ref,
    action: (client) => client.removeTorrents(ids, deleteLocalData: deleteData),
    successMessage: deleteData
        ? 'Removed $count torrent$plural and files'
        : 'Removed $count torrent$plural',
    failureMessage: 'Could not remove the torrents',
    invalidate: transmissionReadAfterWrite,
  );
  if (ok) {
    ref
            .read(
              selectedTransmissionIdsProvider(
                ref.read(activeInstanceProvider(ServiceKey.transmission))?.id ??
                    '',
              ).notifier,
            )
            .state =
        {};
  }
  return ok;
}
