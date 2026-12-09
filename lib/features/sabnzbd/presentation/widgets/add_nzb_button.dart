import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/service_theme.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/sabnzbd/presentation/sabnzbd_actions.dart';
import 'package:cupola/features/sabnzbd/presentation/sabnzbd_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// SABnzbd's accent as ink on the header it sits in, walked against that
/// header's surface: the lit band on a desktop window, the plain surface on a
/// phone. The raw accent is measured nowhere.
Color sabnzbdBarInk(BuildContext context) => ServiceTheme.onTint(
  ServiceKey.sabnzbd.accent,
  surface: ServiceBandSurface.of(context),
  tintAlpha: 0,
);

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
      icon: Icon(Icons.add_rounded, color: sabnzbdBarInk(context)),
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
    builder: (_) => const _AddNzbForm(),
  );
  if (result == null || !context.mounted) return;

  await runSabnzbdAction(
    context,
    ref,
    action: (c) => c.addUrl(result.url, category: result.category),
    successMessage: 'NZB added',
    failureMessage: 'Could not add the NZB',
    invalidate: [sabnzbdQueueProvider, sabnzbdHistoryProvider],
  );
}

/// What the add form hands back once the user commits.
class _AddNzbRequest {
  const _AddNzbRequest({required this.url, this.category});

  final String url;
  final String? category;
}

/// The add-NZB form.
///
/// A `ConsumerStatefulWidget` that **watches** the categories rather than
/// reading them once. `ref.read(sabnzbdCategoriesProvider).asData?.value` was
/// the previous shape, and nothing else in the app watches that provider, so
/// on first open it was cold, the read returned `AsyncLoading` with no value,
/// the dropdown was hidden entirely and the NZB went in with no category at
/// all. Watching it is also what lets the dropdown appear when the fetch lands
/// while the sheet is open.
class _AddNzbForm extends ConsumerStatefulWidget {
  const _AddNzbForm();

  @override
  ConsumerState<_AddNzbForm> createState() => _AddNzbFormState();
}

class _AddNzbFormState extends ConsumerState<_AddNzbForm> {
  final _urlController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  String? _category;

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.of(
      context,
    ).pop(_AddNzbRequest(url: _urlController.text.trim(), category: _category));
  }

  @override
  Widget build(BuildContext context) {
    final categoriesAsync = ref.watch(sabnzbdCategoriesProvider);

    return Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _urlController,
            autofocus: true,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _submit(),
            decoration: const InputDecoration(
              labelText: 'NZB URL',
              hintText: 'https://…/download.nzb',
            ),
            validator: (value) =>
                (value?.trim().isEmpty ?? true) ? 'Required' : null,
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
