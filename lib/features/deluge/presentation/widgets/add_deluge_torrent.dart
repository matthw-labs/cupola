import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/features/deluge/data/deluge_client.dart';
import 'package:cupola/features/deluge/presentation/deluge_actions.dart';
import 'package:cupola/features/deluge/presentation/deluge_provider.dart';
import 'package:cupola/features/deluge/presentation/widgets/deluge_label_field.dart';

/// The folder, the label and the torrent one add carries.
@immutable
class DelugeAddRequest {
  const DelugeAddRequest({
    required this.link,
    required this.file,
    required this.downloadLocation,
    required this.label,
  });

  final String link;
  final Uint8List? file;
  final String? downloadLocation;
  final String? label;
}

/// Prompts for a magnet link, a `.torrent` URL or a `.torrent` file on this
/// device, and hands it to the daemon.
///
/// Lives beside the band action that opens it, not on the queue page: the Add is
/// the connection's own tool and sits in the header on every Deluge tab.
///
/// [link] or [file] fills it in, for a magnet link or a `.torrent` the system
/// opened Cupola with; [name] is what the link or the file is called.
Future<void> showDelugeAddTorrent(
  BuildContext context,
  WidgetRef ref, {
  String link = '',
  Uint8List? file,
  String? name,
  bool useRootNavigator = true,
}) async {
  final request = await showDialog<DelugeAddRequest>(
    context: context,
    useRootNavigator: useRootNavigator,
    builder: (context) => _AddTorrentDialog(link: link, file: file, name: name),
  );
  if (!context.mounted || request == null) return;
  if (request.file == null && request.link.isEmpty) return;

  // Not [runDelugeAction]: its yes/no cannot say "already there" or "may have
  // been added".
  await runDelugeAdd(
    context,
    ref,
    request.link,
    file: request.file,
    downloadLocation: request.downloadLocation,
    label: request.label,
    // The queue is read again whatever the verdict, and naming the list is what
    // tells the Home and Activity to read it now rather than at their next poll
    // (`readDownloadsAfterWrite`).
    invalidate: delugeReadAfterWrite,
  );
}

/// The link, folder and label fields of the add flow. Pops with the request on
/// Add, null on Cancel.
///
/// The save path starts at the daemon's own download folder rather than empty:
/// a field that starts empty says "the default folder" only by accident.
///
/// One label, because Deluge gives a torrent one, and only while its Label
/// plugin is on: without it there is nowhere to write one, and the Labels tab
/// is where it is switched on.
///
/// Opened with a [file], the dialog names it where the link would be typed,
/// and Add sends it: there is nothing left to choose.
class _AddTorrentDialog extends ConsumerStatefulWidget {
  const _AddTorrentDialog({required this.link, this.file, this.name});

  final String link;
  final Uint8List? file;
  final String? name;

  @override
  ConsumerState<_AddTorrentDialog> createState() => _AddTorrentDialogState();
}

class _AddTorrentDialogState extends ConsumerState<_AddTorrentDialog> {
  late final _linkController = TextEditingController(text: widget.link);
  final _labelController = TextEditingController();
  late final TextEditingController _pathController;
  String? _labelError;

  @override
  void initState() {
    super.initState();
    // The daemon's own folder, read once: the field is the user's from here on,
    // and an answer that landed while the dialog was open must not overwrite
    // what they typed.
    _pathController = TextEditingController(
      text: ref.read(delugeSessionProvider).value?.downloadLocation ?? '',
    );
  }

  @override
  void dispose() {
    _linkController.dispose();
    _labelController.dispose();
    _pathController.dispose();
    super.dispose();
  }

  /// Pops with the request, or says what is wrong with the label: Deluge would
  /// refuse it after the torrent was already in.
  void _submit({Uint8List? chosen}) {
    final file = chosen ?? widget.file;
    final label = _labelController.text.trim();
    if (label.isNotEmpty && !DelugeClient.isValidLabel(label)) {
      setState(() => _labelError = delugeLabelRule);
      return;
    }
    final location = _pathController.text.trim();
    Navigator.of(context).pop(
      DelugeAddRequest(
        link: file == null ? _linkController.text.trim() : '',
        file: file,
        downloadLocation: location.isEmpty ? null : location,
        label: label.isEmpty ? null : label,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final labels = ref.watch(delugeSnapshotProvider).value?.labels;
    final name = widget.name;
    final hasFile = widget.file != null;
    return AlertDialog(
      title: const Text('Add torrent'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (name != null) ...[
            Row(
              children: [
                if (hasFile) ...[
                  const Icon(
                    Symbols.description_rounded,
                    size: DesignTokens.sizeIcon,
                  ),
                  const SizedBox(width: AppSpacing.m),
                ],
                Expanded(
                  child: Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.l),
          ],
          if (!hasFile) ...[
            TextField(
              controller: _linkController,
              // Filled in already, there is nothing to type first.
              autofocus: widget.link.isEmpty,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Magnet link or .torrent URL',
                hintText: 'magnet:?xt=urn:btih:…',
              ),
            ),
            const SizedBox(height: AppSpacing.l),
          ],
          TextField(
            controller: _pathController,
            textInputAction: labels == null
                ? TextInputAction.done
                : TextInputAction.next,
            onSubmitted: labels == null ? (_) => _submit() : null,
            decoration: const InputDecoration(
              labelText: 'Save path (optional)',
              hintText: 'The daemon downloads into its own folder',
            ),
          ),
          if (labels != null) ...[
            const SizedBox(height: AppSpacing.l),
            DelugeLabelField(
              controller: _labelController,
              labels: labels,
              errorText: _labelError,
              onChanged: () => setState(() => _labelError = null),
              onSubmitted: _submit,
            ),
          ],
        ],
      ),
      actions: [
        if (!hasFile)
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
    _submit(chosen: bytes);
  }
}
