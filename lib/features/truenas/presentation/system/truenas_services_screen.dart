import 'package:material_ui/material_ui.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/widgets/floating_bottom_nav_bar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/core/widgets/app_card.dart';
import 'package:cupola/core/widgets/app_empty_state.dart';
import 'package:cupola/features/truenas/domain/models/service_item.dart';
import 'package:cupola/features/truenas/domain/truenas_words.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_services_providers.dart';
import 'package:cupola/features/truenas/presentation/truenas_actions.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_async_body.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_section_scaffold.dart';
import 'package:cupola/features/truenas/presentation/truenas_capability.dart';
import 'package:cupola/features/truenas/domain/truenas_capability.dart';

class TrueNasServicesScreen extends ConsumerWidget {
  const TrueNasServicesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final services = ref.watch(truenasServicesProvider);

    return TrueNasSectionScaffold(
      title: 'Services',
      // One area per listed service: whether a key may change a service
      // depends on which service it is (see `trueNasMayWriteService`).
      capabilityAreas: {
        for (final item in services.asData?.value ?? const [])
          trueNasServiceArea(item.name),
      },
      body: TrueNasAsyncBody(
        value: services,
        onRetry: () => ref.invalidate(truenasServicesProvider),
        data: (list) {
          if (list.isEmpty) {
            return const AppEmptyStatePage(
              emptyState: AppEmptyState(
                icon: Symbols.manufacturing_rounded,
                title: 'No services reported',
                message: 'TrueNAS returned no system services.',
              ),
            );
          }
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              AppSpacing.gutter,
              AppSpacing.l,
              AppSpacing.gutter,
              FloatingNavBarMetrics.getScrollViewBottomPadding(context),
            ),
            children: [
              for (final item in list)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.m),
                  child: _ServiceTile(item: item),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _ServiceTile extends ConsumerWidget {
  final TrueNasServiceItem item;
  const _ServiceTile({required this.item});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final api = ref.read(truenasSystemApiProvider);

    return AppCard.surfaceOutlined(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.l,
        vertical: AppSpacing.xs,
      ),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              // A stopped service is backlog, not a fault: somebody stopped it,
              // or it was never started. Neutral, per decision 15.
              color: statusToneColor(
                theme.colorScheme,
                item.running ? StatusTone.success : StatusTone.neutral,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.l),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  serviceNameWord(item.name),
                  style: theme.textTheme.bodyMedium!.weight(FontWeight.w600),
                ),
                if (item.enabled)
                  Text(
                    'Starts on boot',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          if (item.id != null)
            trueNasGatedIcon(
              ref: ref,
              area: trueNasServiceArea(item.name),
              verbPhrase: 'change ${item.name}',
              tooltip: item.enabled ? 'Disable autostart' : 'Enable autostart',
              icon: Icon(
                item.enabled
                    ? Symbols.flash_on_rounded
                    : Symbols.flash_off_rounded,
                size: DesignTokens.sizeIcon,
                // Autostart on is a *setting*, not a fault. Amber said
                // something was wrong with a service configured correctly,
                // and not a health signal either, so not green: "on" is the
                // primary ink, the way a switch that is on is ink.
                color: item.enabled
                    ? theme.colorScheme.onSurface
                    : theme.colorScheme.outline,
              ),
              onTap: () => runTrueNasAction(
                context,
                ref,
                action: () => api.setServiceAutostart(item.id!, !item.enabled),
                successMessage: item.enabled
                    ? 'Autostart disabled'
                    : 'Autostart enabled',
                failureMessage: 'Could not update service',
                invalidate: [truenasServicesProvider],
              ),
            ),
          trueNasGatedToggle(
            ref: ref,
            area: trueNasServiceArea(item.name),
            verbPhrase: 'start or stop ${item.name}',
            label: serviceNameWord(item.name),
            value: item.running,
            onChanged: (value) => setTrueNasServiceRunning(
              context,
              ref,
              name: item.name,
              start: value,
            ),
          ),
        ],
      ),
    );
  }
}
