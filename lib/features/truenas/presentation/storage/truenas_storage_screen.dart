import 'package:material_ui/material_ui.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/utils/percent_format.dart';
import 'package:cupola/core/widgets/floating_bottom_nav_bar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/widgets/app_card.dart';
import 'package:cupola/core/widgets/app_empty_state.dart';
import 'package:cupola/core/widgets/pressable_scale.dart';
import 'package:cupola/features/qbittorrent/domain/models/parse_utils.dart';
import 'package:cupola/features/services/domain/services_semantics.dart';
import 'package:cupola/features/truenas/domain/models/pool.dart';
import 'package:cupola/features/truenas/presentation/storage/truenas_storage_providers.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_async_body.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_section_scaffold.dart';
import 'package:cupola/features/services/presentation/service_tab_well.dart';
import 'package:cupola/core/app_radius.dart';

class TrueNasStorageScreen extends ConsumerWidget {
  const TrueNasStorageScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pools = ref.watch(truenasPoolsProvider);

    return TrueNasSectionScaffold(
      title: 'Storage',
      body: TrueNasAsyncBody(
        value: pools,
        onRetry: () => ref.invalidate(truenasPoolsProvider),
        data: (data) => data.isEmpty
            ? const AppEmptyState(
                icon: Symbols.dns_rounded,
                title: 'No pools',
                message: 'This system has no storage pools.',
              )
            : ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  AppSpacing.gutter + ServiceTabWell.insetOf(context),
                  AppSpacing.l,
                  AppSpacing.gutter + ServiceTabWell.insetOf(context),
                  FloatingNavBarMetrics.getScrollViewBottomPadding(context),
                ),
                children: [
                  for (final pool in data)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.m),
                      child: _PoolCard(pool: pool),
                    ),
                ],
              ),
      ),
    );
  }
}

class _PoolCard extends StatelessWidget {
  final TrueNasPool pool;
  const _PoolCard({required this.pool});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final used = pool.usedFraction;
    // A degraded pool is amber, not red. The NAS answered: it told us the pool
    // is unhealthy, and red on this canvas is reserved for a host that did not
    // answer at all. `colorScheme.error` here said "unreachable" about a server
    // that was talking to us.
    final warning = statusToneColor(colorScheme, StatusTone.warning);
    final barColor = !pool.clean || (used != null && used >= 0.9)
        ? warning
        // A healthy pool's usage is a reading, not a state: the brand book's usage bar, in
        // the secondary ink.
        : colorScheme.onSurfaceVariant;

    final room = used == null
        ? null
        : '${formatPercent(used * 100)} used'
              '${pool.sizeBytes != null ? '\u00A0· ${formatSize(pool.allocatedBytes ?? 0)} / ${formatSize(pool.sizeBytes!)}' : ''}';

    return PressableScale(
      onTap: () => context.push(ServiceRoutes.truenasPool(pool.name)),
      semanticLabel: joinSpokenParts([
        pool.name,
        pool.stateWord,
        if (used != null) '${spokenPercent(used * 100)} used',
        if (used != null && pool.sizeBytes != null)
          '${formatSize(pool.allocatedBytes ?? 0)} of '
              '${formatSize(pool.sizeBytes!)}',
      ]),
      semanticHint: 'opens the pool',
      excludeChildSemantics: true,
      child: AppCard.surfaceOutlined(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  pool.clean
                      ? Symbols.check_circle_rounded
                      : Symbols.error_rounded,
                  size: DesignTokens.sizeIcon,
                  color: pool.clean
                      ? statusToneColor(colorScheme, StatusTone.success)
                      : warning,
                ),
                const SizedBox(width: AppSpacing.m),
                Expanded(
                  child: Text(
                    pool.name,
                    style: theme.textTheme.titleSmall!.weight(FontWeight.w600),
                  ),
                ),
                Text(
                  pool.stateWord,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Icon(
                  Symbols.chevron_right_rounded,
                  size: DesignTokens.sizeIcon,
                  color: colorScheme.onSurfaceVariant,
                ),
              ],
            ),
            if (room != null) ...[
              const SizedBox(height: AppSpacing.m),
              ClipRSuperellipse(
                borderRadius: BorderRadius.circular(AppRadius.hair),
                child: LinearProgressIndicator(
                  value: used,
                  minHeight: 6,
                  color: barColor,
                  backgroundColor: colorScheme.surfaceContainerHighest,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                room,
                style: theme.textTheme.labelSmall!.tabular.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
