import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/widgets/cupola_back_button.dart';
import 'package:cupola/core/app_animation.dart';
import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/route_utils.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/widgets/app_bottom_sheet.dart';
import 'package:cupola/core/widgets/app_error_state.dart';
import 'package:cupola/core/widgets/glass_app_bar.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/core/widgets/page_title.dart';
import 'package:cupola/features/prowlarr/domain/models/prowlarr_models.dart';
import 'package:cupola/features/prowlarr/presentation/prowlarr_provider.dart';
import 'package:cupola/features/prowlarr/presentation/prowlarr_provider_actions.dart';
import 'package:cupola/features/prowlarr/presentation/widgets/prowlarr_list_shimmer.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// One screen for all four field-driven resources: apps, download clients,
/// notifications and indexer proxies.
///
/// They differ only in what a row summarises, so the list, the add button, the
/// row menu and "test all" are written once and parameterised by [kind].
class ProwlarrProviderListScreen extends ConsumerWidget {
  const ProwlarrProviderListScreen({super.key, required this.kind});

  final ProwlarrProviderKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final providersAsync = ref.watch(prowlarrProvidersProvider(kind));
    final tagLabels = ref.watch(prowlarrTagLabelsProvider);

    return Scaffold(
      appBar: GlassAppBar.inPage(
        pageTitle: kind.title,
        leading: CupolaBackButton(
          onPressed: () =>
              RouteUtils.popOrGo(context, ServiceRoutes.prowlarrSettings),
        ),
        actions: [
          IconButton(
            icon: const Icon(Symbols.add_rounded),
            tooltip: 'Add ${kind.singular}',
            onPressed: () => addProviderFlow(context, ref, kind),
          ),
          IconButton(
            icon: const Icon(Symbols.network_check_rounded),
            tooltip: 'Test all',
            onPressed: () => testAllProvidersFlow(context, ref, kind),
          ),
        ],
      ),
      body: providersAsync.when(
        data: (providers) {
          if (providers.isEmpty) {
            return TitledBody(
              title: kind.title,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.x2l),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        kind.icon,
                        opticalSize: DesignTokens.sizeIconXl,
                        size: DesignTokens.sizeIconXl,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(height: AppSpacing.l),
                      Text(
                        'No ${kind.title.toLowerCase()} configured.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: AppSpacing.l),
                      FilledButton.icon(
                        onPressed: () => addProviderFlow(context, ref, kind),
                        icon: const Icon(
                          Symbols.add_rounded,
                          size: DesignTokens.sizeIcon,
                        ),
                        label: Text('Add ${kind.singular}'),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(prowlarrProvidersProvider(kind));
              await Future<void>.delayed(AppAnimation.durationMd);
            },
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.only(bottom: AppSpacing.m),
              // The page's name, then a row a provider.
              itemCount: providers.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) return PageTitle(kind.title);
                final provider = providers[index - 1];
                return _ProviderRow(
                  kind: kind,
                  resource: provider,
                  tagLabels: provider.tags
                      .map((id) => tagLabels[id])
                      .whereType<String>()
                      .toList(growable: false),
                  onTap: () => editProviderFlow(context, ref, kind, provider),
                  onLongPress: () =>
                      _showRowActions(context, ref, kind, provider),
                );
              },
            ),
          );
        },
        loading: () => TitledBody(
          title: kind.title,
          child: const ProwlarrListShimmer(
            count: 4,
            verticalPadding: AppSpacing.m,
          ),
        ),
        error: (error, _) => TitledBody(
          title: kind.title,
          child: AppErrorState(
            error: error,
            serviceName: ServiceKey.prowlarr.title,
            service: ServiceKey.prowlarr,
            onRetry: () => ref.invalidate(prowlarrProvidersProvider(kind)),
          ),
        ),
      ),
    );
  }

  Future<void> _showRowActions(
    BuildContext context,
    WidgetRef ref,
    ProwlarrProviderKind kind,
    ProwlarrProviderResource resource,
  ) async {
    await AppBottomSheet.show<void>(
      context: context,
      title: resource.name ?? kind.singular,
      subtitle: resource.displayImplementation.isEmpty
          ? null
          : resource.displayImplementation,
      icon: kind.icon,
      accent: ServiceKey.prowlarr.accent,
      builder: (sheetContext) => Column(
        children: [
          ListTile(
            leading: const Icon(
              Symbols.edit_rounded,
              size: DesignTokens.sizeIcon,
            ),
            title: const Text('Edit'),
            onTap: () {
              Navigator.of(sheetContext).pop();
              editProviderFlow(context, ref, kind, resource);
            },
          ),
          ListTile(
            leading: const Icon(
              Symbols.network_check_rounded,
              size: DesignTokens.sizeIcon,
            ),
            title: const Text('Test'),
            onTap: () {
              Navigator.of(sheetContext).pop();
              testProviderFlow(context, ref, kind, resource);
            },
          ),
          // Neutral, like the rows above it: red means unreachable and nothing
          // else, and the confirmation says what goes.
          ListTile(
            leading: const Icon(
              Symbols.delete_rounded,
              size: DesignTokens.sizeIcon,
            ),
            title: Text('Delete ${kind.singular}'),
            onTap: () {
              Navigator.of(sheetContext).pop();
              deleteProviderFlow(context, ref, kind, resource);
            },
          ),
        ],
      ),
    );
  }
}

