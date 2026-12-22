import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/containers/data/container_manager_client.dart';
import 'package:cupola/features/containers/domain/container_words.dart';
import 'package:cupola/features/containers/domain/models/managed_container.dart';
import 'package:cupola/features/containers/presentation/container_actions.dart';
import 'package:cupola/features/containers/presentation/containers_provider.dart';
import 'package:cupola/features/containers/presentation/widgets/container_glyphs.dart';
import 'package:cupola/features/containers/presentation/widgets/container_page_parts.dart';
import 'package:cupola/features/containers/presentation/widgets/container_tiles.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// One container: how it stands, start, stop and restart, its log, its image
/// and its ports.
class ManagedContainerScreen extends StatelessWidget {
  const ManagedContainerScreen({
    super.key,
    required this.service,
    required this.containerName,
    this.inStacks = false,
  });

  final ServiceKey service;
  final String containerName;

  /// Whether it was opened from its stack's page, so its log opens there too.
  final bool inStacks;

  @override
  Widget build(BuildContext context) => ContainerRecordPage<ManagedContainer>(
    service: service,
    kind: 'container',
    find: (reading) => reading.snapshot.container(containerName),
    nameOf: (container) => container.name,
    updateOf: (container) => container.updateAvailable,
    summaryOf: (reading, container) => Consumer(
      builder: (context, ref, _) => ContainerStateLine(
        tone: container.tone,
        words: container.summary,
        underway: _underway(ref, reading, container),
      ),
    ),
    sections: (reading, container) => [
      _Commands(
        service: service,
        reading: reading,
        container: container,
        underway: _underway,
      ),
      _LogDoor(
        onTap: () => context.push(
          ServiceRoutes.managedContainerLog(
            service,
            container.name,
            inStacks: inStacks,
          ),
        ),
      ),
      const SizedBox(height: AppSpacing.gutter),
      const SectionHeader.flush(title: 'Container', showChevron: false),
      const SizedBox(height: AppSpacing.m),
      AppCard.surfaceOutlined(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ContainerInfoRow(
              label: 'Image',
              value: container.image,
              machine: true,
            ),
            ContainerInfoRow(
              label: 'Stack',
              value:
                  reading.snapshot.stackOf(container)?.name ??
                  'None, it runs on its own',
            ),
            if (container.composeService case final name?)
              ContainerInfoRow(label: 'Service', value: name),
            if (reading.hosts.length > 1)
              ContainerInfoRow(label: 'Host', value: reading.host?.name),
          ],
        ),
      ),
      const SizedBox(height: AppSpacing.gutter),
      const SectionHeader.flush(title: 'Ports', showChevron: false),
      const SizedBox(height: AppSpacing.m),
      if (container.ports.isEmpty)
        AppEmptyState.compact(
          icon: Symbols.lan_rounded,
          title: 'No ports',
          // Docker lists the ports of a running container only.
          message: container.isUp
              ? 'This container publishes no port.'
              : 'Docker lists them while the container is up.',
        )
      else
        _PortsCard(ports: container.ports),
    ],
  );

  /// Its own command, or the one its whole stack is going through.
  String? _underway(
    WidgetRef ref,
    ContainerReading reading,
    ManagedContainer container,
  ) {
    final hostId = reading.host!.id;
    final stack = reading.snapshot.stackOf(container);
    return watchCommandUnderWay(ref, service, hostId, container.id) ??
        (stack == null
            ? null
            : watchCommandUnderWay(ref, service, hostId, stack.id));
  }
}

class _Commands extends ConsumerWidget {
  const _Commands({
    required this.service,
    required this.reading,
    required this.container,
    required this.underway,
  });

  final ServiceKey service;
  final ContainerReading reading;
  final ManagedContainer container;
  final String? Function(WidgetRef, ContainerReading, ManagedContainer)
  underway;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offered = container.offeredVerbs;
    if (offered.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.gutter),
      child: ContainerCommandBar(
        waiting: underway(ref, reading, container) != null,
        commands: [
          for (final verb in offered)
            (
              label: verb.words.label,
              icon: containerVerbGlyph(verb),
              starts: verb == ContainerVerb.start,
              onPressed: () => runContainerCommand(
                context,
                ref,
                service: service,
                hostId: reading.host!.id,
                container: container,
                verb: verb,
              ),
            ),
        ],
      ),
    );
  }
}

/// The way to the log: what somebody opens a crashed container for, so it is
/// above the facts about it.
class _LogDoor extends StatelessWidget {
  const _LogDoor({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return AppCard.surfaceOutlined(
      onTap: onTap,
      semanticLabel: 'Log, the newest $kContainerLogLines lines',
      semanticHint: 'opens the log',
      excludeChildSemantics: true,
      child: Row(
        children: [
          Icon(
            Symbols.article_rounded,
            size: DesignTokens.sizeIcon,
            color: muted,
          ),
          const SizedBox(width: AppSpacing.l),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Log',
                  style: theme.textTheme.bodyMedium!.weight(FontWeight.w600),
                ),
                Text(
                  'The newest $kContainerLogLines lines',
                  style: theme.textTheme.bodySmall!.copyWith(color: muted),
                ),
              ],
            ),
          ),
          Icon(
            Symbols.chevron_right_rounded,
            size: DesignTokens.sizeIconXs,
            color: muted,
          ),
        ],
      ),
    );
  }
}

/// `8080 → 80 · TCP`, the host's side first, as Unraid's and TrueNAS's pages
/// draw a port. A port the container only exposes has no host side.
class _PortsCard extends StatelessWidget {
  const _PortsCard({required this.ports});

  final List<ContainerPort> ports;

  @override
  Widget build(BuildContext context) => AppCard.surfaceOutlined(
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.l,
      vertical: AppSpacing.xs,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, port) in ports.indexed) ...[
          if (index > 0) const Divider(height: 1),
          _portLine(context, port),
        ],
      ],
    ),
  );

  Widget _portLine(BuildContext context, ContainerPort port) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final inside = containerPortWord(port);
    return Semantics(
      label: port.hostPort == null
          ? '$inside, not published'
          : '${port.hostPort} on the host, $inside in the container',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.m),
        child: Row(
          children: [
            if (port.hostPort case final hostPort?) ...[
              Text('$hostPort', style: theme.textTheme.bodyMedium!.mono),
              const SizedBox(width: AppSpacing.m),
              Icon(
                Symbols.arrow_forward_rounded,
                size: DesignTokens.sizeIconXs,
                color: muted,
              ),
              const SizedBox(width: AppSpacing.m),
            ],
            Expanded(
              child: Text(
                port.hostPort == null ? '$inside, not published' : inside,
                style: theme.textTheme.labelSmall!.mono.copyWith(color: muted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
