import 'package:material_ui/material_ui.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/widgets/floating_bottom_nav_bar.dart';
import 'package:cupola/core/widgets/instance_questions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/service_theme.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/widgets/app_card.dart';
import 'package:cupola/core/widgets/app_empty_state.dart';
import 'package:cupola/core/widgets/pressable_scale.dart';
import 'package:cupola/core/widgets/selection_pills.dart';
import 'package:cupola/features/qbittorrent/domain/models/parse_utils.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/domain/models/virt_instance.dart';
import 'package:cupola/features/truenas/domain/truenas_version.dart';
import 'package:cupola/features/truenas/presentation/truenas_actions.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';
import 'package:cupola/features/truenas/presentation/virt/truenas_virt_actions.dart';
import 'package:cupola/features/truenas/presentation/virt/truenas_virt_providers.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_async_body.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_section_scaffold.dart';
import 'package:cupola/features/truenas/presentation/truenas_capability.dart';
import 'package:cupola/features/truenas/domain/truenas_capability.dart';
import 'package:cupola/features/services/presentation/service_tab_well.dart';

/// The two things Incus runs, and the only axis this section has.
enum TrueNasVirtKind {
  container('CONTAINER', 'Containers', 'container'),
  vm('VM', 'VMs', 'VM');

  const TrueNasVirtKind(this.wire, this.label, this.singular);

  /// The value `virt.instance.query` filters on, and the string the instance
  /// providers and the create flow are keyed by.
  final String wire;

  /// The pill's label.
  final String label;

  /// For sentences: "No containers yet", "Delete this VM".
  final String singular;

  static TrueNasVirtKind fromWire(String? raw) => raw?.toUpperCase() == 'VM'
      ? TrueNasVirtKind.vm
      : TrueNasVirtKind.container;
}

/// Virtualization: one door, two pills.
///
/// It used to be two doors. `Containers` and `Virtual Machines` were separate
/// rail rows, separate routes and two instances of this screen, which split one
/// question ("what is running on this NAS?") across two places and made the rail
/// ten rows where the design draws nine (decision 36). They are one section with
/// a `Containers | VMs` selector now.
///
/// The other half of decision 36: **Incus instances only**. This screen used to
/// also list legacy KVM VMs out of `vm.query` and route their lifecycle calls to
/// the `vm.*` RPCs. And, because those VMs do not need an Incus storage pool,
/// the VM door deliberately *bypassed* the readiness gate, so it was the one
/// place in the console that could show instances the rest of the section could
/// not act on. TrueNAS 25.04 is this client's minimum anyway (the JSON-RPC
/// transport it speaks arrived with it), so below that the section says so and
/// offers nothing rather than half-working.
class TrueNasVirtScreen extends ConsumerStatefulWidget {
  const TrueNasVirtScreen({super.key, required this.type});

  /// Which pill this screen opens on, so the two old paths still land where
  /// they used to point. Deep links keep working; the door is one.
  final String type;

  @override
  ConsumerState<TrueNasVirtScreen> createState() => _TrueNasVirtScreenState();
}

class _TrueNasVirtScreenState extends ConsumerState<TrueNasVirtScreen> {
  late TrueNasVirtKind _kind = TrueNasVirtKind.fromWire(widget.type);

  @override
  Widget build(BuildContext context) {
    final version = ref.watch(truenasVersionProvider);
    final global = ref.watch(truenasVirtGlobalProvider);
    // Under a tab root the views bar chooses the kind, and the router rebuilds
    // this screen with the new `type` on the same State: a hosted screen reads
    // `type` on every build, and draws no pills of its own. Unhosted, the pills
    // choose the kind as they always did.
    final hosted = TrueNasTabHost.maybeOf(context) != null;
    final kind = hosted ? TrueNasVirtKind.fromWire(widget.type) : _kind;

    return TrueNasSectionScaffold(
      title: 'Virtualization',
      capabilityAreas: {TrueNasCapabilityArea.virt.key},
      // Gated at the tap that opens the form, never after it is filled.
      floatingActionButton: trueNasGatedButton(
        ref: ref,
        area: TrueNasCapabilityArea.virt.key,
        verbPhrase: 'create instances',
        onTap: () => createInstanceFlow(context, ref, type: kind.wire),
        builder: (context, onPressed, annotate) => FloatingActionButton(
          onPressed: onPressed,
          tooltip: 'New ${kind.singular}',
          child: annotate(const Icon(Symbols.add_rounded)),
        ),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!hosted)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.m),
              child: SelectionPills<TrueNasVirtKind>(
                values: TrueNasVirtKind.values,
                selected: kind,
                labelBuilder: (kind) => kind.label,
                onSelected: (picked) => setState(() => _kind = picked),
              ),
            ),
          Expanded(
            child: TrueNasAsyncBody(
              value: global,
              onRetry: () {
                ref.invalidate(truenasVirtGlobalProvider);
                ref.invalidate(truenasVirtInstancesProvider(kind.wire));
              },
              data: (cfg) =>
                  _VirtPane(kind: kind, config: cfg, version: version),
            ),
          ),
        ],
      ),
    );
  }
}

