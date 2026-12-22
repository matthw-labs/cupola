import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/lifecycle/gated_poll.dart';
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
import 'package:cupola/core/app_radius.dart';

/// How often a running scan is read again, so the scrub card's percentage and
/// estimate move while the page is open.
const truenasScanRefresh = Duration(seconds: 10);

class TrueNasPoolDetailScreen extends ConsumerWidget {
  final String poolName;
  const TrueNasPoolDetailScreen({super.key, required this.poolName});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pool = ref.watch(truenasPoolProvider(poolName));
    final loaded = pool.value;
    final scanning = loaded?.isScanning ?? false;

    // The pool is read again every [truenasScanRefresh] while a scrub runs
    // unpaused, and only while this page is on screen (the gate pauses it
    // in the background and under a pushed page). One id per pool: the
    // poller's last-tick record is per unit of work.
    return VisibilityPoller(
      id: 'truenas.pool.$poolName',
      interval: truenasScanRefresh,
      enabled: loaded?.scrubRunning ?? false,
      // A tick that invalidates a read still in flight throws it away and
      // restarts it, so a read slower than the interval never lands. This
      // is the `readAgainUnlessInFlight` rule inline: that extension is on
      // `Ref`, and a widget holds a `WidgetRef`.
      onTick: () {
        final provider = truenasPoolProvider(poolName);
        if (ref.exists(provider) && ref.read(provider).isLoading) return;
        ref.invalidate(provider);
      },
      child: TrueNasSectionScaffold(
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
              icon: const Icon(Symbols.cleaning_services_rounded),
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
                      padding: EdgeInsets.all(AppSpacing.x2l),
                      child: Text('Pool not found.'),
                    ),
                  ],
                )
              : _PoolDetailBody(pool: data),
        ),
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
        AppSpacing.gutter,
        AppSpacing.l,
        AppSpacing.gutter,
        FloatingNavBarMetrics.getScrollViewBottomPadding(context),
      ),
      children: [
        if (pool.scrubRunning || pool.scrubPaused) ...[
          _ScrubCard(pool: pool),
          const SizedBox(height: AppSpacing.l),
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
                  pool.clean ? StatusTone.success : StatusTone.warning,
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
                TrueNasInfoRow(label: 'Last scan', value: lastScanWord(pool)),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.l),
        const SectionHeader.flush(title: 'Topology', showChevron: false),
        const SizedBox(height: AppSpacing.m),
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
            const SizedBox(height: AppSpacing.m),
            ClipRSuperellipse(
              borderRadius: BorderRadius.circular(AppRadius.hair),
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
          const SizedBox(height: AppSpacing.l),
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
            verbPhrase: 'start a scrub again',
            label: 'Start again',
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
          const SizedBox(height: AppSpacing.m),
          cancel,
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: primary),
        const SizedBox(width: AppSpacing.m),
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
  final Map<String, TrueNasDiskTemperature>? temperatures;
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
      padding: const EdgeInsets.only(bottom: AppSpacing.m),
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
              // A Wrap, not a Row: a long state word (`Not in service`)
              // beside `RAIDZ2 of 3` overflows a phone width, and the
              // state drops under the count whole rather than clipped.
              Wrap(
                spacing: AppSpacing.m,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    vdevCountWord(vdev.type, vdev.members.length),
                    style: theme.textTheme.bodyMedium!.weight(FontWeight.w600),
                  ),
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
  final TrueNasDiskTemperature? temperature;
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
      padding: const EdgeInsets.only(left: AppSpacing.l, top: AppSpacing.x2s),
      child: PressableScale(
        onTap: () => context.push(ServiceRoutes.truenasDisk(member.name)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            children: [
              Icon(
                Symbols.storage_rounded,
                size: DesignTokens.sizeIconXs,
                color: muted,
              ),
              const SizedBox(width: AppSpacing.m),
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
                  temperatureWord(temperature?.celsius),
                  semanticsLabel: temperature?.isHot == true
                      ? hotTemperatureLabel(temperature!)
                      : null,
                  style: theme.textTheme.labelSmall!.tabular.copyWith(
                    // Amber at or above the disk's own critical threshold.
                    color: temperature?.isHot == true
                        ? statusToneColor(theme.colorScheme, StatusTone.warning)
                        : muted,
                  ),
                ),
              const SizedBox(width: AppSpacing.xs),
              Icon(
                Symbols.chevron_right_rounded,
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
    // Amber is a reported fault. A state TrueNAS did not give (UNKNOWN),
    // one taken out of use on purpose (OFFLINE), and a code this app does
    // not know read neutral, never amber.
    final tone = switch (status.trim().toUpperCase()) {
      'ONLINE' => StatusTone.success,
      'DEGRADED' ||
      'FAULTED' ||
      'UNAVAIL' ||
      'REMOVED' ||
      'SUSPENDED' => StatusTone.warning,
      _ => StatusTone.neutral,
    };
    final color = statusToneColor(Theme.of(context).colorScheme, tone);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: AppSpacing.xs),
        Text(
          zfsStateWord(status),
          style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color),
        ),
      ],
    );
  }
}
