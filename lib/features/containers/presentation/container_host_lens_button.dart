import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/features/containers/domain/models/container_host.dart';
import 'package:cupola/features/containers/presentation/containers_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// Which of the manager's Docker hosts the room shows, in the app bar: the
/// lens Dockge has for its agents (decision 41), for the four managers.
///
/// Drawn from two hosts on. Most installs have one, and a picker with one
/// choice asks a question that has no answer to give.
class ContainerHostLensButton extends ConsumerWidget {
  const ContainerHostLensButton({super.key, required this.service});

  final ServiceKey service;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The band is drawn over a manager that was never set up too, and its
    // client throws there.
    final configured = ref.watch(
      currentSettingsProvider.select(
        (settings) => settings.isServiceConfigured(service),
      ),
    );
    if (!configured) return const SizedBox.shrink();

    final hosts = ref.watch(containerHostsProvider(service)).value ?? const [];
    final selected = ref
        .watch(containerRoomHostProvider(service))
        .of(hosts, ref.watch(containerHostLensProvider(service)));
    if (hosts.length < 2 || selected == null) return const SizedBox.shrink();

    final colorScheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: 'Docker host: ${selected.name}',
      hint: 'Choose which Docker host to show',
      child: PopupMenuButton<String>(
        tooltip: 'Docker host',
        onSelected: ref
            .read(containerHostLensProvider(service).notifier)
            .select,
        itemBuilder: (context) => [
          for (final host in hosts)
            PopupMenuItem<String>(
              value: host.id,
              child: Row(
                children: [
                  _StatusDot(host: host),
                  const SizedBox(width: AppSpacing.m),
                  Expanded(child: Text(host.name)),
                  if (host.id == selected.id)
                    Icon(
                      Symbols.check_rounded,
                      size: DesignTokens.sizeIcon,
                      color: colorScheme.onSurfaceVariant,
                    ),
                ],
              ),
            ),
        ],
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: AppSpacing.m),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.m,
            vertical: AppSpacing.xs,
          ),
          decoration: ShapeDecoration(
            color: service.accent.withValues(alpha: 0.14),
            shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(AppRadius.control),
              side: BorderSide(color: service.accent.withValues(alpha: 0.34)),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _StatusDot(host: selected),
              const SizedBox(width: AppSpacing.s),
              // A host's name is as long as somebody made it, and the band has
              // the service's name to show as well.
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 112),
                child: Text(
                  selected.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.chrome(
                    context,
                    size: 12,
                    weight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.x2s),
              Text(
                '×${hosts.length}',
                style: AppTheme.chrome(
                  context,
                  size: 11,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              Icon(
                Symbols.expand_more_rounded,
                size: DesignTokens.sizeIconXxs,
                color: colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusDot extends StatelessWidget {
  const _StatusDot({required this.host});

  final ContainerHost host;

  @override
  Widget build(BuildContext context) => Container(
    width: 7,
    height: 7,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: statusToneColor(Theme.of(context).colorScheme, host.tone),
    ),
  );
}
