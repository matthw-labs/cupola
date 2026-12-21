import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/theme.dart';

/// A picked .nzb file: its name and its bytes.
class PickedNzbFile {
  const PickedNzbFile({required this.name, required this.bytes});

  final String name;
  final List<int> bytes;
}

/// Reads a local .nzb, or null when nothing usable was picked.
typedef PickNzbFile = Future<PickedNzbFile?> Function();

/// What [AddNzbForm] hands back once the user commits: a URL or a picked
/// file, plus the chosen category when one was offered and picked.
class AddNzbFormResult {
  const AddNzbFormResult.url({required this.url, this.category}) : file = null;

  const AddNzbFormResult.file({required this.file, this.category}) : url = null;

  /// The NZB URL, when the form was committed with one instead of a file.
  final String? url;

  /// The picked .nzb file, when the form was committed with one instead of a
  /// URL.
  final PickedNzbFile? file;

  final String? category;
}

/// The add-NZB form shared by the Usenet clients: a URL or a file from disk,
/// and a category.
///
/// The form **watches** [categoriesProvider] rather than reading it once. A
/// `ref.read(...).asData?.value` on a provider nothing else watches is cold on
/// first open: the read returns `AsyncLoading` with no value, the dropdown is
/// hidden entirely and the NZB goes in with no category at all. Watching it is
/// also what lets the dropdown appear when the fetch lands while the sheet is
/// open. A failed or empty read hides the dropdown rather than blocking the
/// add: a category is optional and the service applies its default.
class AddNzbForm extends ConsumerStatefulWidget {
  const AddNzbForm({
    super.key,
    required this.categoriesProvider,
    required this.pickerProvider,
    this.file,
  });

  /// The service's category names, watched for the sheet's whole life.
  final ProviderListenable<AsyncValue<List<String>>> categoriesProvider;

  /// Reads a local .nzb with. A provider so a test can drive the file path.
  final ProviderListenable<PickNzbFile> pickerProvider;

  /// The .nzb the form opens with, when the system opened Cupola with one.
  final PickedNzbFile? file;

  @override
  ConsumerState<AddNzbForm> createState() => _AddNzbFormState();
}

class _AddNzbFormState extends ConsumerState<AddNzbForm> {
  final _urlController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  String? _category;
  late PickedNzbFile? _file = widget.file;

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  /// Opens the picker and remembers the one file it read. A file that cannot
  /// be read is left out and the form stays as it was.
  Future<void> _pickNzb() async {
    final picked = await ref.read(widget.pickerProvider)();
    if (!mounted || picked == null) return;
    setState(() => _file = picked);
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final file = _file;
    if (file != null) {
      Navigator.of(
        context,
      ).pop(AddNzbFormResult.file(file: file, category: _category));
      return;
    }
    Navigator.of(context).pop(
      AddNzbFormResult.url(
        url: _urlController.text.trim(),
        category: _category,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final categoriesAsync = ref.watch(widget.categoriesProvider);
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
          const SizedBox(height: AppSpacing.l),
          if (file == null)
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                icon: const Icon(
                  Symbols.attach_file_rounded,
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
                  Symbols.description_rounded,
                  size: DesignTokens.sizeIcon,
                ),
                const SizedBox(width: AppSpacing.m),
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
                    Symbols.close_rounded,
                    size: DesignTokens.sizeIcon,
                  ),
                  tooltip: 'Remove',
                  onPressed: () => setState(() => _file = null),
                ),
              ],
            ),
          const SizedBox(height: AppSpacing.l),
          categoriesAsync.when(
            data: (categories) => categories.isEmpty
                ? const SizedBox.shrink()
                : DropdownButtonFormField<String>(
                    icon: const Icon(Symbols.arrow_drop_down_rounded),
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
            // A category is optional; the service applies its default. Failing
            // to list them is not a reason to block adding the NZB.
            error: (_, _) => const SizedBox.shrink(),
          ),
          const SizedBox(height: AppSpacing.x2l),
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
                const Icon(Symbols.add_rounded, size: DesignTokens.sizeIcon),
                const SizedBox(width: AppSpacing.m),
                const Text('Add NZB'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
