import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/percent_format.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/widgets/app_card.dart';
import 'package:cupola/core/widgets/floating_bottom_nav_bar.dart';
import 'package:cupola/core/widgets/pressable_scale.dart';
import 'package:cupola/core/widgets/section_header.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/features/qbittorrent/domain/models/parse_utils.dart';
import 'package:cupola/features/truenas/domain/models/disk.dart';
import 'package:cupola/features/truenas/domain/models/pool.dart';
import 'package:cupola/features/truenas/domain/truenas_capability.dart';
import 'package:cupola/features/truenas/domain/truenas_disk_words.dart';
import 'package:cupola/features/truenas/domain/truenas_words.dart';
import 'package:cupola/features/truenas/presentation/storage/truenas_storage_actions.dart';
import 'package:cupola/features/truenas/presentation/storage/truenas_storage_providers.dart';
import 'package:cupola/features/truenas/presentation/truenas_capability.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_async_body.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_info_row.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_section_scaffold.dart';

/// How often a running scan is read again, so the scrub card's percentage and
/// estimate move while the page is open.
const truenasScanRefresh = Duration(seconds: 10);

class TrueNasPoolDetailScreen extends ConsumerStatefulWidget {
  final String poolName;
  const TrueNasPoolDetailScreen({super.key, required this.poolName});

  @override
  ConsumerState<TrueNasPoolDetailScreen> createState() =>
      _TrueNasPoolDetailScreenState();
}

class _TrueNasPoolDetailScreenState
    extends ConsumerState<TrueNasPoolDetailScreen> {
  Timer? _refresh;

  @override
  void dispose() {
    _refresh?.cancel();
    super.dispose();
  }

  /// Refreshes the pool every [truenasScanRefresh] while a scan runs, and only
  /// then. A paused scan is not running, so it is not polled.
  void _syncRefresh(bool scanning) {
    if (scanning) {
      _refresh ??= Timer.periodic(truenasScanRefresh, (_) {
        if (mounted) ref.invalidate(truenasPoolProvider(widget.poolName));
      });
    } else {
      _refresh?.cancel();
      _refresh = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final poolName = widget.poolName;
    final pool = ref.watch(truenasPoolProvider(poolName));
    final loaded = pool.value;
    final scanning = loaded?.isScanning ?? false;
    // Read after the frame, so a rebuild never starts or stops a timer
    // mid-build. Idempotent: a timer that is already running is left alone.
    final polling = scanning && loaded != null && !loaded.scanPaused;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncRefresh(polling);
    });

    return TrueNasSectionScaffold(
      title: poolName,
      capabilityAreas: {TrueNasCapabilityArea.scrubRun.key},
      actions: [
        // A scan that is running or paused has its own controls in the card.
        if (!scanning)
          trueNasGatedIcon(
            ref: ref,
            area: TrueNasCapabilityArea.scrubRun.key,
            verbPhrase: 'start a scrub',
            tooltip: 'Start scrub',
            icon: const Icon(Icons.cleaning_services_outlined),
            onTap: () => runPoolScrub(context, ref, poolName),
          ),
      ],
      body: TrueNasAsyncBody(
        value: pool,
        onRetry: () => ref.invalidate(truenasPoolProvider(poolName)),
        data: (data) => data == null
            ? ListView(
                children: const [
                  Padding(
                    padding: EdgeInsets.all(AppSpacing.xl),
                    child: Text('Pool not found.'),
                  ),
                ],
              )
            : _PoolDetailBody(pool: data),
      ),
    );
  }
}

