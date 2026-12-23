import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/providers/async_value_kept.dart';
import 'package:cupola/core/capability/connection_capability.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/activity/presentation/widgets/storage_alert_card.dart';
import 'package:cupola/features/home/domain/storage.dart' show StoragePool;
import 'package:cupola/features/home/presentation/widgets/storage_module.dart';
import 'package:cupola/features/services/domain/attention_door.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/settings/data/settings_provider.dart'
    show activeInstanceProvider;
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/domain/models/system_info.dart';
import 'package:cupola/features/truenas/domain/truenas_overview.dart';
import 'package:cupola/features/truenas/domain/truenas_capability.dart';
import 'package:cupola/features/truenas/domain/truenas_view.dart';
import 'package:cupola/features/truenas/presentation/truenas_capability.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_apps_providers.dart';
import 'package:cupola/features/truenas/presentation/overview/truenas_overview_providers.dart';
import 'package:cupola/features/truenas/presentation/reporting/truenas_metrics_provider.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';
import 'package:cupola/features/truenas/presentation/virt/truenas_virt_providers.dart';
import 'package:cupola/features/services/presentation/services_decisions.dart'
    show trueNasAlertDecision;
import 'package:cupola/features/unraid/presentation/unraid_overview_provider.dart'
    show unraidUptimeLabel;

/// The first tab of TrueNAS: what needs you first, then the pools, what is
/// running, and the machine.
///
/// It draws neither the app bar nor the tab bar: `ServiceHomeScreen` owns the
/// first and `ServiceTabScaffold` the second, and this page reserves the room
/// with [topPadding]. Sections load and fail on their own, so an apps read that
/// fails leaves the pools and the services where they were.
///
/// Where it departs from the TrueNAS tabs board of the mockup: there is no
/// `Warmest disk` line (no read of disk temperatures yet), no replication
/// notice and no `Clear all` (both are lot B), and the alert card's ghost
/// button is `Dismiss`, not `Open disk`, since there is no disk page. A
/// line's tone is drawn as the dot beside it, not on its words. `Dismiss` is
/// tappable and refuses on the tap, as the dashboard's did; dimming it is for lot B.
class TrueNasOverviewScreen extends StatelessWidget {
  const TrueNasOverviewScreen({
    super.key,
    this.topPadding = ServiceOverviewPage.hostedTopPadding,
  });

  /// Height of the chrome the host draws above this page.
  final double topPadding;

  @override
  Widget build(BuildContext context) {
    return ServiceOverviewPage(
      service: ServiceKey.truenas,
      topPadding: topPadding,
      refresh: invalidateTrueNasOverview,
      poller: truenasMetricsPollProvider,
      sections: (ref) => const [
        // The key's banner, first, when it may not write what this page does.
        ServiceOverviewPlaced.across(child: _CapabilitySection()),
        _NeedsYouSection(),
        ServiceOverviewPlaced.side(child: _NoticesSection()),
        _PoolsSection(),
        _RunningSection(),
        ServiceOverviewPlaced.side(child: _MachineSection()),
      ],
    );
  }
}

/// The banner that says what the key cannot do, drawn only when it cannot
/// write the alerts this page dismisses.
class _CapabilitySection extends ConsumerWidget {
  const _CapabilitySection();

  @override
  Widget build(BuildContext context, WidgetRef ref) => CapabilityBannerSlot(
    connectionId: capabilityConnectionId(ref, ServiceKey.truenas),
    copy: trueNasCapabilityCopy,
    resources: {TrueNasCapabilityArea.alerts.key},
  );
}

/// The lens connection's name and id, the two facts every decision of this
/// page carries.
({String id, String? name}) _lens(WidgetRef ref) {
  final instance = ref.watch(activeInstanceProvider(ServiceKey.truenas));
  return (id: instance?.id ?? '', name: instance?.label);
}

// ─── 1. Needs you ───────────────────────────────────────────────────────────

