import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/features/transmission/presentation/transmission_actions.dart';
import 'package:cupola/features/transmission/presentation/transmission_overview_provider.dart';
import 'package:cupola/features/transmission/presentation/transmission_provider.dart';

/// The folder, the labels and the torrent one add carries.
@immutable
class TransmissionAddRequest {
  const TransmissionAddRequest({
    required this.link,
    required this.file,
    required this.downloadDir,
    required this.labels,
  });

  final String link;
  final Uint8List? file;
  final String? downloadDir;
  final List<String> labels;
}

/// Prompts for a magnet link, a `.torrent` URL or a `.torrent` file on this
/// device, and hands it to the daemon.
///
/// Lives beside the band action that opens it, not on the queue page: the Add is
/// the connection's own tool and sits in the header on every Transmission tab,
/// as qBittorrent's does, so it cannot belong to one tab's body.
Future<void> showTransmissionAddTorrent(
  BuildContext context,
  WidgetRef ref,
) async {
  final request = await showDialog<TransmissionAddRequest>(
    context: context,
    builder: (context) => const _AddTorrentDialog(),
  );
  if (!context.mounted || request == null) return;
  if (request.file == null && request.link.isEmpty) return;

  // Not [runTransmissionAction]: its yes/no cannot say "already there" or
  // "may have been added", and this flow used to print "Torrent added" after
  // the failure toast whatever the daemon said.
  await runTransmissionAdd(
    context,
    ref,
    request.link,
    file: request.file,
    downloadDir: request.downloadDir,
    labels: request.labels,
    // The queue and the band are read again whatever the verdict, and naming
    // the list is what tells the Home and Activity to read it now rather than
    // at their next poll (`readDownloadsAfterWrite`).
    invalidate: transmissionReadAfterWrite,
  );
}

/// The labels an add carries: the ones picked from the queue's own, then any
/// typed in the field, trimmed, without blanks and without duplicates.
///
/// Public so the rule is testable without a widget tree. Order is kept: the
/// daemon stores labels in the order it is sent them, and the Labels tab lists
/// them in that order.
List<String> transmissionAddLabels({
  required Iterable<String> picked,
  required String typed,
}) {
  final labels = <String>[];
  void add(String raw) {
    final label = raw.trim();
    if (label.isEmpty || labels.contains(label)) return;
    labels.add(label);
  }

  for (final label in picked) {
    add(label);
  }
  for (final label in typed.split(',')) {
    add(label);
  }
  return List.unmodifiable(labels);
}

/// The link, folder and label fields of the add flow. Pops with the request on
/// Add, null on Cancel.
///
/// A widget of its own so the fields' controllers live exactly as long as the
/// dialog. The link field used to be disposed the moment `showDialog`
/// returned, which is when the route *starts* its exit animation, with the
/// field still on screen and still listening to it.
///
/// The save path starts at the daemon's own `download-dir` (read from the
/// session the page already holds) rather than empty: a field that starts empty
/// says "the default folder" only by accident, and the folder it names is the
/// one thing an added torrent cannot be asked about afterwards without opening
/// Transmission.
class _AddTorrentDialog extends ConsumerStatefulWidget {
  const _AddTorrentDialog();

  @override
  ConsumerState<_AddTorrentDialog> createState() => _AddTorrentDialogState();
}

class _AddTorrentDialogState extends ConsumerState<_AddTorrentDialog> {
  final _linkController = TextEditingController();
  final _newLabelController = TextEditingController();
  late final TextEditingController _pathController;
  final _pickedLabels = <String>{};

  @override
  void initState() {
    super.initState();
    // The daemon's own folder, read once: the field is the user's from here
    // on, and a session answer that landed while the dialog was open must not
    // overwrite what they typed.
    _pathController = TextEditingController(
      text:
          ref.read(transmissionSessionProvider).value?.downloadDir.trim() ?? '',
    );
  }

  @override
  void dispose() {
    _linkController.dispose();
    _newLabelController.dispose();
    _pathController.dispose();
    super.dispose();
  }

  /// The labels the queue already uses, busiest first: the only registry this
  /// API has (a label exists exactly as long as a torrent carries it).
  List<String> get _knownLabels => [
    for (final tally in ref.watch(transmissionLabelsProvider).value ?? const [])
      tally.label,
  ];

  void _submit() {
    final downloadDir = _pathController.text.trim();
    Navigator.of(context).pop(
      TransmissionAddRequest(
        link: _linkController.text.trim(),
        file: null,
        downloadDir: downloadDir.isEmpty ? null : downloadDir,
        labels: transmissionAddLabels(
          picked: _pickedLabels,
          typed: _newLabelController.text,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final known = _knownLabels;
    return AlertDialog(
      title: const Text('Add torrent'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _linkController,
            autofocus: true,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'Magnet link or .torrent URL',
              hintText: 'magnet:?xt=urn:btih:…',
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _pathController,
            decoration: const InputDecoration(
              labelText: 'Save path (optional)',
              hintText: 'The daemon downloads into its own folder',
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _newLabelController,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(
              labelText: 'Labels (optional)',
              hintText: 'movies, italian',
            ),
          ),
          if (known.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xxs,
              children: [
                for (final label in known)
                  FilterChip(
                    label: Text(label),
                    selected: _pickedLabels.contains(label),
                    onSelected: (selected) => setState(() {
                      if (selected) {
                        _pickedLabels.add(label);
                      } else {
                        _pickedLabels.remove(label);
                      }
                    }),
                  ),
              ],
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _chooseFile,
          child: const Text('Choose a .torrent file'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Add')),
      ],
    );
  }

  Future<void> _chooseFile() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['torrent'],
    );
    if (file == null || !mounted) return;
    final Uint8List bytes;
    try {
      bytes = await file.readAsBytes();
    } on Exception {
      return;
    }
    if (!mounted) return;
    final downloadDir = _pathController.text.trim();
    Navigator.of(context).pop(
      TransmissionAddRequest(
        link: '',
        file: bytes,
        downloadDir: downloadDir.isEmpty ? null : downloadDir,
        labels: transmissionAddLabels(
          picked: _pickedLabels,
          typed: _newLabelController.text,
        ),
      ),
    );
  }
}
