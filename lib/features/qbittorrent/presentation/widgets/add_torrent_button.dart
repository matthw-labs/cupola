import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/network/write_outcome.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/home/data/home_live.dart';
import 'package:cupola/features/qbittorrent/data/qbittorrent_service.dart';
import 'package:cupola/features/qbittorrent/domain/picked_torrent_file.dart';
import 'package:cupola/features/qbittorrent/presentation/qbittorrent_provider.dart';
import 'package:cupola/features/services/presentation/service_band_ink.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// qBittorrent's accent as ink on the header it sits in, through the walk every
/// band action shares ([serviceBandInk]).
Color qbittorrentBarInk(BuildContext context) =>
    serviceBandInk(context, ServiceKey.qbittorrent);

/// The hashes the list holds, or null when it cannot be read.
Future<Set<String>?> _torrentHashes(QbittorrentService service) async {
  try {
    return {for (final t in (await service.mainData()).torrents) t.hash};
  } catch (_) {
    return null;
  }
}

/// Whether the list holds a torrent that was not in [before]: the read-back
/// after a write that may have landed. Null when either list is unknown.
Future<bool?> _addedSince(
  QbittorrentService service,
  Set<String>? before,
) async {
  final now = await _torrentHashes(service);
  if (now == null || before == null) return null;
  return now.difference(before).isNotEmpty;
}

class AddTorrentButton extends ConsumerWidget {
  const AddTorrentButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return IconButton(
      icon: Icon(Symbols.add_rounded, color: qbittorrentBarInk(context)),
      onPressed: () => showAddTorrentSheet(context),
      tooltip: 'Add torrent',
    );
  }
}

/// Opens the add form, on the page that asked for it.
///
/// [link] and [files] fill it in, for a magnet link or a `.torrent` the system
/// opened Cupola with; [name] is what that link calls the torrent, said under
/// the title.
Future<void> showAddTorrentSheet(
  BuildContext context, {
  String link = '',
  List<PickedTorrentFile> files = const [],
  String? name,
}) => AppBottomSheet.show<void>(
  context: context,
  title: 'Add torrent',
  subtitle: name,
  icon: Symbols.add_link_rounded,
  accent: ServiceKey.qbittorrent.accent,
  // A filled field wears its label on its top edge: room for it under the name.
  bodyPadding: name == null
      ? null
      : const EdgeInsets.fromLTRB(
          AppSpacing.gutter,
          AppSpacing.m,
          AppSpacing.gutter,
          AppSpacing.gutter,
        ),
  builder: (_) => _AddTorrentForm(
    link: link,
    files: files,
    // Told on the page that opened the sheet: the sheet is gone by then.
    onAdded: () {
      if (context.mounted) {
        SnackBarHelper.success(context, 'Torrent added');
      }
    },
  ),
);

/// The add-torrent form.
///
/// A widget of its own so the fields' controllers, the picked-files notifier
/// and the form key live exactly as long as the form and are disposed with it.
/// They used to be created each time the sheet opened and never disposed.
class _AddTorrentForm extends ConsumerStatefulWidget {
  const _AddTorrentForm({
    required this.link,
    required this.files,
    required this.onAdded,
  });

  /// What the form opens filled in with; empty when the user starts it.
  final String link;
  final List<PickedTorrentFile> files;

  final VoidCallback onAdded;

  @override
  ConsumerState<_AddTorrentForm> createState() => _AddTorrentFormState();
}

/// Reads each picked file, leaving out the ones that cannot be read.
Future<List<PickedTorrentFile>> _readTorrents(List<PlatformFile> picked) async {
  final files = <PickedTorrentFile>[];
  for (final file in picked) {
    try {
      files.add(
        PickedTorrentFile(name: file.name, bytes: await file.readAsBytes()),
      );
    } on Exception {
      // Unreadable: left out, as a file with no bytes always was.
    }
  }
  return files;
}

class _AddTorrentFormState extends ConsumerState<_AddTorrentForm> {
  late final urlController = TextEditingController(text: widget.link);
  final categoryController = TextEditingController();
  final savePathController = TextEditingController();
  final formKey = GlobalKey<FormState>();
  late final pickedFilesNotifier = ValueNotifier<List<PickedTorrentFile>>(
    widget.files,
  );
  bool _submitting = false;

  @override
  void dispose() {
    urlController.dispose();
    categoryController.dispose();
    savePathController.dispose();
    pickedFilesNotifier.dispose();
    super.dispose();
  }

