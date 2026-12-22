import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/providers/async_value_kept.dart';
import 'package:cupola/core/status/lexicon.dart';
import 'package:cupola/core/utils/arr_activity_display.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/containers/domain/container_words.dart';
import 'package:cupola/features/containers/domain/models/container_host.dart';
import 'package:cupola/features/containers/domain/models/managed_container.dart';
import 'package:cupola/features/containers/domain/models/managed_stack.dart';
import 'package:cupola/features/containers/presentation/container_actions.dart';
import 'package:cupola/features/containers/presentation/container_lists_screen.dart';
import 'package:cupola/features/containers/presentation/containers_provider.dart';
import 'package:cupola/features/containers/presentation/widgets/container_tiles.dart';
import 'package:cupola/features/services/domain/attention_door.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/services/presentation/service_kpi_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// How many rows a section of this page draws before it leaves the rest to its
/// tab.
const int containerPreviewRows = 5;

/// The first tab of a container manager's room: what has gone wrong, the stacks
/// and, from two on, the hosts.
///
/// One page for Portainer, Dockhand, Komodo and Arcane. What differs between
/// them is in their clients; here it is only the name and the accent.
///
/// The figures are of the host in view, which the lens names when there is more
/// than one. The Stack's card is where a connection is counted whole.
class ContainersOverviewScreen extends StatelessWidget {
  const ContainersOverviewScreen({
    super.key,
    required this.service,
    this.topPadding = ServiceOverviewPage.hostedTopPadding,
  });

  final ServiceKey service;
  final double topPadding;

  @override
  Widget build(BuildContext context) => ServiceOverviewPage(
    service: service,
    topPadding: topPadding,
    poller: containerPollingProvider(service),
    kpis: (ref) => ref
        .watch(containerReadingProvider(service))
        .whenDataKept(
          (reading) =>
              containerKpisOf(ContainerCensus.of([reading.snapshot], hosts: 1)),
        ),
    refresh: (ref) {
      for (final source in containerSourcesOf(service)) {
        ref.invalidate(source);
      }
    },
    sections: (ref) => [
      _NeedsYouSection(service: service),
      _StacksSection(service: service),
      ServiceOverviewPlaced.side(child: _HostsSection(service: service)),
    ],
  );
}

// ─── Needs you ──────────────────────────────────────────────────────────────

/// The containers with something wrong, each a door to its own page, where the
/// log is.
///
/// Nothing while there is none, and nothing while the read is on its way: an
/// empty section here would say that all is well before anybody looked.
class _NeedsYouSection extends ConsumerWidget {
  const _NeedsYouSection({required this.service});

  final ServiceKey service;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final faults =
        ref.watch(containerReadingProvider(service)).value?.snapshot.faults ??
        const <ManagedContainer>[];
    if (faults.isEmpty) return const SizedBox.shrink();
    final colorScheme = Theme.of(context).colorScheme;
    // The rest are in the tab, so the last row counts them and opens it.
    final hidden = faults.length - containerPreviewRows;
    const more = AttentionDoor.tab(ServiceTab.containers);

    return ServiceOverviewSection(
      service: service,
      title: 'Needs you',
      subtitle: faults.length == 1 ? '1 fault' : '${faults.length} faults',
      child: Column(
        children: [
          for (final container in faults.take(containerPreviewRows))
            _faultRow(context, container, colorScheme),
          if (hidden > 0)
            ServiceOverviewRow(
              spoken: '$hidden more faults',
              leading: _Dot(tone: StatusTone.warning, colorScheme: colorScheme),
              title: '$hidden more',
              detail: '',
              onTap: () => openAttentionDoor(context, service, more),
              doorHint: attentionDoorHint(service, more),
            ),
        ],
      ),
    );
  }

  Widget _faultRow(
    BuildContext context,
    ManagedContainer container,
    ColorScheme colorScheme,
  ) {
    final door = AttentionDoor.page(
      location: ServiceRoutes.managedContainer(service, container.name),
      hint: 'opens ${container.name}, with its log',
    );
    return ServiceOverviewRow(
      key: ValueKey(container.id),
      spoken: '${container.name}, ${container.summary}',
      leading: _Dot(tone: StatusTone.warning, colorScheme: colorScheme),
      title: container.name,
      detail: container.summary,
      onTap: () => openAttentionDoor(context, service, door),
      doorHint: attentionDoorHint(service, door),
    );
  }
}

// ─── Stacks ─────────────────────────────────────────────────────────────────

/// The stacks, those with a fault first and those that are down last, because
/// the section holds a few of them.
class _StacksSection extends ConsumerWidget {
  const _StacksSection({required this.service});

  final ServiceKey service;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reading = ref.watch(containerReadingProvider(service));
    final read = reading.value;
    final total = read?.snapshot.stacks.length ?? 0;
    final host = hostNameWhenSeveral(read);
    // The rail above has the figures. What is left to say is whose they are,
    // and how much of the list is not drawn.
    final subtitle = joinDisplayParts([
      if (host != null) 'on $host',
      if (total > containerPreviewRows) '$containerPreviewRows of $total',
    ]);

