import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_animation.dart';
import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/route_utils.dart';
import 'package:cupola/core/utils/service_action.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/widgets/cupola_back_button.dart';
import 'package:cupola/core/widgets/app_bottom_sheet.dart';
import 'package:cupola/core/widgets/app_dialog.dart';
import 'package:cupola/core/widgets/app_error_state.dart';
import 'package:cupola/core/widgets/glass_app_bar.dart';
import 'package:cupola/core/widgets/page_title.dart';
import 'package:cupola/features/prowlarr/domain/models/prowlarr_models.dart';
import 'package:cupola/features/prowlarr/presentation/prowlarr_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// Sync profiles (`appprofile`): the search and RSS settings Prowlarr pushes to
/// its apps, picked per indexer.
///
/// These are typed rather than field-driven: four properties, no `fields`
/// array, so they get a small hand-written form instead of the generated one.
class ProwlarrAppProfilesScreen extends ConsumerWidget {
  const ProwlarrAppProfilesScreen({super.key});

  static const _title = 'Sync profiles';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profilesAsync = ref.watch(prowlarrAppProfilesProvider);

    return Scaffold(
      appBar: GlassAppBar.inPage(
        pageTitle: _title,
        leading: CupolaBackButton(
          onPressed: () =>
              RouteUtils.popOrGo(context, ServiceRoutes.prowlarrSettings),
        ),
        actions: [
          IconButton(
            icon: const Icon(Symbols.add_rounded),
            tooltip: 'Add sync profile',
            onPressed: () => _edit(context, ref, null),
          ),
        ],
      ),
      body: profilesAsync.when(
        data: (profiles) => RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(prowlarrAppProfilesProvider);
            await Future<void>.delayed(AppAnimation.durationMd);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: AppSpacing.m),
            children: [
              const PageTitle(_title),
              for (final profile in profiles)
                _ProfileRow(
                  profile: profile,
                  onTap: () => _edit(context, ref, profile),
                  onDelete: () => _delete(context, ref, profile),
                ),
              if (profiles.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(AppSpacing.x2l),
                  child: Text(
                    'No sync profiles yet.',
                    textAlign: TextAlign.center,
                  ),
                ),
            ],
          ),
        ),
        loading: () => const TitledBody(
          title: _title,
          child: Center(child: CircularProgressIndicator()),
        ),
        error: (error, _) => TitledBody(
          title: _title,
          child: AppErrorState(
            error: error,
            serviceName: ServiceKey.prowlarr.title,
            service: ServiceKey.prowlarr,
            onRetry: () => ref.invalidate(prowlarrAppProfilesProvider),
          ),
        ),
      ),
    );
  }

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    ProwlarrAppProfile? profile,
  ) async {
    final payload = await AppBottomSheet.show<Map<String, dynamic>>(
      context: context,
      title: profile == null ? 'New sync profile' : 'Edit sync profile',
      icon: Symbols.tune_rounded,
      accent: ServiceKey.prowlarr.accent,
      showClose: true,
      builder: (context) => _ProfileForm(profile: profile),
    );
    if (payload == null || !context.mounted) return;

    await runServiceAction(
      context,
      ref,
      action: () => ref.read(prowlarrServiceProvider).saveAppProfile(payload),
      successMessage: profile == null ? 'Profile created' : 'Profile saved',
      failureMessage: 'Could not save the profile',
      invalidate: [prowlarrAppProfilesProvider, prowlarrIndexersProvider],
    );
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    ProwlarrAppProfile profile,
  ) async {
    final result = await showAppConfirmDialog(
      context: context,
      title: 'Delete ${profile.name ?? 'this profile'}?',
      message:
          'Prowlarr refuses to delete a profile that indexers still use, '
          'move them to another profile first. This cannot be undone.',
      confirmLabel: 'Delete profile',
    );
    if (!result.confirmed || !context.mounted) return;

    await runServiceAction(
      context,
      ref,
      action: () =>
          ref.read(prowlarrServiceProvider).deleteAppProfile(profile.id),
      successMessage: 'Profile deleted',
      failureMessage: 'Could not delete the profile',
      invalidate: [prowlarrAppProfilesProvider],
    );
  }
}

