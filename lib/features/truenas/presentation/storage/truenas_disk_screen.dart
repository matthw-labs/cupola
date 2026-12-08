import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/widgets/app_card.dart';
import 'package:cupola/core/widgets/floating_bottom_nav_bar.dart';
import 'package:cupola/core/widgets/inline_error_retry.dart';
import 'package:cupola/core/widgets/section_header.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/features/settings/domain/connection_presentation.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/domain/models/disk.dart';
import 'package:cupola/features/truenas/domain/truenas_capability.dart';
import 'package:cupola/features/truenas/domain/truenas_disk_words.dart';
import 'package:cupola/features/truenas/presentation/storage/truenas_storage_actions.dart';
import 'package:cupola/features/truenas/presentation/storage/truenas_storage_providers.dart';
import 'package:cupola/features/truenas/presentation/truenas_capability.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_async_body.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_info_row.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_section_scaffold.dart';

/// One disk: what it reported, its temperature, and the facts the server keeps
/// about it. Read only: spin-down and description are edited with the settings
/// forms in a later lot.
class TrueNasDiskScreen extends ConsumerWidget {
  final String diskName;
  const TrueNasDiskScreen({super.key, required this.diskName});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final disks = ref.watch(truenasDisksProvider);
    final disk = disks.value?.where((d) => d.name == diskName).firstOrNull;

    return TrueNasSectionScaffold(
      title: diskName,
      subtitle: disk == null ? null : _summary(disk),
      capabilityAreas: {TrueNasCapabilityArea.scrubRun.key},
      body: TrueNasAsyncBody(
        value: disks,
        onRetry: () => ref.invalidate(truenasDisksProvider),
        data: (data) => disk == null
            ? ListView(
                children: const [
                  Padding(
                    padding: EdgeInsets.all(AppSpacing.xl),
                    child: Text('Disk not found.'),
                  ),
                ],
              )
            : _DiskBody(disk: disk),
      ),
    );
  }
}

/// The model, then the size, type and pool: `WDC WD40EFRX · 4.0 TB HDD · pool
/// other`. The model is left out when the server gave none.
String _summary(TrueNasDisk disk) => [
  if (disk.model case final model? when model.isNotEmpty) model,
  diskSummaryLine(disk),
].join(dotSeparator);

class _DiskBody extends ConsumerWidget {
  final TrueNasDisk disk;
  const _DiskBody({required this.disk});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final alerts = ref.watch(truenasAlertsProvider);
    final pool = disk.inPool
        ? ref.watch(truenasPoolProvider(disk.pool!))
        : null;
    final reported = alerts.value == null
        ? null
        : reportedDiskErrors(alerts.value!)[disk.name];
    final loadedPool = pool?.value;
    final member = loadedPool?.memberNamed(disk.name);

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.lg,
        FloatingNavBarMetrics.getScrollViewBottomPadding(context),
      ),
      children: [
        if (alerts.hasError)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: InlineErrorRetry(
              message: sectionFailureMessage(
                ServiceKey.truenas,
                alerts.error!,
                consequence: 'the disk’s reported errors are not shown',
              ),
              error: alerts.error!,
              service: ServiceKey.truenas,
              onRetry: () => ref.invalidate(truenasAlertsProvider),
            ),
          ),
        if (reported != null) ...[
          _FaultCard(
            disk: disk,
            reported: reported,
            zfsCounted: member?.errors,
            lastScrub: loadedPool == null ? null : lastScrubWord(loadedPool),
            canScrub:
                loadedPool != null && !loadedPool.isScanning && disk.inPool,
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        _TemperatureSection(disk: disk),
        const SizedBox(height: AppSpacing.md),
        SectionHeader.flush(title: 'Disk', showChevron: false),
        const SizedBox(height: AppSpacing.sm),
        AppCard.surfaceOutlined(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TrueNasInfoRow(
                label: 'Serial',
                value: disk.serial,
                machine: true,
              ),
              TrueNasInfoRow(label: 'Size', value: sizeWord(disk.sizeBytes)),
              TrueNasInfoRow(
                label: 'Spin down',
                value: diskSpinDownWord(disk.hddStandby),
              ),
              TrueNasInfoRow(
                label: 'Description',
                value: disk.description == null || disk.description!.isEmpty
                    ? 'None'
                    : disk.description,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The fault card a disk with reported errors opens with: the amber sentence,
/// the counts beneath it, and the one remedy, a scrub of its pool.
class _FaultCard extends ConsumerWidget {
  final TrueNasDisk disk;
  final int reported;
  final int? zfsCounted;
  final String? lastScrub;
  final bool canScrub;

  const _FaultCard({
    required this.disk,
    required this.reported,
    required this.zfsCounted,
    required this.lastScrub,
    required this.canScrub,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final amber = statusToneColor(colorScheme, StatusTone.warning);
    final pool = disk.pool;

    return AppCard.surfaceOutlined(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.warning_amber_rounded,
                size: DesignTokens.sizeIcon,
                color: amber,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  diskFaultSentence(reported: reported, zfsCounted: zfsCounted),
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          TrueNasInfoRow(
            label: 'Disk reports',
            value: errorCountWord(reported),
          ),
          if (disk.inPool) ...[
            TrueNasInfoRow(
              label: 'ZFS errors',
              value: zfsCounted == null ? null : '$zfsCounted',
            ),
            TrueNasInfoRow(label: 'Last scrub', value: lastScrub),
          ],
          if (canScrub && pool != null) ...[
            const SizedBox(height: AppSpacing.md),
            SizedBox(
              width: double.infinity,
              child: trueNasGatedButton(
                ref: ref,
                area: TrueNasCapabilityArea.scrubRun.key,
                verbPhrase: 'start a scrub',
                onTap: () => runPoolScrub(context, ref, pool),
                builder: (context, onPressed, annotate) => FilledButton(
                  onPressed: onPressed,
                  style: FilledButton.styleFrom(
                    backgroundColor: statusToneFill(
                      colorScheme,
                      StatusTone.warning,
                    ),
                    foregroundColor: colorScheme.onSurface,
                    minimumSize: const Size(44, 44),
                    visualDensity: VisualDensity.standard,
                  ),
                  child: annotate(Text('Scrub pool $pool')),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The disk's temperature now, and its range over the last
/// [truenasTemperatureDays] days.
class _TemperatureSection extends ConsumerWidget {
  final TrueNasDisk disk;
  const _TemperatureSection({required this.disk});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final temps = ref.watch(truenasDiskTemperaturesProvider);
    final range = ref.watch(truenasDiskTemperatureRangeProvider(disk.name));
    final now = temps.value?[disk.name];
    final loaded = range.value;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader.flush(title: 'Temperature', showChevron: false),
        const SizedBox(height: AppSpacing.sm),
        AppCard.surfaceOutlined(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (temps.hasError)
                InlineErrorRetry(
                  message: sectionFailureMessage(
                    ServiceKey.truenas,
                    temps.error!,
                    consequence: 'the temperature is not shown',
                  ),
                  error: temps.error!,
                  service: ServiceKey.truenas,
                  onRetry: () =>
                      ref.invalidate(truenasDiskTemperaturesProvider),
                )
              else
                TrueNasInfoRow(
                  label: 'Now',
                  value: now == null ? null : temperatureWord(now),
                ),
              TrueNasInfoRow(
                label: 'Last $truenasTemperatureDays days',
                value: loaded == null
                    ? null
                    : temperatureRangeWord(loaded.min, loaded.max),
              ),
              TrueNasInfoRow(
                label: 'Average',
                value: loaded == null ? null : temperatureWord(loaded.avg),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