/// Each alert that needs somebody, as the card of its own: a disk's pool, a
/// certificate, anything TrueNAS reports at warning or worse. Nothing when
/// nothing does (and nothing while the dashboard is in flight or failed: its
/// own sections say so).
class _NeedsYouSection extends ConsumerWidget {
  const _NeedsYouSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dashboard = ref.watch(truenasDashboardProvider).asData?.value;
    if (dashboard == null) return const SizedBox.shrink();
    final lens = _lens(ref);
    final faults = [
      for (final alert in dashboard.alerts)
        if (trueNasAlertDecision(
              alert,
              instanceId: lens.id,
              connectionName: lens.name,
              route: null,
            )
            case final decision?)
          (alert: alert, decision: decision),
    ];
    if (faults.isEmpty) return const SizedBox.shrink();

    return ServiceOverviewSection(
      service: ServiceKey.truenas,
      title: 'Needs you',
      subtitle: faults.length == 1 ? '1 fault' : '${faults.length} faults',
      child: Column(
        children: [
          for (final (index, fault) in faults.indexed)
            StorageAlertCard(
              key: ValueKey(fault.decision.id),
              decision: fault.decision,
              divided: index > 0,
              onDismiss: () async {
                await ref
                    .read(truenasSystemApiProvider)
                    .dismissAlert(fault.alert.id);
                ref.invalidate(truenasDashboardProvider);
              },
            ),
        ],
      ),
    );
  }
}

// ─── 2. Notices ─────────────────────────────────────────────────────────────

/// What is news rather than a fault: the apps with an update, then each alert
/// at INFO or NOTICE. Nothing when there is none.
class _NoticesSection extends ConsumerWidget {
  const _NoticesSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dashboard = ref.watch(truenasDashboardProvider).asData?.value;
    if (dashboard == null) return const SizedBox.shrink();
    final apps = ref.watch(truenasAppsProvider).asData?.value ?? const [];
    final notices = trueNasNotices(dashboard.alerts, apps, now: DateTime.now());
    if (notices.isEmpty) return const SizedBox.shrink();
    final colorScheme = Theme.of(context).colorScheme;

    return ServiceOverviewSection(
      service: ServiceKey.truenas,
      title: 'Notices',
      child: Column(
        children: [
          for (final notice in notices)
            _NoticeRow(notice: notice, colorScheme: colorScheme),
        ],
      ),
    );
  }
}

class _NoticeRow extends StatelessWidget {
  const _NoticeRow({required this.notice, required this.colorScheme});

  final TrueNasNotice notice;
  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context) {
    final door = notice.door;
    return ServiceOverviewRow(
      spoken: [
        notice.title,
        notice.detail,
      ].where((s) => s.isNotEmpty).join(', '),
      leading: _Dot(tone: notice.tone, colorScheme: colorScheme),
      title: notice.title,
      detail: notice.detail,
      onTap: door == null
          ? null
          : () => openAttentionDoor(context, ServiceKey.truenas, door),
      doorHint: door == null
          ? null
          : attentionDoorHint(ServiceKey.truenas, door),
    );
  }
}

/// The dot a row carries in its tone: a state, not a decoration.
class _Dot extends StatelessWidget {
  const _Dot({required this.tone, required this.colorScheme});

  /// The dot's own diameter: the circle glyph is the dot.
  static const double _dotDiameter = 8;

  final StatusTone tone;
  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: DesignTokens.sizeDotInset),
    child: Icon(
      Symbols.circle_rounded,
      fill: 1,
      size: _dotDiameter,
      color: statusToneColor(
        colorScheme,
        tone,
        surface: colorScheme.surfaceContainerLow,
      ),
    ),
  );
}

// ─── 3. Pools ───────────────────────────────────────────────────────────────