class _ProviderRow extends StatelessWidget {
  const _ProviderRow({
    required this.kind,
    required this.resource,
    required this.tagLabels,
    required this.onTap,
    required this.onLongPress,
  });

  final ProwlarrProviderKind kind;
  final ProwlarrProviderResource resource;
  final List<String> tagLabels;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final subtitleParts = <String>[
      resource.displayImplementation,
      if (kind == ProwlarrProviderKind.application &&
          resource.syncLevel != null)
        prowlarrSyncLevelLabel(resource.syncLevel!),
      if (kind == ProwlarrProviderKind.downloadClient) ...[
        if (resource.protocol != null) resource.protocol!,
        if (resource.priority != null) 'priority ${resource.priority}',
      ],
      if (kind == ProwlarrProviderKind.notification)
        _notificationEvents(resource),
      ...tagLabels,
    ].where((part) => part.isNotEmpty).toList(growable: false);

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
          onLongPress: onLongPress,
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
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    // Walked: see the applications row on the Prowlarr home:
                    // an 8px dot is the only thing distinguishing an enabled
                    // provider from a disabled one.
                    color: resource.isActive
                        ? statusToneColor(colorScheme, StatusTone.success)
                        : colorScheme.onSurfaceVariant,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: AppSpacing.l),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        resource.name ?? resource.displayImplementation,
                        style: Theme.of(
                          context,
                        ).textTheme.titleSmall!.weight(FontWeight.w600),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (subtitleParts.isNotEmpty)
                        Text(
                          subtitleParts.join(dotSeparator),
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: colorScheme.onSurfaceVariant),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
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

  /// Which events a notification is subscribed to, so a row says what it will
  /// actually do rather than just naming its implementation.
  static String _notificationEvents(ProwlarrProviderResource resource) {
    final events = <String>[
      if (resource.flag('onGrab')) 'grabs',
      if (resource.flag('onHealthIssue')) 'health',
      if (resource.flag('onHealthRestored')) 'health restored',
      if (resource.flag('onApplicationUpdate')) 'updates',
    ];
    return events.isEmpty ? 'no events' : events.join(', ');
  }
}

/// Human label for an application's `syncLevel`.
String prowlarrSyncLevelLabel(String raw) => switch (raw) {
  'fullSync' => 'Full sync',
  'addOnly' => 'Add only',
  'disabled' => 'No sync',
  _ => raw,
};
