import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/sabnzbd/presentation/sabnzbd_actions.dart';
import 'package:cupola/features/sabnzbd/presentation/sabnzbd_provider.dart';
import 'package:cupola/features/services/presentation/service_band_ink.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// SABnzbd's Add, as the service band carries it on every tab.
///
/// It lived in the Queue section header, which meant an NZB could be added only
/// from that one tab. qBittorrent's Add has always been a band action, and the
/// two clients now put the same instrument in the same place.
class SabnzbdAddButton extends ConsumerWidget {
  const SabnzbdAddButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The band outlives the page gate: it is drawn above every tab, including
    // an install that was never set up, where the add would have no client to
    // speak to. Checked before anything is watched, as Dockge's lens does.
    final configured = ref.watch(
      currentSettingsProvider.select(
        (settings) => settings.isServiceConfigured(ServiceKey.sabnzbd),
      ),
    );
    if (!configured) return const SizedBox.shrink();
    return IconButton(
      icon: Icon(
        Icons.add_rounded,
        color: serviceBandInk(context, ServiceKey.sabnzbd),
      ),
      onPressed: () => showAddNzbSheet(context, ref),
      tooltip: 'Add NZB',
    );
  }
}

/// Opens the add form, on the page that asked for it.
///
/// Told on the page rather than inside the form: the sheet is gone by the time
/// the toast is due.
Future<void> showAddNzbSheet(BuildContext context, WidgetRef ref) async {
  final result = await AppBottomSheet.show<_AddNzbRequest>(
    context: context,
    title: 'Add NZB',
    icon: Icons.add_link_rounded,
    accent: ServiceKey.sabnzbd.accent,
    builder: (_) => const SabnzbdAddNzbForm(),
  );
  if (result == null || !context.mounted) return;

  // A picked file travels as the file itself (`addfile` multipart), where a
  // URL is fetched by SABnzbd server-side, exactly as NZBGet's two shapes.
  final file = result.file;
  await runSabnzbdAction(
    context,
    ref,
    action: (c) => file == null
        ? c.addUrl(result.url ?? '', category: result.category)
        : c.addFile(file.name, file.bytes, category: result.category),
    successMessage: 'NZB added',
    failureMessage: 'Could not add the NZB',
    invalidate: [sabnzbdQueueProvider, sabnzbdHistoryProvider],
  );
}

/// What the add form hands back once the user commits.
class _AddNzbRequest {
  const _AddNzbRequest({this.url, this.category, this.file});

  /// The NZB URL, when the form was committed with one instead of a file.
  final String? url;
  final String? category;

  /// The picked .nzb file, when the form was committed with one instead of a
  /// URL.
  final _PickedNzb? file;
}

class _PickedNzb {
  const _PickedNzb({required this.name, required this.bytes});

  final String name;
  final List<int> bytes;
}

/// A picked .nzb, or null when nothing usable was picked.
typedef PickSabnzbdNzbFile =
    Future<({String name, List<int> bytes})?> Function();

/// The picker the add form reads a local .nzb with.
///
/// A provider rather than a direct [FilePicker] call so the file path can be
/// driven in a test, as NZBGet's `pickNzbFileProvider` does: `PlatformFile`
/// is a sealed class of the picker's own library, so a test cannot hand the
/// form one of its own.
final pickSabnzbdNzbFileProvider = Provider<PickSabnzbdNzbFile>(
  (ref) => _pickNzbFile,
);

/// Opens the platform picker and reads what it returns as bytes. Null when
/// the pick was cancelled, unreadable or empty.
Future<({String name, List<int> bytes})?> _pickNzbFile() async {
  final picked = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['nzb'],
  );
  if (picked.isEmpty) return null;
  final file = picked.first;
  try {
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) return null;
    return (name: file.name, bytes: bytes);
  } on Exception {
    return null;
  }
}

/// The add-NZB form: a URL or a file from disk, and a category.
///
/// A `ConsumerStatefulWidget` that **watches** the categories rather than
/// reading them once. `ref.read(sabnzbdCategoriesProvider).asData?.value` was
/// the previous shape, and nothing else in the app watches that provider, so
/// on first open it was cold, the read returned `AsyncLoading` with no value,
/// the dropdown was hidden entirely and the NZB went in with no category at
/// all. Watching it is also what lets the dropdown appear when the fetch lands
/// while the sheet is open.
class SabnzbdAddNzbForm extends ConsumerStatefulWidget {
  const SabnzbdAddNzbForm({super.key});

  @override
  ConsumerState<SabnzbdAddNzbForm> createState() => _AddNzbFormState();
}

class _AddNzbFormState extends ConsumerState<SabnzbdAddNzbForm> {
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
    final picked = await ref.read(pickSabnzbdNzbFileProvider)();
    if (!mounted || picked == null) return;
    setState(() => _file = _PickedNzb(name: picked.name, bytes: picked.bytes));
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final file = _file;
    if (file != null) {
      Navigator.of(
        context,
      ).pop(_AddNzbRequest(category: _category, file: file));
      return;
    }
    Navigator.of(
      context,
    ).pop(_AddNzbRequest(url: _urlController.text.trim(), category: _category));
  }

  @override
  Widget build(BuildContext context) {
    final categoriesAsync = ref.watch(sabnzbdCategoriesProvider);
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
                        .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                        .toList(),
                    onChanged: (v) => setState(() => _category = v),
                  ),
            // Plain text rather than a spinner: it says the same thing, and an
            // indeterminate indicator inside a sheet is a frame the eye has to
            // keep discarding.
            loading: () => const Align(
              alignment: Alignment.centerLeft,
              child: Text('Loading categories…'),
            ),
            // A category is optional; SABnzbd applies its default. Failing to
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
