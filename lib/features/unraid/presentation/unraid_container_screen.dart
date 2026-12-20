import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_animation.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/capability/connection_capability.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/page_title.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/connection_presentation.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/unraid/domain/models/unraid_models.dart';
import 'package:cupola/features/unraid/domain/unraid_container_words.dart';
import 'package:cupola/features/unraid/presentation/unraid_actions.dart';
import 'package:cupola/features/unraid/presentation/unraid_capability.dart';
import 'package:cupola/features/unraid/presentation/unraid_provider.dart';
import 'package:cupola/features/unraid/presentation/widgets/unraid_info_row.dart';

/// One container, opened from its row: the image, the ports it publishes, the
/// space it takes, and the start or stop the row already offers.
///
/// Drawn like TrueNAS's container section, with the same two verbs and the
/// same `Update` badge. **No update action** is offered: `updateContainer`
/// exists from API 4.37.11 only, and a document asking for it is rejected whole
/// by a 7.2 server. **No mounts**: the SDL types them `[JSON!]` without a
/// shape and no capture here proves one, so there is nothing this app can read
/// out of them.
///
/// It resolves from the id alone: the container list is read here and the id
/// picks one, so a deep link draws the same page as a tap on the row.
class UnraidContainerScreen extends ConsumerWidget {
  const UnraidContainerScreen({super.key, required this.containerId});

  final String containerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isConfigured = ref
        .watch(currentSettingsProvider)
        .isServiceConfigured(ServiceKey.unraid);
    final containers = ref.watch(unraidDockerProvider);
    final container = containers.value
        ?.where((container) => container.id == containerId)
        .firstOrNull;

    return AmbientScaffold(
      accent: ServiceKey.unraid.accent,
      appBar: GlassAppBar.inPage(
        pageTitle: container?.name ?? 'Container',
        // The badge the row wears, in the bar's action slot: the page's name
        // is in the page, so it is not printed a second time beside the verb.
        actions: [
          if (container?.isUpdateAvailable ?? false)
            const Padding(
              padding: EdgeInsets.only(right: AppSpacing.gutter),
              child: UpdateBadge(),
            ),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: isConfigured
            ? _ContainerBody(
                containerId: containerId,
                container: container,
                containers: containers,
              )
            : NotConfiguredPlaceholder.forService(ServiceKey.unraid),
      ),
    );
  }
}

class _ContainerBody extends ConsumerWidget {
  const _ContainerBody({
    required this.containerId,
    required this.container,
    required this.containers,
  });

  final String containerId;
  final UnraidDockerContainer? container;
  final AsyncValue<List<UnraidDockerContainer>> containers;

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(unraidDockerProvider);
    await Future<void>.delayed(AppAnimation.durationMd);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loaded = container;
    final connectionId = capabilityConnectionId(ref, ServiceKey.unraid);