  /// Opens the picker and adds what it reads to the files already picked. A
  /// file that cannot be read is left out; a pick that reads nothing leaves the
  /// sheet as it was.
  Future<void> _pickTorrents() async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['torrent'],
    );
    final files = await _readTorrents(picked);
    if (!mounted || files.isEmpty) return;
    pickedFilesNotifier.value = [...pickedFilesNotifier.value, ...files];
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: urlController,
            decoration: const InputDecoration(
              labelText: 'Magnet / URL',
              hintText: 'magnet:?xt=urn:btih:...',
            ),
            onChanged: (_) => setState(() {}),
            validator: (v) {
              if (pickedFilesNotifier.value.isNotEmpty) return null;
              final value = v?.trim() ?? '';
              if (value.isEmpty) return 'Required';
              final isMagnet = value.toLowerCase().startsWith('magnet:');
              final isHttp =
                  value.toLowerCase().startsWith('http://') ||
                  value.toLowerCase().startsWith('https://');
              if (!isMagnet && !isHttp) {
                return 'Enter a magnet link or an http(s) URL';
              }
              return null;
            },
          ),
          const SizedBox(height: AppSpacing.l),
          ValueListenableBuilder<List<PickedTorrentFile>>(
            valueListenable: pickedFilesNotifier,
            builder: (context, files, _) {
              if (files.isEmpty) {
                return Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    icon: const Icon(
                      Symbols.attach_file_rounded,
                      size: DesignTokens.sizeIcon,
                    ),
                    label: const Text('Pick .torrent files'),
                    onPressed: _pickTorrents,
                  ),
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ...files.map(
                    (f) => Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                      child: Row(
                        children: [
                          const Icon(
                            Symbols.description_rounded,
                            size: DesignTokens.sizeIcon,
                          ),
                          const SizedBox(width: AppSpacing.m),
                          Expanded(
                            child: Text(
                              f.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(
                              Symbols.close_rounded,
                              size: DesignTokens.sizeIcon,
                            ),
                            tooltip: 'Remove',
                            onPressed: () {
                              pickedFilesNotifier.value = files
                                  .where((x) => x != f)
                                  .toList(growable: false);
                              setState(() {});
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  TextButton.icon(
                    icon: const Icon(
                      Symbols.add_rounded,
                      size: DesignTokens.sizeIconS,
                    ),
                    label: const Text('Add more files'),
                    onPressed: _pickTorrents,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: AppSpacing.l),
          TextFormField(
            controller: categoryController,
            decoration: const InputDecoration(labelText: 'Category (optional)'),
          ),
          const SizedBox(height: AppSpacing.l),
          TextFormField(
            controller: savePathController,
            decoration: const InputDecoration(
              labelText: 'Save path (optional)',
            ),
          ),
          const SizedBox(height: AppSpacing.x2l),
          FilledButton(
            // The sheet's one primary, `button-l`. The label's weight lives
            // here, not on the Text: a `labelLarge` style on the Text carries
            // the theme's own text colour and overrides the button's
            // foreground.
            style: AppTheme.primaryButtonStyle(context).copyWith(
              textStyle: WidgetStatePropertyAll(
                Theme.of(context).textTheme.labelLarge!.weight(FontWeight.w600),
              ),
            ),
            onPressed: _submitting
                ? null
                : () async {
                    if (_submitting) return;
                    setState(() => _submitting = true);
                    try {
                      if (!formKey.currentState!.validate()) return;
                      final container = ref.container;
                      final onAdded = widget.onAdded;
                      // The sheet's tail: the lists read again, the sheet closed.
                      void finish() {
                        container.invalidate(torrentsProvider);
                        container.invalidate(allTorrentsProvider);
                        readDownloadsAfterWrite(container, [
                          allTorrentsProvider,
                        ]);
                        if (!context.mounted) return;
                        Navigator.of(context).pop();
                        onAdded();
                      }

                      // What the list held before the add: a torrent that is not in
                      // it afterwards is the one this add made, the only way to tell
                      // an add that landed when the reply was lost. Unread, the add
                      // still goes ahead; the failure then cannot be checked.
                      Set<String>? before;
                      QbittorrentService? service;
                      try {
                        final client = ref.read(qbittorrentServiceProvider);
                        service = client;
                        before = await _torrentHashes(client);
                        final files = pickedFilesNotifier.value;
                        final category = categoryController.text.trim().isEmpty
                            ? null
                            : categoryController.text.trim();
                        final savePath = savePathController.text.trim().isEmpty
                            ? null
                            : savePathController.text.trim();

                        if (files.isNotEmpty) {
                          final multipart = <MultipartFile>[];
                          for (final f in files) {
                            multipart.add(
                              MultipartFile.fromBytes(
                                f.bytes,
                                filename: f.name,
                              ),
                            );
                          }
                          await client.addTorrentFiles(
                            multipart,
                            category: category,
                            savePath: savePath,
                          );
                        } else {
                          await client.addTorrentUrl(
                            urlController.text.trim(),
                            category: category,
                            savePath: savePath,
                          );
                        }
                        finish();
                      } catch (e) {
                        // A timeout or 5xx may have added it: the list is read back
                        // before the sentence is chosen, so a torrent that is there
                        // reads as added.
                        final landed = service != null && writeMayHaveLanded(e)
                            ? await _addedSince(service, before)
                            : false;
                        if (!context.mounted) return;
                        // Told by the sheet's own success line, as an add is.
                        if (landed == true) {
                          finish();
                          return;
                        }
                        SnackBarHelper.error(
                          context,
                          landed == null
                              ? 'Could not add the torrent. It may still have been '
                                    'added: the list could not be read to check.'
                              : 'Could not add the torrent.',
                          detail: e,
                        );
                      }
                    } finally {
                      if (mounted) setState(() => _submitting = false);
                    }
                  },
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Symbols.add_rounded, size: DesignTokens.sizeIcon),
                const SizedBox(width: AppSpacing.m),
                const Text('Add torrent'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