class _PoolDetailBody extends ConsumerWidget {
  final TrueNasPool pool;
  const _PoolDetailBody({required this.pool});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final used = pool.usedFraction;
    final disks = ref.watch(truenasDisksProvider).value ?? const [];
    final temperatures = ref.watch(truenasDiskTemperaturesProvider);
    final temps = temperatures.hasValue || temperatures.hasError
        ? temperatures.value
        : null;
    final loadingTemps = temps == null && temperatures.isLoading;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.lg,
        FloatingNavBarMetrics.getScrollViewBottomPadding(context),
      ),
      children: [
        if (pool.scrubRunning || pool.scrubPaused) ...[
          _ScrubCard(pool: pool),
          const SizedBox(height: AppSpacing.md),
        ],
        AppCard.surfaceOutlined(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TrueNasInfoRow(
                label: 'Status',
                value: pool.stateWord,
                // Amber, not red: a DEGRADED pool is a fault the server is
                // reporting, and red belongs to a server that reported nothing.
                valueColor: statusToneColor(
                  theme.colorScheme,
                  pool.sound ? StatusTone.success : StatusTone.warning,
                ),
              ),
              TrueNasInfoRow(
                label: 'Capacity',
                value: pool.sizeBytes != null
                    ? formatSize(pool.sizeBytes!)
                    : null,
              ),
              TrueNasInfoRow(
                label: 'Allocated',
                value: pool.allocatedBytes != null
                    ? formatSize(pool.allocatedBytes!)
                    : null,
              ),
              TrueNasInfoRow(
                label: 'Free',
                value: pool.freeBytes != null
                    ? formatSize(pool.freeBytes!)
                    : null,
              ),
              if (used != null)
                TrueNasInfoRow(label: 'Used', value: formatPercent(used * 100)),
              // The scrub card shows a running or stopped scan, so the row
              // would repeat it.
              if (pool.scanState != null &&
                  !pool.scrubRunning &&
                  !pool.scrubPaused)
                TrueNasInfoRow(
                  label: 'Last scan',
                  value: pool.scanPercentage != null
                      ? '${scanStateWord(pool.scanState!).label}\u00A0· ${formatPercent(pool.scanPercentage!)}'
                      : scanStateWord(pool.scanState!).label,
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        const SectionHeader.flush(title: 'Topology', showChevron: false),
        const SizedBox(height: AppSpacing.sm),
        if (!pool.hasTopology)
          AppCard.surfaceOutlined(
            child: Text(
              'Topology unavailable.',
              style: theme.textTheme.bodySmall,
            ),
          )
        else
          for (final entry in pool.topology.entries)
            _TopologyCategory(
              category: entry.key,
              vdevs: entry.value,
              disks: {for (final disk in disks) disk.name: disk},
              temperatures: temps,
              loadingTemperatures: loadingTemps,
            ),
      ],
    );
  }
}

/// The running or paused scrub: its percentage, what is left, and the controls
/// that act on it.
class _ScrubCard extends ConsumerWidget {
  final TrueNasPool pool;
  const _ScrubCard({required this.pool});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final amber = statusToneColor(colorScheme, StatusTone.warning);
    final paused = pool.scrubPaused;
    final percent = pool.scanPercentage;
    final poolName = pool.name;

    final estimate = paused ? '' : scrubEstimateWord(pool.scanSecondsLeft);
    final errors = scrubErrorsWord(pool.scanErrors);
    final hasErrors = (pool.scanErrors ?? 0) > 0;

    return AppCard.surfaceOutlined(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            paused ? scrubPausedTitle(percent) : scrubbingTitle(percent),
            style: theme.textTheme.titleSmall!.weight(FontWeight.w600),
          ),
          if (percent != null) ...[
            const SizedBox(height: AppSpacing.sm),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: (percent / 100).clamp(0, 1).toDouble(),
                minHeight: 6,
                color: colorScheme.onSurfaceVariant,
                backgroundColor: colorScheme.surfaceContainerHighest,
              ),
            ),
          ],
          if (paused) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              scrubResumeHint,
              style: theme.textTheme.labelSmall!.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (!paused && (estimate.isNotEmpty || errors != null)) ...[
            const SizedBox(height: AppSpacing.xs),
            Text.rich(
              TextSpan(
                style: theme.textTheme.labelSmall!.tabular.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
                children: [
                  if (estimate.isNotEmpty) TextSpan(text: estimate),
                  if (estimate.isNotEmpty && errors != null)
                    const TextSpan(text: dotSeparator),
                  if (errors != null)
                    TextSpan(
                      text: errors,
                      style: hasErrors ? TextStyle(color: amber) : null,
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          _controls(context, ref, paused: paused, poolName: poolName),
        ],
      ),
    );
  }

  /// The scrub's two controls: side by side, and past 130% text stacked full
  /// width one under the other, as the app page's actions stack, so a label is
  /// never clipped.
  Widget _controls(
    BuildContext context,
    WidgetRef ref, {
    required bool paused,
    required String poolName,
  }) {
    final stacked = MediaQuery.textScalerOf(context).scale(16) > 16 * 1.3;
    final primary = paused
        ? _ScrubButton(
            poolName: poolName,
            verbPhrase: 'resume a scrub',
            label: 'Resume',
            onTap: () => resumePoolScrub(context, ref, poolName),
          )
        : _ScrubButton(
            poolName: poolName,
            verbPhrase: 'pause a scrub',
            label: 'Pause',
            onTap: () => pausePoolScrub(context, ref, poolName),
          );
    final cancel = _ScrubButton(
      poolName: poolName,
      verbPhrase: 'cancel a scrub',
      label: 'Cancel scrub',
      onTap: () => cancelPoolScrub(context, ref, poolName),
    );
    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          primary,
          const SizedBox(height: AppSpacing.sm),
          cancel,
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: primary),
        const SizedBox(width: AppSpacing.sm),
        Expanded(child: cancel),
      ],
    );
  }
}

