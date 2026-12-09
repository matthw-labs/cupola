import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/service_theme.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/nzbget/presentation/nzbget_actions.dart';
import 'package:cupola/features/nzbget/presentation/nzbget_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// NZBGet's accent as ink on the header it sits in, walked against that
/// header's surface: the lit band on a desktop window, the plain surface on a
/// phone. The raw accent is measured nowhere.
Color nzbgetBarInk(BuildContext context) => ServiceTheme.onTint(
  ServiceKey.nzbget.accent,
  surface: ServiceBandSurface.of(context),
  tintAlpha: 0,
);

/// NZBGet's Add, as the service band carries it on every tab.
///
/// It lived in the Queue section header, which meant an NZB could be added only
/// from that one tab. qBittorrent's Add has always been a band action, and the
/// two clients now put the same instrument in the same place.
class NzbgetAddButton extends ConsumerWidget {
  const NzbgetAddButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The band outlives the page gate: it is drawn above every tab, including
    // an install that was never set up, where the add would have no client to
    // speak to. Checked before anything is watched, as Dockge's lens does.
    final configured = ref.watch(
      currentSettingsProvider.select(
        (settings) => settings.isServiceConfigured(ServiceKey.nzbget),
      ),
    );
    if (!configured) return const SizedBox.shrink();
    return IconButton(
      icon: Icon(Icons.add_rounded, color: nzbgetBarInk(context)),
      onPressed: () => showAddNzbSheet(context, ref),
      tooltip: 'Add NZB',
    );
  }
}

/// Opens the add form, on the page that asked for it.
Future<void> showAddNzbSheet(BuildContext context, WidgetRef ref) async {
  final result = await AppBottomSheet.show<_AddNzbRequest>(
    context: context,
    title: 'Add NZB',
    icon: Icons.add_link_rounded,
    accent: ServiceKey.nzbget.accent,
    builder: (_) => const _AddNzbForm(),
  );
  if (result == null || !context.mounted) return;

  // An NZB picked from disk travels as its own content: `append` documents
  // inline content, and NZBGet parses it server-side exactly as it parses the
  // fetch of a URL.
  await runNzbgetAction(
    context,
    ref,
    action: (c) =>
        c.append(result.name, result.content, category: result.category ?? ''),
    successMessage: 'NZB added',
    failureMessage: 'Could not add the NZB',
    invalidate: [
      nzbgetStatusProvider,
      nzbgetQueueProvider,
      nzbgetHistoryProvider,
    ],
  );
}

/// What the add form hands back once the user commits.
class _AddNzbRequest {
  const _AddNzbRequest({
    required this.name,
    required this.content,
    this.category,
  });

  /// The display label NZBGet shows for the job.
  final String name;

  /// A URL, or the NZB's own bytes as text.
  final String content;

  final String? category;
}

class _PickedNzb {
  const _PickedNzb({required this.name, required this.content});

  final String name;
  final String content;
}

/// A picked .nzb, or null when nothing usable was picked.
typedef PickNzbFile = Future<({String name, String content})?> Function();

/// The picker the add form reads a local .nzb with.
///
/// A provider rather than a direct [FilePicker] call so the file path can be
/// driven in a test: `PlatformFile` is a sealed class of the picker's own
/// library, so a test cannot hand the form one of its own.
final pickNzbFileProvider = Provider<PickNzbFile>((ref) => _pickNzbFile);

/// Opens the platform picker and reads what it returns as text, since an NZB
/// is XML. Null when the pick was cancelled, unreadable or empty.
Future<({String name, String content})?> _pickNzbFile() async {
  final picked = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['nzb'],
  );
  if (picked.isEmpty) return null;
  final file = picked.first;
  try {
    final bytes = await file.readAsBytes();
    final content = utf8.decode(bytes, allowMalformed: true);
    if (content.trim().isEmpty) return null;
    return (name: file.name, content: content);
  } on Exception {
    return null;
  }
}

/// The add-NZB form: a URL or a file from disk, and a category.
class _AddNzbForm extends ConsumerStatefulWidget {
  const _AddNzbForm();

  @override
  ConsumerState<_AddNzbForm> createState() => _AddNzbFormState();
}

class _AddNzbFormState extends ConsumerState<_AddNzbForm> {
  final _urlController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  String? _category;
  _PickedNzb? _file;

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  /// Opens the picker and remembers the one file it read. A file that cannot
  /// be read is left out and the form stays as it was.
  Future<void> _pickNzb() async {
    final picked = await ref.read(pickNzbFileProvider)();
    if (!mounted || picked == null) return;
    setState(
      () => _file = _PickedNzb(name: picked.name, content: picked.content),
    );
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final file = _file;
    if (file != null) {
      Navigator.of(context).pop(
        _AddNzbRequest(
          name: file.name,
          content: file.content,
          category: _category,
        ),
      );
      return;
    }
    final url = _urlController.text.trim();
    // NZBGet fetches the URL server-side; the name is only a display label,
    // and an URL whose path has no last segment still needs one.
    final name = url.split('/').last.split('?').first;
    Navigator.of(context).pop(
      _AddNzbRequest(
        name: name.isEmpty ? 'cupola.nzb' : name,
        content: url,
        category: _category,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final categoriesAsync = ref.watch(nzbgetCategoriesProvider);
    final file = _file;

    return Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _urlController,
            autofocus: file == null,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _submit(),
            decoration: const InputDecoration(
              labelText: 'NZB URL',
              hintText: 'https://…/download.nzb',
            ),
            // A picked file is the content: the URL is then not required, and
            // whatever is typed in it is ignored.
            validator: (value) {
              if (_file != null) return null;
              return (value?.trim().isEmpty ?? true) ? 'Required' : null;
            },
          ),
          const SizedBox(height: AppSpacing.md),
          if (file == null)
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                icon: const Icon(
                  Icons.attach_file_rounded,
                  size: DesignTokens.sizeIcon,
                ),
                label: const Text('Pick an .nzb file'),
                onPressed: _pickNzb,
              ),
            )
          else
            Row(
              children: [
                const Icon(
                  Icons.description_rounded,
                  size: DesignTokens.sizeIcon,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    file.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
                IconButton(
                  icon: const Icon(
                    Icons.close_rounded,
                    size: DesignTokens.sizeIcon,
                  ),
                  tooltip: 'Remove',
                  onPressed: () => setState(() => _file = null),
                ),
              ],
            ),
          const SizedBox(height: AppSpacing.md),
          categoriesAsync.when(
            data: (categories) => categories.isEmpty
                ? const SizedBox.shrink()
                : DropdownButtonFormField<String>(
                    initialValue: _category,
                    decoration: const InputDecoration(labelText: 'Category'),
                    items: categories
                        .map(
                          (category) => DropdownMenuItem(
                            value: category.name,
                            child: Text(category.name),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setState(() => _category = v),
                  ),
            loading: () => const Align(
              alignment: Alignment.centerLeft,
              child: Text('Loading categories…'),
            ),
            // A category is optional; NZBGet applies its default. Failing to
            // list them is not a reason to block adding the NZB.
            error: (_, _) => const SizedBox.shrink(),
          ),
          const SizedBox(height: AppSpacing.xl),
          FilledButton(
            style: AppTheme.primaryButtonStyle(context).copyWith(
              textStyle: WidgetStatePropertyAll(
                Theme.of(context).textTheme.labelLarge!.weight(FontWeight.w600),
              ),
            ),
            onPressed: _submit,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.add_rounded, size: DesignTokens.sizeIcon),
                const SizedBox(width: AppSpacing.sm),
                const Text('Add NZB'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