/// What the section can show once `virt.global.config` has answered: the
/// version floor first, then the storage-pool gate, then the instances.
class _VirtPane extends ConsumerWidget {
  const _VirtPane({
    required this.kind,
    required this.config,
    required this.version,
  });

  final TrueNasVirtKind kind;
  final TrueNasVirtGlobalConfig config;
  final AsyncValue<TrueNasVersion?> version;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final parsed = version.asData?.value;
    // Fail open on an unparseable version string: the same rule
    // `TrueNasVersion.isVersionSupported` states, but never on a parsed one
    // that is genuinely older: `virt.*` does not exist before 25.04 and every
    // control on this page would throw "method not found".
    if (parsed != null && !parsed.isSupported) {
      return ListView(
        children: [
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.x3l),
            child: AppEmptyState(
              icon: Symbols.layers_clear_rounded,
              title: 'Virtualization needs SCALE $kTrueNasMinVersion',
              message:
                  'This server reports $parsed. Incus virtualization '
                  '(containers and VMs) arrived in $kTrueNasMinVersion, so '
                  'Cupola has nothing to show or start here.',
            ),
          ),
        ],
      );
    }

    if (!config.isReady) {
      return ListView(
        children: const [
          Padding(
            padding: EdgeInsets.only(top: AppSpacing.x3l),
            child: AppEmptyState(
              icon: Symbols.settings_suggest_rounded,
              title: 'Virtualization is not set up on this TrueNAS',
              message:
                  'Choose a storage pool for instances in the '
                  'TrueNAS web UI (Virtualization) to get started.',
            ),
          ),
        ],
      );
    }

    return _InstanceList(kind: kind);
  }
}

class _InstanceList extends ConsumerWidget {
  const _InstanceList({required this.kind});

  final TrueNasVirtKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final instances = ref.watch(truenasVirtInstancesProvider(kind.wire));

    return TrueNasAsyncBody(
      value: instances,
      onRetry: () => ref.invalidate(truenasVirtInstancesProvider(kind.wire)),
      data: (list) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          AppSpacing.gutter + ServiceTabWell.insetOf(context),
          AppSpacing.l,
          AppSpacing.gutter + ServiceTabWell.insetOf(context),
          FloatingNavBarMetrics.getScrollViewBottomPadding(context),
        ),
        children: [
          if (kind == TrueNasVirtKind.container)
            const Padding(
              padding: EdgeInsets.only(bottom: AppSpacing.m),
              child: _ExperimentalNote(),
            ),
          if (list.isEmpty)
            AppCard.surfaceOutlined(
              child: Text(
                'No ${kind.label.toLowerCase()} yet.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            )
          else
            for (final instance in list)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.m),
                child: _InstanceCard(instance: instance, kind: kind),
              ),
        ],
      ),
    );
  }
}

class _ExperimentalNote extends StatelessWidget {
  const _ExperimentalNote();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    // Amber, because "experimental" is TrueNAS warning about its own feature:
    // a fault it is pre-announcing. The tint is a container, so the ink walks
    // for contrast against the tint rather than against the page.
    final tone = statusToneColor(colorScheme, StatusTone.warning);
    final ink = statusToneColor(
      colorScheme,
      StatusTone.warning,
      surface: colorScheme.surface,
    );
    return Container(
      padding: const EdgeInsets.all(AppSpacing.l),
      decoration: ShapeDecoration(
        color: tone.withValues(alpha: 0.1),
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(AppSpacing.l),
          side: BorderSide(color: tone.withValues(alpha: 0.3)),
        ),
      ),
      child: Row(
        children: [
          Icon(
            Symbols.science_rounded,
            size: DesignTokens.sizeIconXs,
            color: ink,
          ),
          const SizedBox(width: AppSpacing.m),
          Expanded(
            child: Text(
              'LXC containers are experimental in TrueNAS SCALE.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

class _InstanceCard extends ConsumerWidget {
  const _InstanceCard({required this.instance, required this.kind});

  final TrueNasVirtInstance instance;
  final TrueNasVirtKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final route = kind == TrueNasVirtKind.vm
        ? ServiceRoutes.truenasVm(instance.id)
        : ServiceRoutes.truenasContainer(instance.id);
    final specs = <String>[
      if (instance.cpuCount != null) '${instance.cpuCount} vCPU',
      if (instance.memoryBytes != null) formatSize(instance.memoryBytes!),
      if (instance.image != null) instance.image!,
    ];

    return PressableScale(
      onTap: () => context.push(route),
      child: AppCard.surfaceOutlined(
        child: Row(
          children: [
            _StatusDot(running: instance.isRunning),
            const SizedBox(width: AppSpacing.l),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          instance.name,
                          style: theme.textTheme.titleSmall!.weight(
                            FontWeight.w600,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (instance.autostart) ...[
                        const SizedBox(width: AppSpacing.m),
                        const _AutostartBadge(),
                      ],
                    ],
                  ),
                  if (specs.isNotEmpty)
                    Text(
                      specs.join(dotSeparator),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            VirtLifecycleButton(instance: instance, type: kind.wire),
          ],
        ),
      ),
    );
  }
}

/// Small pill indicating the instance is set to auto-start on boot.
class _AutostartBadge extends StatelessWidget {
  const _AutostartBadge();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s,
        vertical: AppSpacing.x2s,
      ),
      decoration: ShapeDecoration(
        color: ServiceKey.truenas.accent.withValues(alpha: 0.12),
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(AppRadius.thumb),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Symbols.power_settings_new_rounded,
            size: DesignTokens.sizeIconXxs,
            color: ServiceTheme.onTint(
              ServiceKey.truenas.accent,
              surface: theme.colorScheme.surface,
              tintAlpha: 0.12,
            ),
          ),
          const SizedBox(width: AppSpacing.x2s),
          Text(
            'Autostart',
            style: theme.textTheme.labelSmall!
                .weight(FontWeight.w600)
                .copyWith(
                  color: ServiceTheme.onTint(
                    ServiceKey.truenas.accent,
                    surface: theme.colorScheme.surface,
                    tintAlpha: 0.12,
                  ),
                ),
          ),
        ],
      ),
    );
  }
}

