import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/widgets/app_card.dart';
import 'package:cupola/core/widgets/failure_remedy.dart';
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
                    padding: EdgeInsets.all(AppSpacing.x2l),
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
    final temperature = ref
        .watch(truenasDiskTemperaturesProvider)
        .value?[disk.name];
    final hotSentence = temperature != null && temperature.isHot
        ? diskHotSentence(disk.name, temperature)
        : null;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        AppSpacing.l,
        AppSpacing.gutter,
        FloatingNavBarMetrics.getScrollViewBottomPadding(context),
      ),
      children: [
        if (alerts.hasError)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.l),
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
        if (reported != null || hotSentence != null) ...[
          _FaultCard(
            disk: disk,
            reported: reported,
            hotSentence: hotSentence,
            zfsCounted: member?.errors,
            lastScrub: loadedPool == null ? null : lastScrubWord(loadedPool),
            canScrub:
                loadedPool != null && !loadedPool.isScanning && disk.inPool,
          ),
          const SizedBox(height: AppSpacing.l),
        ],
        _TemperatureSection(disk: disk),
        const SizedBox(height: AppSpacing.l),
        SectionHeader.flush(title: 'Disk', showChevron: false),
        const SizedBox(height: AppSpacing.m),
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

/// The fault card a disk opens with when it reported uncorrectable errors, or
/// runs at or above its own critical temperature: the amber sentences (the
/// errors first), and beneath the errors their counts and the one remedy, a
/// scrub of its pool. A hot disk has no remedy here: a scrub does not cool it.
class _FaultCard extends ConsumerWidget {
  final TrueNasDisk disk;
  final int? reported;
  final String? hotSentence;
  final int? zfsCounted;
  final String? lastScrub;
  final bool canScrub;

  const _FaultCard({
    required this.disk,
    required this.reported,
    required this.hotSentence,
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
    final count = reported;
    final sentences = [
      if (count != null)
        diskFaultSentence(reported: count, zfsCounted: zfsCounted),
      ?hotSentence,
    ];

    return AppCard.surfaceOutlined(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Symbols.warning_amber_rounded,
                size: DesignTokens.sizeIcon,
                color: amber,
              ),
              const SizedBox(width: AppSpacing.m),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (index, sentence) in sentences.indexed) ...[
                      if (index > 0) const SizedBox(height: AppSpacing.xs),
                      Text(sentence, style: theme.textTheme.bodyMedium),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (count != null) ...[
            const SizedBox(height: AppSpacing.m),
            TrueNasInfoRow(label: 'Disk reports', value: errorCountWord(count)),
            if (disk.inPool) ...[
              TrueNasInfoRow(
                label: 'ZFS errors',
                value: zfsCounted == null ? null : '$zfsCounted',
              ),
              TrueNasInfoRow(label: 'Last scrub', value: lastScrub),
            ],
          ],
          if (count != null && canScrub && pool != null) ...[
            const SizedBox(height: AppSpacing.l),
            SizedBox(
              width: double.infinity,
              child: trueNasGatedButton(
                ref: ref,
                area: TrueNasCapabilityArea.scrubRun.key,
                verbPhrase: 'start a scrub',
                onTap: () => runPoolScrub(context, ref, pool),
                builder: (context, onPressed, annotate) => FilledButton(
                  onPressed: onPressed,
                  // The remedy of an amber fault: the one amber fill, with
                  // its own foreground.
                  style: remedyFillStyle(context),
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
    final amber = statusToneColor(
      Theme.of(context).colorScheme,
      StatusTone.warning,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader.flush(title: 'Temperature', showChevron: false),
        const SizedBox(height: AppSpacing.m),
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
                  value: now == null ? null : temperatureWord(now.celsius),
                  // Amber at or above the disk's own critical threshold.
                  valueColor: now?.isHot == true ? amber : null,
                  valueSemanticsLabel: now?.isHot == true
                      ? hotTemperatureLabel(now!)
                      : null,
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
