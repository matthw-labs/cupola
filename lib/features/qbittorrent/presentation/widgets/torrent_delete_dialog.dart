import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/widgets/app_dialog.dart';

/// Result returned by [showTorrentDeleteDialog].
class TorrentDeleteResult {
  final bool confirmed;
  final bool deleteFiles;

  const TorrentDeleteResult({
    required this.confirmed,
    required this.deleteFiles,
  });

  static const cancelled = TorrentDeleteResult(
    confirmed: false,
    deleteFiles: false,
  );
}

/// Shows a confirmation dialog for removing one or more torrents, with the
/// option to delete their files too. Returns [TorrentDeleteResult.cancelled]
/// when the user dismisses the dialog.
///
/// Built on the shared [showAppConfirmDialog], so it is neutral like every
/// other confirmation: the button says *Remove torrent* until *Delete files* is
/// ticked and *Remove torrent and files* after, and the option's subtitle is
/// the one sentence saying the files cannot come back. The verb is the
/// lexicon's *Remove download*, as on the other three clients and on Activity;
/// only the files choice keeps the word *Delete*.
Future<TorrentDeleteResult> showTorrentDeleteDialog({
  required BuildContext context,
  required String title,
  required String message,
  bool multi = false,
}) async {
  final noun = multi ? 'torrents' : 'torrent';
  final result = await showAppConfirmDialog(
    context: context,
    title: title,
    message: message,
    confirmLabel: 'Remove $noun',
    confirmLabelFor: (checked) =>
        checked('deleteFiles') ? 'Remove $noun and files' : 'Remove $noun',
    options: [
      AppConfirmOption(
        key: 'deleteFiles',
        label: 'Delete files',
        subtitle: multi
            ? 'Deletes every selected torrent\'s downloaded files from disk. '
                  'This cannot be undone.'
            : 'Deletes the downloaded files from disk. This cannot be undone.',
      ),
    ],
  );

  if (!result.confirmed) return TorrentDeleteResult.cancelled;
  return TorrentDeleteResult(
    confirmed: true,
    deleteFiles: result.option('deleteFiles'),
  );
}
