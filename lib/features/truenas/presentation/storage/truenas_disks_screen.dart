import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/widgets/app_card.dart';
import 'package:cupola/core/widgets/app_empty_state.dart';
import 'package:cupola/core/widgets/floating_bottom_nav_bar.dart';
import 'package:cupola/core/widgets/pressable_scale.dart';
import 'package:cupola/core/widgets/section_header.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/features/services/presentation/service_tab_well.dart';
import 'package:cupola/features/truenas/domain/models/disk.dart';
import 'package:cupola/features/truenas/domain/truenas_disk_words.dart';
import 'package:cupola/features/truenas/presentation/storage/truenas_storage_providers.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_async_body.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_section_scaffold.dart';

/// The Disks view of the Storage tab: every disk the server holds, in two
/// sections, the disks in a pool and the disks in none (backlog, neutral).
class TrueNasDisksScreen extends ConsumerWidget {
  const TrueNasDisksScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final disks = ref.watch(truenasDisksProvider);

    return TrueNasSectionScaffold(
      title: 'Disks',
      body: TrueNasAsyncBody(
        value: disks,
        onRetry: () {
          ref.invalidate(truenasDisksProvider);
          ref.invalidate(truenasDiskTemperaturesProvider);
        },
        data: (data) => data.isEmpty
            ? const AppEmptyState(
                icon: Symbols.storage_rounded,
                title: 'No disks',
                message: 'The server reports no disks.',
              )
            : _DiskSections(disks: data),
      ),
    );
  }
}

class _DiskSections extends ConsumerWidget {
  final List<TrueNasDisk> disks;
  const _DiskSections({required this.disks});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final alerts = ref.watch(truenasAlertsProvider);
    final temperatures = ref.watch(truenasDiskTemperaturesProvider);
    final errors = reportedDiskErrors(alerts.value ?? const []);

    // A failed temperature read is the unknown dash; while it loads, the
    // column stays empty rather than drawing dashes that are about to change.
    final temps = temperatures.hasValue || temperatures.hasError
        ? temperatures.value
        : null;
    final loadingTemps = temps == null && temperatures.isLoading;

    final inPool = [
      for (final disk in disks)
        if (disk.inPool) disk,
    ]..sort((a, b) => compareDiskNames(a.name, b.name));
    final unused = [
      for (final disk in disks)
        if (!disk.inPool) disk,
    ]..sort((a, b) => compareDiskNames(a.name, b.name));

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        AppSpacing.gutter + ServiceTabWell.insetOf(context),
        AppSpacing.l,
        AppSpacing.gutter + ServiceTabWell.insetOf(context),
        FloatingNavBarMetrics.getScrollViewBottomPadding(context),
      ),
      // A section with no disk is left out, not drawn empty: a server whose
      // disks are all in pools has no "Not in a pool" to show.
      children: [
        if (inPool.isNotEmpty)
          _Section(
            title: 'In pools',
            disks: inPool,
            reported: errors,
            temperatures: temps,
            loadingTemperatures: loadingTemps,
          ),
        if (inPool.isNotEmpty && unused.isNotEmpty)
          const SizedBox(height: AppSpacing.l),
        if (unused.isNotEmpty)
          _Section(
            title: 'Not in a pool',
            disks: unused,
            reported: errors,
            temperatures: temps,
            loadingTemperatures: loadingTemps,
          ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final List<TrueNasDisk> disks;
  final Map<String, int> reported;
  final Map<String, TrueNasDiskTemperature>? temperatures;
  final bool loadingTemperatures;

  const _Section({
    required this.title,
    required this.disks,
    required this.reported,
    required this.temperatures,
    required this.loadingTemperatures,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader.flushAction(
          title: title,
          trailing: Text(
            '${disks.length}',
            style: theme.textTheme.labelSmall!.tabular.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.m),
        for (final disk in disks)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.m),
            child: _DiskRow(
              disk: disk,
              reported: reported[disk.name],
              temperature: temperatures?[disk.name],
              loadingTemperature: loadingTemperatures,
            ),
          ),
        const SizedBox(height: AppSpacing.xs),
      ],
    );
  }
}

class _DiskRow extends StatelessWidget {
  final TrueNasDisk disk;
  final int? reported;
  final TrueNasDiskTemperature? temperature;
  final bool loadingTemperature;

  const _DiskRow({
    required this.disk,
    required this.reported,
    required this.temperature,
    required this.loadingTemperature,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final amber = statusToneColor(colorScheme, StatusTone.warning);

    return PressableScale(
      onTap: () => context.push(ServiceRoutes.truenasDisk(disk.name)),
      child: AppCard.surfaceOutlined(
        child: Row(
          children: [
            Icon(
              Symbols.storage_rounded,
              size: DesignTokens.sizeIcon,
              color: colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: AppSpacing.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    disk.name,
                    style: theme.textTheme.bodyMedium!.mono.weight(
                      FontWeight.w600,
                    ),
                  ),
                  Text.rich(
                    TextSpan(
                      style: theme.textTheme.labelSmall!.tabular.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                      children: [
                        TextSpan(text: diskSummaryLine(disk)),
                        if (reported case final count?) ...[
                          const TextSpan(text: dotSeparator),
                          TextSpan(
                            text: diskErrorsClause(count),
                            style: TextStyle(color: amber),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.m),
            if (!loadingTemperature)
              Text(
                temperatureWord(temperature?.celsius),
                // Hot: the amber says nothing to a listener, so the label does.
                semanticsLabel: temperature?.isHot == true
                    ? hotTemperatureLabel(temperature!)
                    : null,
                style: theme.textTheme.labelSmall!.tabular.copyWith(
                  // Amber at or above the disk's own critical threshold.
                  color: temperature?.isHot == true
                      ? amber
                      : colorScheme.onSurfaceVariant,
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
      ),
    );
  }
}