class _StatusDot extends StatelessWidget {
  final bool running;
  const _StatusDot({required this.running});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        // A stopped instance is backlog, not a fault: nothing failed, somebody
        // stopped it (decision 15). Neutral, and only running is green.
        color: statusToneColor(
          colorScheme,
          running ? StatusTone.success : StatusTone.neutral,
        ),
      ),
    );
  }
}

/// Start/stop/restart control shared by list cards and the detail screen.
class VirtLifecycleButton extends ConsumerWidget {
  final TrueNasVirtInstance instance;
  final String type;
  const VirtLifecycleButton({
    super.key,
    required this.instance,
    required this.type,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.read(truenasVirtApiProvider);
    void invalidate() {
      ref.invalidate(truenasVirtInstancesProvider(type));
      ref.invalidate(truenasVirtInstanceProvider(instance.id));
    }

    if (instance.isRunning) {
      return PopupMenuButton<String>(
        icon: const Icon(
          Symbols.more_vert_rounded,
          size: DesignTokens.sizeIcon,
        ),
        tooltip: 'Actions for ${instance.name}',
        onSelected: (value) async {
          if (!trueNasWriteAllowed(
            context,
            ref,
            area: TrueNasCapabilityArea.virt.key,
            verbPhrase: 'stop or restart instances',
          )) {
            return;
          }
          final restart = value == 'restart';
          final confirmed = await confirmInstanceStopOrRestart(
            context,
            name: instance.name,
            restart: restart,
          );
          if (!confirmed || !context.mounted) return;
          await runTrueNasAction(
            context,
            ref,
            action: () => value == 'restart'
                ? api.restart(instance.id)
                : api.stop(instance.id),
            successMessage: value == 'restart' ? 'Restarting' : 'Stopping',
            failureMessage: value == 'restart'
                ? 'Could not restart ${instance.name}'
                : 'Could not stop ${instance.name}',
          ).then((_) => invalidate());
        },
        // Never `enabled: false`: a disabled item drops off the screen
        // reader's path, taking the explanation with it.
        itemBuilder: (context) => [
          PopupMenuItem(
            value: 'stop',
            child: trueNasGatedMenuLabel(
              ref: ref,
              area: TrueNasCapabilityArea.virt.key,
              text: 'Stop',
            ),
          ),
          PopupMenuItem(
            value: 'restart',
            child: trueNasGatedMenuLabel(
              ref: ref,
              area: TrueNasCapabilityArea.virt.key,
              text: 'Restart',
            ),
          ),
        ],
      );
    }
    return trueNasGatedIcon(
      ref: ref,
      area: TrueNasCapabilityArea.virt.key,
      verbPhrase: 'start instances',
      icon: const Icon(
        Symbols.play_arrow_rounded,
        fill: 1,
        size: DesignTokens.sizeIcon,
      ),
      color: statusToneColor(Theme.of(context).colorScheme, StatusTone.success),
      tooltip: 'Start ${instance.name}',
      onTap: () => runTrueNasAction(
        context,
        ref,
        action: () => api.start(instance.id),
        successMessage: 'Starting ${instance.name}',
        failureMessage: 'Could not start',
      ).then((_) => invalidate()),
    );
  }
}
