import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/widgets/cupola_back_button.dart';
import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/route_utils.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/widgets/glass_app_bar.dart';
import 'package:cupola/core/widgets/page_title.dart';
import 'package:cupola/features/prowlarr/domain/models/prowlarr_models.dart';
import 'package:cupola/features/prowlarr/presentation/prowlarr_indexer_actions.dart';
import 'package:cupola/features/prowlarr/presentation/prowlarr_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// Hub for everything Prowlarr keeps under Settings: the four field-driven
/// resources, sync profiles and tags.
///
/// Each row carries a live count so the screen says what is configured without
/// being opened: a Prowlarr with no app connected is the single most common
/// reason indexers never reach Radarr/Sonarr.
class ProwlarrSettingsScreen extends ConsumerWidget {
  const ProwlarrSettingsScreen({super.key});

  static const _title = 'Prowlarr settings';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: GlassAppBar.inPage(
        pageTitle: _title,
        leading: CupolaBackButton(
          onPressed: () => RouteUtils.popOrGo(context, ServiceRoutes.prowlarr),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: AppSpacing.m),
        children: [
          const PageTitle(_title),
          for (final kind in ProwlarrProviderKind.values)
            _SettingsRow(
              icon: kind.icon,
              title: kind.title,
              subtitle: _providerSubtitle(kind),
              count: ref
                  .watch(prowlarrProvidersProvider(kind))
                  .asData
                  ?.value
                  .length,
              onTap: () =>
                  context.push(ServiceRoutes.prowlarrSettingsSection(kind)),
            ),
          _SettingsRow(
            icon: Symbols.tune_rounded,
            title: 'Sync profiles',
            subtitle: 'Search and RSS settings pushed to the apps',
            count: ref.watch(prowlarrAppProfilesProvider).asData?.value.length,
            onTap: () => context.push(ServiceRoutes.prowlarrSyncProfiles),
          ),
          _SettingsRow(
            icon: Symbols.sell_rounded,
            title: 'Tags',
            subtitle: 'Decide which apps receive which indexers',
            count: ref.watch(prowlarrTagsProvider).asData?.value.length,
            onTap: () => context.push(ServiceRoutes.prowlarrTags),
          ),
          const Divider(height: AppSpacing.x2l),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
            child: OutlinedButton.icon(
              onPressed: () => syncAppIndexersFlow(context, ref),
              icon: const Icon(
                Symbols.sync_rounded,
                size: DesignTokens.sizeIcon,
              ),
              label: const Text('Sync app indexers'),
            ),
          ),
        ],
      ),
    );
  }

  static String _providerSubtitle(ProwlarrProviderKind kind) => switch (kind) {
    ProwlarrProviderKind.application =>
      'Radarr, Sonarr, Lidarr… that receive your indexers',
    ProwlarrProviderKind.downloadClient =>
      'Used when a grab is redirected through Prowlarr',
    ProwlarrProviderKind.notification => 'Where Prowlarr reports events',
    ProwlarrProviderKind.indexerProxy =>
      'FlareSolverr, HTTP or SOCKS proxies for indexers',
  };
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.count,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  /// Null while the count is still loading (or failed), which renders no badge
  /// rather than a misleading zero.
  final int? count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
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
                Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(
                    color: ServiceKey.prowlarr.accent.withValues(alpha: 0.12),
                    shape: RoundedSuperellipseBorder(
                      borderRadius: AppRadius.borderRadiusChip,
                    ),
                  ),
                  child: Icon(
                    icon,
                    size: DesignTokens.sizeIcon,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: AppSpacing.l),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: Theme.of(
                          context,
                        ).textTheme.titleSmall!.weight(FontWeight.w600),
                      ),
                      Text(
                        subtitle,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                        maxLines: 2,
                      ),
                    ],
                  ),
                ),
                if (count != null)
                  Padding(
                    padding: const EdgeInsets.only(left: AppSpacing.m),
                    child: Text(
                      '$count',
                      style: Theme.of(context).textTheme.titleSmall!
                          .weight(FontWeight.w600)
                          .tabular
                          .copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                  ),
                Icon(
                  Symbols.chevron_right_rounded,
                  size: DesignTokens.sizeIcon,
                  color: colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