/// One scrub control, gated like every write on this page.
class _ScrubButton extends ConsumerWidget {
  final String poolName;
  final String verbPhrase;
  final String label;
  final VoidCallback onTap;

  const _ScrubButton({
    required this.poolName,
    required this.verbPhrase,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return trueNasGatedButton(
      ref: ref,
      area: TrueNasCapabilityArea.scrubRun.key,
      verbPhrase: verbPhrase,
      onTap: onTap,
      builder: (context, onPressed, annotate) => OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(44, 44),
          visualDensity: VisualDensity.standard,
        ),
        child: annotate(Text(label)),
      ),
    );
  }
}

class _TopologyCategory extends StatelessWidget {
  final String category;
  final List<TrueNasVdev> vdevs;
  final Map<String, TrueNasDisk> disks;
  final Map<String, double?>? temperatures;
  final bool loadingTemperatures;

  const _TopologyCategory({
    required this.category,
    required this.vdevs,
    required this.disks,
    required this.temperatures,
    required this.loadingTemperatures,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: AppCard.surfaceOutlined(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              topologyCategoryWord(category),
              // One label introducing each topology region, in the micro role
              // and sentence case, rather than a hand-written letterSpacing.
              style: AppTheme.chrome(
                context,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            for (final vdev in vdevs) ...[
              Row(
                children: [
                  Text(
                    vdevCountWord(vdev.type, vdev.members.length),
                    style: theme.textTheme.bodyMedium!.weight(FontWeight.w600),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  _StatusDot(status: vdev.status),
                ],
              ),
              for (final member in vdev.members)
                _MemberRow(
                  member: member,
                  disk: disks[member.name],
                  temperature: temperatures?[member.name],
                  loadingTemperature: loadingTemperatures,
                ),
              const SizedBox(height: AppSpacing.xs),
            ],
          ],
        ),
      ),
    );
  }
}

/// One disk of a vdev: its name, its size and type, its state, its
/// temperature. The row opens the disk's own page.
class _MemberRow extends StatelessWidget {
  final TrueNasVdevMember member;
  final TrueNasDisk? disk;
  final double? temperature;
  final bool loadingTemperature;

  const _MemberRow({
    required this.member,
    required this.disk,
    required this.temperature,
    required this.loadingTemperature,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final detail = [
      if (disk != null) sizeWord(disk!.sizeBytes),
      if (disk != null && diskTypeWord(disk!.type).isNotEmpty)
        diskTypeWord(disk!.type),
      memberStateWord(member),
    ].join(dotSeparator);

    return Padding(
      padding: const EdgeInsets.only(left: AppSpacing.md, top: 2),
      child: PressableScale(
        onTap: () => context.push(ServiceRoutes.truenasDisk(member.name)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            children: [
              Icon(
                Icons.storage_rounded,
                size: DesignTokens.sizeIconXs,
                color: muted,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      member.name,
                      style: theme.textTheme.bodySmall!.mono.weight(
                        FontWeight.w600,
                      ),
                    ),
                    Text(
                      detail,
                      style: theme.textTheme.labelSmall!.tabular.copyWith(
                        color: muted,
                      ),
                    ),
                  ],
                ),
              ),
              if (!loadingTemperature)
                Text(
                  temperatureWord(temperature),
                  style: theme.textTheme.labelSmall!.tabular.copyWith(
                    color: muted,
                  ),
                ),
              const SizedBox(width: AppSpacing.xs),
              Icon(
                Icons.chevron_right_rounded,
                size: DesignTokens.sizeIcon,
                color: muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusDot extends StatelessWidget {
  final String status;
  const _StatusDot({required this.status});

  @override
  Widget build(BuildContext context) {
    final healthy = status.toUpperCase() == 'ONLINE';
    final color = statusToneColor(
      Theme.of(context).colorScheme,
      healthy ? StatusTone.success : StatusTone.warning,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          zfsStateWord(status),
          style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color),
        ),
      ],
    );
  }
}