    return RefreshIndicator(
      onRefresh: () => _refresh(ref),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          AppSpacing.gutter,
          AppSpacing.l,
          AppSpacing.gutter,
          FloatingNavBarMetrics.getScrollViewBottomPadding(context),
        ),
        children: [
          PageTitle.flush(loaded?.name ?? 'Container'),
          if (containers.hasError)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.l),
              child: InlineErrorRetry(
                message: sectionFailureMessage(
                  ServiceKey.unraid,
                  containers.error!,
                  consequence: 'the container is not shown',
                ),
                error: containers.error!,
                service: ServiceKey.unraid,
                onRetry: () => ref.invalidate(unraidDockerProvider),
              ),
            ),
          if (loaded == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.x2l),
              child: Text(
                containers.isLoading
                    ? 'Reading the container'
                    : 'This container is not on the server.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            )
          else ...[
            _Header(container: loaded, connectionId: connectionId),
            if (unraidContainerOfferedAction(loaded) != null)
              const SizedBox(height: AppSpacing.gutter),
            const SectionHeader.flush(title: 'Container', showChevron: false),
            const SizedBox(height: AppSpacing.m),
            AppCard.surfaceOutlined(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  UnraidInfoRow(label: 'State', value: loaded.summary),
                  UnraidInfoRow(
                    label: 'Image',
                    value: loaded.image.isEmpty ? null : loaded.image,
                    machine: true,
                  ),
                  UnraidInfoRow(
                    label: 'Size',
                    value: unraidContainerSizeWord(loaded.sizeBytes),
                  ),
                  UnraidInfoRow(
                    label: 'Auto start',
                    value: loaded.autoStart ? 'Yes' : 'No',
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.gutter),
            const SectionHeader.flush(title: 'Ports', showChevron: false),
            const SizedBox(height: AppSpacing.m),
            if (loaded.ports.isEmpty)
              const AppEmptyState(
                icon: Symbols.lan_rounded,
                title: 'No published ports',
                message: 'This container publishes no port of its own.',
              )
            else
              _PortsCard(ports: loaded.ports),
          ],
        ],
      ),
    );
  }
}

/// The one verb the container offers: start it, or stop it. A paused
/// container offers none: the floor API has no unpause.
class _Header extends ConsumerWidget {
  const _Header({required this.container, required this.connectionId});

  final UnraidDockerContainer container;
  final String connectionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final action = unraidContainerOfferedAction(container);
    if (action == null) return const SizedBox.shrink();
    final starting = action == UnraidDockerAction.start;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CapabilityGatedAction.builder(
          service: ServiceKey.unraid,
          connectionId: connectionId,
          resource: UnraidResource.docker.name,
          hint: unraidDockerCopy.hint,
          blockedMessage: 'This Unraid key can\'t start or stop containers.',
          onTap: () => runUnraidContainerAction(
            context,
            ref,
            container: container,
            action: action,
            connectionId: connectionId,
          ),
          builder: (context, onPressed, annotate) => OutlinedButton.icon(
            onPressed: onPressed,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(44, 44),
              visualDensity: VisualDensity.standard,
            ),
            icon: Icon(
              starting ? Symbols.play_arrow_rounded : Symbols.stop_rounded,
              size: DesignTokens.sizeIcon,
              color: starting
                  ? statusToneColor(theme.colorScheme, StatusTone.success)
                  : null,
            ),
            label: annotate(Text(starting ? 'Start' : 'Stop')),
          ),
        ),
      ],
    );
  }
}

/// `host → container · protocol`, the host side first, as TrueNAS's container
/// page draws a port. Port numbers are machine strings, so they take the mono
/// face, never tabular figures.
class _PortsCard extends StatelessWidget {
  const _PortsCard({required this.ports});

  final List<UnraidContainerPort> ports;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return AppCard.surfaceOutlined(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.l,
        vertical: AppSpacing.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < ports.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            MergeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.m),
                child: _PortLine(port: ports[i], muted: muted),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// One published port: `8080 → 80 · TCP`, each side dropped when Unraid did
/// not send it.
class _PortLine extends StatelessWidget {
  const _PortLine({required this.port, required this.muted});

  final UnraidContainerPort port;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final host = unraidPortHostWord(port);
    final container = unraidPortContainerWord(port);
    final small = theme.textTheme.labelSmall!.mono.copyWith(color: muted);
    return Row(
      children: [
        if (host != null) Text(host, style: theme.textTheme.bodyMedium!.mono),
        if (host != null && container != null) ...[
          const SizedBox(width: AppSpacing.m),
          Icon(
            Symbols.arrow_forward_rounded,
            size: DesignTokens.sizeIconXs,
            color: muted,
          ),
          const SizedBox(width: AppSpacing.m),
        ],
        if (container != null)
          Expanded(child: Text(container, style: small))
        else if (host == null)
          Expanded(child: Text('—', style: small)),
      ],
    );
  }
}