    return ServiceOverviewSection(
      service: service,
      title: 'Stacks',
      subtitle: subtitle.isEmpty ? null : subtitle,
      destination: ServiceTab.stacks,
      child: AsyncValueWidget<List<ManagedStack>>.section(
        value: reading.whenDataKept(
          (reading) => stacksPreview(reading.snapshot.stacks),
        ),
        service: service,
        consequence: 'its stacks are not shown',
        loadingLabel: 'Loading the stacks',
        onRetry: () {
          ref.invalidate(containerHostsProvider(service));
          ref.invalidate(containerReadingProvider(service));
        },
        skeleton: const ServiceOverviewRowsSkeleton(rows: 3),
        isEmpty: (stacks) => stacks.isEmpty,
        emptyBuilder: const ServiceOverviewEmpty(
          icon: Symbols.layers_clear_rounded,
          label: 'No stacks here yet',
        ),
        data: (stacks) => Column(
          children: [
            for (final stack in stacks)
              _StackRow(
                key: ValueKey(stack.id),
                service: service,
                hostId: read!.host!.id,
                stack: stack,
              ),
          ],
        ),
      ),
    );
  }
}

/// The stacks a preview draws: faults, then what is up, then what is down,
/// each by name as the list has them.
List<ManagedStack> stacksPreview(
  List<ManagedStack> stacks, {
  int limit = containerPreviewRows,
}) {
  int rank(ManagedStack stack) => switch (stack.tone) {
    StatusTone.warning || StatusTone.error => 0,
    StatusTone.success => 2,
    StatusTone.neutral => stack.upCount > 0 ? 3 : 4,
    _ => 1,
  };
  final byRank = <int, List<ManagedStack>>{};
  for (final stack in stacks) {
    byRank.putIfAbsent(rank(stack), () => []).add(stack);
  }
  return [for (var at = 0; at <= 4; at++) ...?byRank[at]].take(limit).toList();
}

class _StackRow extends ConsumerWidget {
  const _StackRow({
    super.key,
    required this.service,
    required this.hostId,
    required this.stack,
  });

  final ServiceKey service;
  final String hostId;
  final ManagedStack stack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final underway = watchCommandUnderWay(ref, service, hostId, stack.id);
    final detail = underway ?? stack.summary;
    final door = AttentionDoor.page(
      location: ServiceRoutes.containerStack(service, stack.id),
      hint: 'opens ${stack.name}',
    );
    // A stack that is down can be started from here, as Dockge's can: starting
    // adds, so it is one tap.
    final start =
        underway == null &&
        stack.condition == StackCondition.stopped &&
        stack.offeredVerbs.contains(StackVerb.start);
    return ServiceOverviewRow(
      spoken: '${stack.name}, $detail',
      leading: _Dot(
        tone: underway == null ? stack.tone : StatusTone.info,
        colorScheme: Theme.of(context).colorScheme,
      ),
      title: stack.name,
      detail: detail,
      onTap: () => openAttentionDoor(context, service, door),
      doorHint: attentionDoorHint(service, door),
      action: start
          ? ServiceOverviewRowAction(
              label: StackVerb.start.words.label,
              hint: 'starts ${stack.name}',
              onPressed: () => runStackCommand(
                context,
                ref,
                service: service,
                hostId: hostId,
                stack: stack,
                verb: StackVerb.start,
              ),
            )
          : null,
    );
  }
}

// ─── Hosts ──────────────────────────────────────────────────────────────────

/// The Docker hosts, from two on, with the one in view marked. The lens in the
/// app bar is where one is picked, so these rows are a readout.
class _HostsSection extends ConsumerWidget {
  const _HostsSection({required this.service});

  final ServiceKey service;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hosts = ref.watch(containerHostsProvider(service)).value ?? const [];
    if (hosts.length < 2) return const SizedBox.shrink();
    final shown = ref
        .watch(containerRoomHostProvider(service))
        .of(hosts, ref.watch(containerHostLensProvider(service)));
    final silent = hosts.where((host) => host.answering == false).length;
    return ServiceOverviewSection(
      service: service,
      title: 'Hosts',
      subtitle: joinDisplayParts([
        '${hosts.length} hosts',
        if (silent > 0) '$silent ${StateWord.didNotAnswer.inline}',
      ]),
      child: Column(
        children: [
          for (final host in hosts)
            _hostRow(context, host, inView: host.id == shown?.id),
        ],
      ),
    );
  }

  Widget _hostRow(
    BuildContext context,
    ContainerHost host, {
    required bool inView,
  }) {
    final detail = joinDisplayParts([
      // Dockhand's list does not say whether a host answers, so neither do we.
      switch (host.answering) {
        true => StateWord.answering.inline,
        false => StateWord.didNotAnswer.inline,
        null => null,
      },
      if (inView) 'in view',
    ]);
    return ServiceOverviewRow(
      key: ValueKey(host.id),
      spoken: [host.name, if (detail.isNotEmpty) detail].join(', '),
      leading: _Dot(
        tone: host.tone,
        colorScheme: Theme.of(context).colorScheme,
      ),
      title: host.name,
      detail: detail,
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.tone, required this.colorScheme});

  final StatusTone tone;
  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context) => Container(
    width: 8,
    height: 8,
    margin: const EdgeInsets.only(top: DesignTokens.sizeDotInset),
    decoration: BoxDecoration(
      color: statusToneColor(
        colorScheme,
        tone,
        surface: colorScheme.surfaceContainerLow,
      ),
      shape: BoxShape.circle,
    ),
  );
}