class _ProfileRow extends StatelessWidget {
  const _ProfileRow({
    required this.profile,
    required this.onTap,
    required this.onDelete,
  });

  final ProwlarrAppProfile profile;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final enabled = <String>[
      if (profile.enableRss) 'RSS',
      if (profile.enableAutomaticSearch) 'automatic search',
      if (profile.enableInteractiveSearch) 'interactive search',
    ];
    final summary = [
      enabled.isEmpty ? 'nothing enabled' : enabled.join(', '),
      'min ${profile.minimumSeeders} seeders',
    ].join(dotSeparator);

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.gutter,
        vertical: AppSpacing.xs,
      ),
      child: Material(
        color: colorScheme.surface,
        shape: RoundedSuperellipseBorder(
          borderRadius: AppRadius.borderRadiusControl,
        ),
        child: InkWell(
          onTap: onTap,
          customBorder: RoundedSuperellipseBorder(
            borderRadius: AppRadius.borderRadiusControl,
          ),
          child: Container(
            padding: const EdgeInsets.all(AppSpacing.l),
            decoration: ShapeDecoration(
              shape: RoundedSuperellipseBorder(
                borderRadius: AppRadius.borderRadiusControl,
                side: BorderSide(color: colorScheme.outlineVariant),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        profile.name ?? 'Profile ${profile.id}',
                        style: Theme.of(
                          context,
                        ).textTheme.titleSmall!.weight(FontWeight.w600),
                      ),
                      Text(
                        summary,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(
                    Symbols.delete_rounded,
                    size: DesignTokens.sizeIcon,
                  ),
                  tooltip: 'Delete profile',
                  // Neutral: red means unreachable and nothing else, and the
                  // confirmation says what goes.
                  color: colorScheme.onSurfaceVariant,
                  onPressed: onDelete,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProfileForm extends StatefulWidget {
  const _ProfileForm({required this.profile});

  final ProwlarrAppProfile? profile;

  @override
  State<_ProfileForm> createState() => _ProfileFormState();
}

class _ProfileFormState extends State<_ProfileForm> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _minimumSeeders;
  late bool _rss;
  late bool _automatic;
  late bool _interactive;

  @override
  void initState() {
    super.initState();
    final profile = widget.profile;
    _name = TextEditingController(text: profile?.name ?? '');
    _minimumSeeders = TextEditingController(
      text: '${profile?.minimumSeeders ?? 1}',
    );
    _rss = profile?.enableRss ?? true;
    _automatic = profile?.enableAutomaticSearch ?? true;
    _interactive = profile?.enableInteractiveSearch ?? true;
  }

  @override
  void dispose() {
    _name.dispose();
    _minimumSeeders.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    Navigator.of(context).pop(<String, dynamic>{
      if (widget.profile != null) 'id': widget.profile!.id,
      'name': _name.text.trim(),
      'enableRss': _rss,
      'enableAutomaticSearch': _automatic,
      'enableInteractiveSearch': _interactive,
      'minimumSeeders': int.tryParse(_minimumSeeders.text.trim()) ?? 1,
    });
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Name', isDense: true),
            validator: (value) => (value == null || value.trim().isEmpty)
                ? 'Name is required'
                : null,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Enable RSS'),
            value: _rss,
            onChanged: (value) => setState(() => _rss = value),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Enable automatic search'),
            value: _automatic,
            onChanged: (value) => setState(() => _automatic = value),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Enable interactive search'),
            value: _interactive,
            onChanged: (value) => setState(() => _interactive = value),
          ),
          TextFormField(
            controller: _minimumSeeders,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(
              labelText: 'Minimum seeders',
              helperText: 'Torrent seeders an app requires before grabbing',
              isDense: true,
            ),
            validator: (value) =>
                int.tryParse((value ?? '').trim()) == null ? 'Required' : null,
          ),
          const SizedBox(height: AppSpacing.gutter),
          FilledButton(
            onPressed: _submit,
            child: Text(widget.profile == null ? 'Create' : 'Save'),
          ),
        ],
      ),
    );
  }
}