/// The pools of the lens connection, each as Home draws it. A tap opens the
/// pool's own page.
class _PoolsSection extends ConsumerWidget {
  const _PoolsSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pools = ref.watch(truenasOverviewPoolsProvider);
    final list = pools.asData?.value;
    return ServiceOverviewSection(
      service: ServiceKey.truenas,
      title: 'Pools',
      subtitle: list == null ? '—' : trueNasPoolsHeadline(list),
      destination: ServiceTab.storage,
      child: AsyncValueWidget<List<StoragePool>>.section(
        value: pools,
        service: ServiceKey.truenas,
        consequence: 'the pools are not shown',
        loadingLabel: 'Loading the pools',
        onRetry: () => ref.invalidate(truenasOverviewPoolsProvider),
        skeleton: const ServiceOverviewRowsSkeleton(rows: 3),
        isEmpty: (value) => value.isEmpty,
        emptyBuilder: const ServiceOverviewEmpty(
          icon: Symbols.storage_rounded,
          label: 'No pools',
        ),
        data: (value) => Column(
          children: [
            for (final (index, pool) in value.indexed)
              StoragePoolRow(
                key: ValueKey('${pool.instanceId}/${pool.name}'),
                pool: pool,
                divided: index > 0,
                onTap: () => openAttentionDoor(
                  context,
                  ServiceKey.truenas,
                  AttentionDoor.page(
                    location: ServiceRoutes.truenasPool(pool.name),
                    hint: 'opens the pool ${pool.name}',
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ─── 4. Running ─────────────────────────────────────────────────────────────

/// Apps, virtual machines, containers and services: one line each, every one
/// loading and failing in its own slot.
class _RunningSection extends ConsumerWidget {
  const _RunningSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final apps = ref.watch(truenasAppsProvider).whenDataKept(trueNasAppsLine);
    final vms = ref
        .watch(truenasVirtInstancesProvider('VM'))
        .whenDataKept((listing) => trueNasInstancesLine(listing, vms: true));
    final containers = ref
        .watch(truenasVirtInstancesProvider('CONTAINER'))
        .whenDataKept((listing) => trueNasInstancesLine(listing, vms: false));
    final services = ref
        .watch(truenasDashboardProvider)
        .whenDataKept((dashboard) => trueNasServicesLine(dashboard.services));

    return ServiceOverviewSection(
      service: ServiceKey.truenas,
      title: 'Running',
      child: Column(
        children: [
          _RunningLine(
            value: apps,
            consequence: 'the apps are not shown',
            icon: Symbols.apps_rounded,
            location: TrueNasView.apps.location,
            hint: 'opens the Apps tab',
            onRetry: () => ref.invalidate(truenasAppsProvider),
          ),
          _RunningLine(
            value: vms,
            consequence: 'the virtual machines are not shown',
            icon: Symbols.computer_rounded,
            location: TrueNasView.vms.location,
            hint: 'opens the virtual machines on Apps',
            onRetry: () => ref.invalidate(truenasVirtInstancesProvider('VM')),
          ),
          _RunningLine(
            value: containers,
            consequence: 'the containers are not shown',
            icon: Symbols.view_in_ar_rounded,
            location: TrueNasView.containers.location,
            hint: 'opens the containers on Apps',
            onRetry: () =>
                ref.invalidate(truenasVirtInstancesProvider('CONTAINER')),
          ),
          _RunningLine(
            value: services,
            consequence: 'the services are not shown',
            icon: Symbols.settings_input_component_rounded,
            door: AttentionDoor.page(
              location: ServiceRoutes.truenasSystemSection('services'),
              hint: 'opens the services on System',
            ),
            onRetry: () => ref.invalidate(truenasDashboardProvider),
          ),
        ],
      ),
    );
  }
}

/// One line of Running. [location] is a tab view, opened by the router; [door]
/// is a page pushed from here. A line with neither is only read.
class _RunningLine extends StatelessWidget {
  const _RunningLine({
    required this.value,
    required this.consequence,
    required this.icon,
    required this.onRetry,
    this.location,
    this.hint,
    this.door,
  });

  final AsyncValue<TrueNasLine?> value;
  final String consequence;
  final IconData icon;
  final VoidCallback onRetry;
  final String? location;

  /// Said after the line when it is a door to [location].
  final String? hint;
  final AttentionDoor? door;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return AsyncValueWidget<TrueNasLine?>.section(
      value: value,
      service: ServiceKey.truenas,
      consequence: consequence,
      loadingLabel: 'Loading ${consequence.replaceFirst('the ', '')}',
      onRetry: onRetry,
      skeleton: const ServiceOverviewRowsSkeleton(rows: 1),
      data: (line) {
        if (line == null) return const SizedBox.shrink();
        final tone = line.detailTone;
        final doorHint = location != null
            ? hint
            : door == null
            ? null
            : attentionDoorHint(ServiceKey.truenas, door!);
        return ServiceOverviewRow(
          spoken: '${line.title}, ${line.detail}',
          leading: tone == null
              ? Icon(
                  icon,
                  size: DesignTokens.sizeIcon,
                  color: colorScheme.onSurfaceVariant,
                )
              : _Dot(tone: tone, colorScheme: colorScheme),
          title: line.title,
          detail: line.detail,
          onTap: location != null
              ? () => GoRouter.maybeOf(context)?.go(location!)
              : door == null
              ? null
              : () => openAttentionDoor(context, ServiceKey.truenas, door!),
          doorHint: doorHint,
        );
      },
    );
  }
}

// ─── 5. Machine ─────────────────────────────────────────────────────────────

/// CPU, memory and uptime, then the way to the graphs. The metrics are read
/// while this page is on screen; a figure TrueNAS did not give is absent.
class _MachineSection extends ConsumerWidget {
  const _MachineSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dashboard = ref.watch(truenasDashboardProvider);
    // The retained value, not `asData`: the five second poll reloads this
    // provider, and `asData` is null for that instant, which made the CPU
    // and Memory rows vanish and jump back on every tick.
    final metrics = ref.watch(truenasDashboardMetricsProvider).value;
    final colorScheme = Theme.of(context).colorScheme;

    return ServiceOverviewSection(
      service: ServiceKey.truenas,
      title: 'Machine',
      child: Column(
        children: [
          AsyncValueWidget<TrueNasSystemInfo>.section(
            value: dashboard.whenDataKept((d) => d.system),
            service: ServiceKey.truenas,
            consequence: 'the machine is not shown',
            loadingLabel: 'Loading the machine',
            onRetry: () => ref.invalidate(truenasDashboardProvider),
            skeleton: const ServiceOverviewRowsSkeleton(rows: 3),
            data: (system) {
              final uptimeSeconds = system.uptimeSeconds;
              final now = DateTime.now();
              final uptime = uptimeSeconds == null
                  ? null
                  : unraidUptimeLabel(
                      now
                          .subtract(Duration(seconds: uptimeSeconds))
                          .toUtc()
                          .toIso8601String(),
                      now: now,
                    );
              final rows = trueNasMachineRows(
                cpuFraction: metrics?.cpuUsage,
                memoryFraction: metrics?.memoryUsage(
                  totalBytes: system.physmemBytes,
                ),
                uptime: uptime,
              );
              return Column(
                children: [
                  for (final row in rows)
                    _MachineRow(
                      value: row.value,
                      label: row.label,
                      colorScheme: colorScheme,
                    ),
                ],
              );
            },
          ),
          ServiceOverviewRow(
            spoken: 'Graphs, charts of the machine',
            leading: Icon(
              Symbols.show_chart_rounded,
              size: DesignTokens.sizeIcon,
              color: colorScheme.onSurfaceVariant,
            ),
            title: 'Graphs',
            detail: 'Charts of the machine',
            onTap: () => openAttentionDoor(
              context,
              ServiceKey.truenas,
              const AttentionDoor.page(
                location: ServiceRoutes.truenasGraphs,
                hint: 'opens the reporting graphs',
              ),
            ),
            doorHint: attentionDoorHint(
              ServiceKey.truenas,
              const AttentionDoor.page(
                location: ServiceRoutes.truenasGraphs,
                hint: 'opens the reporting graphs',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A machine figure: its value as the title and its label beneath, the shape
/// Unraid's System rows use.
class _MachineRow extends StatelessWidget {
  const _MachineRow({
    required this.value,
    required this.label,
    required this.colorScheme,
  });

  final String value;
  final String label;
  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context) {
    final icon = switch (label) {
      'CPU' => Symbols.speed_rounded,
      'Memory' => Symbols.memory_rounded,
      _ => Symbols.schedule_rounded,
    };
    return ServiceOverviewRow(
      spoken: '$label, $value',
      leading: Icon(
        icon,
        size: DesignTokens.sizeIcon,
        color: colorScheme.onSurfaceVariant,
      ),
      title: value,
      detail: label,
    );
  }
}
