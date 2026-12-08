import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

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
                icon: Icons.storage_rounded,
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
        AppSpacing.lg + ServiceTabWell.insetOf(context),
        AppSpacing.md,
        AppSpacing.lg + ServiceTabWell.insetOf(context),
        FloatingNavBarMetrics.getScrollViewBottomPadding(context),
      ),
      children: [
        _Section(
          title: 'In pools',
          disks: inPool,
          reported: errors,
          temperatures: temps,
          loadingTemperatures: loadingTemps,
          emptyNote: 'No disk is in a pool.',
        ),
        const SizedBox(height: AppSpacing.md),
        _Section(
          title: 'Not in a pool',
          disks: unused,
          reported: errors,
          temperatures: temps,
          loadingTemperatures: loadingTemps,
          emptyNote: 'Every disk is in a pool.',
        ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final List<TrueNasDisk> disks;
  final Map<String, int> reported;
  final Map<String, double?>? temperatures;
  final bool loadingTemperatures;
  final String emptyNote;

  const _Section({
    required this.title,
    required this.disks,
    required this.reported,
    required this.temperatures,
    required this.loadingTemperatures,
    required this.emptyNote,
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
        const SizedBox(height: AppSpacing.sm),
        if (disks.isEmpty)
          AppCard.surfaceOutlined(
            child: Text(emptyNote, style: theme.textTheme.bodySmall),
          )
        else
          for (final disk in disks)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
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
  final double? temperature;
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
              Icons.storage_rounded,
              size: DesignTokens.sizeIcon,
              color: colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: AppSpacing.sm),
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
            const SizedBox(width: AppSpacing.sm),
            if (!loadingTemperature)
              Text(
                temperatureWord(temperature),
                style: theme.textTheme.labelSmall!.tabular.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            const SizedBox(width: AppSpacing.xs),
            Icon(
              Icons.chevron_right_rounded,
              size: DesignTokens.sizeIcon,
              color: colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}
