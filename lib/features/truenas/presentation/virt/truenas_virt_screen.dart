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
import 'package:cupola/core/capability/connection_capability.dart';
import 'package:cupola/core/service_theme.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/widgets/app_card.dart';
import 'package:cupola/core/widgets/app_empty_state.dart';
import 'package:cupola/core/widgets/inline_error_retry.dart';
import 'package:cupola/core/widgets/pressable_scale.dart';
import 'package:cupola/core/widgets/selection_pills.dart';
import 'package:cupola/features/qbittorrent/domain/models/parse_utils.dart';
import 'package:cupola/features/settings/domain/connection_presentation.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/domain/models/virt_instance.dart';
import 'package:cupola/features/truenas/domain/truenas_version.dart';
import 'package:cupola/features/truenas/domain/truenas_words.dart';
import 'package:cupola/features/truenas/presentation/truenas_actions.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';
import 'package:cupola/features/truenas/presentation/virt/truenas_virt_actions.dart';
import 'package:cupola/features/truenas/presentation/virt/truenas_virt_providers.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_async_body.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_section_scaffold.dart';
import 'package:cupola/features/truenas/presentation/truenas_capability.dart';
import 'package:cupola/features/truenas/domain/truenas_capability.dart';
import 'package:cupola/features/services/presentation/service_tab_well.dart';

/// The two things TrueNAS runs, and the only axis this section has.
enum TrueNasVirtKind {
  container('CONTAINER', 'Containers', 'container', 'containers'),
  vm('VM', 'VMs', 'VM', 'VMs');

  const TrueNasVirtKind(this.wire, this.label, this.singular, this.plural);

  /// The type Incus gives its instances, and the string the instance providers
  /// and the create flow are keyed by.
  final String wire;

  /// The pill's label.
  final String label;

  /// For sentences: "New container", "No VMs yet".
  final String singular;
  final String plural;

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
/// Decision 36 also kept the section to Incus, on the premise that Incus was
/// what 25.04 had. It was, until 25.04.2 brought the classic VMs back and made
/// them the only ones TrueNAS creates; 27 drops Incus altogether. So a page
/// shows what each subsystem the server has answers (`TrueNasVirtSource`), and
/// the Incus storage pool gates only what needs it: Incus's own instances.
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
    // Under a tab root the views bar chooses the kind, and the router rebuilds
    // this screen with the new `type` on the same State: a hosted screen reads
    // `type` on every build, and draws no pills of its own. Unhosted, the pills
    // choose the kind as they always did.
    final hosted = TrueNasTabHost.maybeOf(context) != null;
    final kind = hosted ? TrueNasVirtKind.fromWire(widget.type) : _kind;
    final creates = _creates(kind, version.asData?.value);
    final areas = _areas(kind, creates: creates);

    return TrueNasSectionScaffold(
      title: 'Virtualization',
      capabilityAreas: areas.isEmpty ? null : areas,
      // Gated at the tap that opens the form, never after it is filled.
      floatingActionButton: !creates
          ? null
          : trueNasGatedButton(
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
            child: _VirtPane(kind: kind, creates: creates, version: version),
          ),
        ],
      ),
    );
  }

  /// Whether this server makes the [kind] from Cupola's form, which is an
  /// Incus one. Incus makes VMs only before 25.04.2, so the button is there
  /// for a server known to be older and for no other: from there on it could
  /// only be refused. It makes containers for as long as there is an Incus.
  bool _creates(TrueNasVirtKind kind, TrueNasVersion? version) =>
      switch (kind) {
        TrueNasVirtKind.container => !_incusIsGone(ref),
        TrueNasVirtKind.vm =>
          version != null && version < const TrueNasVersion(25, 4, 2),
      };

  /// What this page writes, for its banner: the areas of the instances it
  /// draws, and Incus's while it can make one.
  Set<String> _areas(TrueNasVirtKind kind, {required bool creates}) {
    if (kind == TrueNasVirtKind.container) {
      return {
        creates
            ? TrueNasCapabilityArea.virt.key
            : TrueNasCapabilityArea.container.key,
      };
    }
    final listing = ref.watch(truenasVirtInstancesProvider(kind.wire)).value;
    return {
      if (creates) TrueNasCapabilityArea.virt.key,
      for (final instance in listing?.instances ?? const <Never>[])
        instance.source.area.key,
    };
  }
}

/// Whether the server answered that it has no Incus (27 and later).
bool _incusIsGone(WidgetRef ref) {
  final global = ref.watch(truenasVirtGlobalProvider);
  return global.hasValue && global.value == null;
}

/// What the section can show: the version floor first, then the instances, with
/// Incus's storage pool asked about only where Incus is what would hold them.
class _VirtPane extends ConsumerWidget {
  const _VirtPane({
    required this.kind,
    required this.creates,
    required this.version,
  });

  final TrueNasVirtKind kind;
  final bool creates;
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

    if (kind == TrueNasVirtKind.container) {
      return _incusIsGone(ref)
          ? _InstancePage(kind: kind, creates: creates)
          : _IncusGate(
              kind: kind,
              child: _InstancePage(kind: kind, creates: creates),
            );
    }
    return _InstancePage(kind: kind, creates: creates);
  }
}

/// Holds [child] back until Incus has a storage pool, and says so while it has
/// none.
class _IncusGate extends ConsumerWidget {
  const _IncusGate({required this.kind, required this.child});

  final TrueNasVirtKind kind;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return TrueNasAsyncBody(
      value: ref.watch(truenasVirtGlobalProvider),
      onRetry: () {
        ref.invalidate(truenasVirtGlobalProvider);
        ref.invalidate(truenasVirtInstancesProvider(kind.wire));
      },
      data: (config) => config == null || config.isReady
          ? child
          : ListView(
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
            ),
    );
  }
}

/// The instances of a kind, once read.
class _InstancePage extends ConsumerWidget {
  const _InstancePage({required this.kind, required this.creates});

  final TrueNasVirtKind kind;
  final bool creates;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return TrueNasAsyncBody(
      value: ref.watch(truenasVirtInstancesProvider(kind.wire)),
      onRetry: () => ref.invalidate(truenasVirtInstancesProvider(kind.wire)),
      data: (listing) {
        final list = _InstanceList(
          kind: kind,
          listing: listing,
          creates: creates,
        );
        // No VM, on a server where only Incus could hold one: whether it has
        // a pool to hold it in is then the first thing to say.
        final onlyIncus =
            kind == TrueNasVirtKind.vm &&
            listing.instances.isEmpty &&
            !listing.sources.contains(TrueNasVirtSource.vm);
        return onlyIncus ? _IncusGate(kind: kind, child: list) : list;
      },
    );
  }
}

class _InstanceList extends ConsumerWidget {
  const _InstanceList({
    required this.kind,
    required this.listing,
    required this.creates,
  });

  final TrueNasVirtKind kind;
  final TrueNasVirtListing listing;
  final bool creates;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = listing.instances;
    final noun = kind.plural;
    // Two subsystems on one page: the Incus ones say so, since TrueNAS keeps
    // them on another page of its own and no longer starts them at boot.
    final mixed = {for (final instance in list) instance.source}.length > 1;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        AppSpacing.gutter + ServiceTabWell.insetOf(context),
        AppSpacing.l,
        AppSpacing.gutter + ServiceTabWell.insetOf(context),
        FloatingNavBarMetrics.getScrollViewBottomPadding(context),
      ),
      children: [
        // TrueNAS's own word for Incus containers. From 27 they are another
        // subsystem, and fully supported.
        if (kind == TrueNasVirtKind.container &&
            listing.sources.contains(TrueNasVirtSource.incus))
          const Padding(
            padding: EdgeInsets.only(bottom: AppSpacing.m),
            child: _ExperimentalNote(),
          ),
        for (final error in listing.missed.values)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.m),
            child: InlineErrorRetry.flush(
              message: sectionFailureMessage(
                ServiceKey.truenas,
                error,
                consequence: 'some $noun are not shown',
              ),
              error: error,
              service: ServiceKey.truenas,
              instanceId: capabilityConnectionId(ref, ServiceKey.truenas),
              onRetry: () =>
                  ref.invalidate(truenasVirtInstancesProvider(kind.wire)),
            ),
          ),
        if (list.isEmpty && !listing.isPartial)
          AppCard.surfaceOutlined(
            child: Text(
              creates
                  ? 'No $noun yet.'
                  : 'No $noun yet. New ones are made in the TrueNAS web UI.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          )
        else
          for (final instance in list)
            Padding(
              key: ValueKey(instance.id),
              padding: const EdgeInsets.only(bottom: AppSpacing.m),
              child: _InstanceCard(
                instance: instance,
                kind: kind,
                namesIncus: mixed,
              ),
            ),
      ],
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
  const _InstanceCard({
    required this.instance,
    required this.kind,
    this.namesIncus = false,
  });

  final TrueNasVirtInstance instance;
  final TrueNasVirtKind kind;

  /// Whether an Incus instance says it is one.
  final bool namesIncus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final route = kind == TrueNasVirtKind.vm
        ? ServiceRoutes.truenasVm(instance.id)
        : ServiceRoutes.truenasContainer(instance.id);
    final incus = instance.isIncus;
    final doing = trueNasVirtDoingOf(ref, instance);
    final specs = <String>[
      // The dot says running or not. Anything else needs its word.
      if (doing != null)
        doing.label
      else if (!incus && (instance.isSuspended || instance.isUnread))
        instanceStatusWord(instance.status).label,
      if (instance.cpuCount != null) '${instance.cpuCount} vCPU',
      if (instance.memoryBytes != null) formatSize(instance.memoryBytes!),
      if (instance.image != null) instance.image!,
      if (incus && namesIncus) 'Incus',
    ];

    return PressableScale(
      onTap: () => context.push(route),
      child: AppCard.surfaceOutlined(
        child: Row(
          children: [
            _StatusDot(running: instance.isRunning, waiting: doing != null),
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

  /// On its way to another state.
  final bool waiting;
  const _StatusDot({required this.running, this.waiting = false});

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
          waiting
              ? StatusTone.info
              : running
              ? StatusTone.success
              : StatusTone.neutral,
        ),
      ),
    );
  }
}

/// The command under way on [instance], if any.
TrueNasVirtDoing? trueNasVirtDoingOf(
  WidgetRef ref,
  TrueNasVirtInstance instance,
) {
  final key = (capabilityConnectionId(ref, ServiceKey.truenas), instance.id);
  return ref.watch(truenasVirtDoingProvider.select((doing) => doing[key]));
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
    final area = instance.source.area.key;
    final noun = switch (instance.source) {
      TrueNasVirtSource.incus => 'instances',
      TrueNasVirtSource.vm => 'VMs',
      TrueNasVirtSource.container => 'containers',
    };

    if (trueNasVirtDoingOf(ref, instance) case final doing?) {
      return SizedBox.square(
        dimension: kMinInteractiveDimension,
        child: Center(
          child: SizedBox.square(
            dimension: DesignTokens.sizeIconS,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              semanticsLabel: '${doing.label} ${instance.name}',
            ),
          ),
        ),
      );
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
            area: area,
            verbPhrase: 'stop or restart $noun',
          )) {
            return;
          }
          final restart = value == 'restart';
          final confirmed = await confirmInstanceStopOrRestart(
            context,
            name: instance.name,
            restart: restart,
            turnsOff: instance.source != TrueNasVirtSource.incus,
          );
          if (!confirmed || !context.mounted) return;
          final api = ref.read(truenasVirtApiProvider);
          await _command(
            context,
            ref,
            restart ? TrueNasVirtDoing.restarting : TrueNasVirtDoing.stopping,
            action: () =>
                restart ? api.restart(instance.id) : api.stop(instance.id),
            asked: restart ? 'Restarting' : 'Stopping',
            done: restart ? 'Restarted' : 'Stopped',
            failure: restart
                ? 'Could not restart ${instance.name}'
                : 'Could not stop ${instance.name}',
          );
        },
        // Never `enabled: false`: a disabled item drops off the screen
        // reader's path, taking the explanation with it.
        itemBuilder: (context) => [
          PopupMenuItem(
            value: 'stop',
            child: trueNasGatedMenuLabel(ref: ref, area: area, text: 'Stop'),
          ),
          PopupMenuItem(
            value: 'restart',
            child: trueNasGatedMenuLabel(ref: ref, area: area, text: 'Restart'),
          ),
        ],
      );
    }

    // A suspended container has no method that wakes it, and one that would
    // only be refused is not offered. A suspended VM has one, not `start`.
    final wakes = instance.isSuspended && !instance.isIncus;
    if (wakes && instance.source == TrueNasVirtSource.container) {
      return const SizedBox.shrink();
    }
    final verb = wakes ? 'Resume' : 'Start';
    return trueNasGatedIcon(
      ref: ref,
      area: area,
      verbPhrase: 'start $noun',
      icon: const Icon(
        Symbols.play_arrow_rounded,
        fill: 1,
        size: DesignTokens.sizeIcon,
      ),
      color: statusToneColor(Theme.of(context).colorScheme, StatusTone.success),
      tooltip: '$verb ${instance.name}',
      onTap: () {
        final api = ref.read(truenasVirtApiProvider);
        _command(
          context,
          ref,
          TrueNasVirtDoing.starting,
          action: () =>
              wakes ? api.resume(instance.id) : api.start(instance.id),
          asked: 'Starting ${instance.name}',
          done: 'Started',
          failure: instance.isIncus
              ? 'Could not start'
              : 'Could not ${verb.toLowerCase()} ${instance.name}',
        );
      },
    );
  }

  /// Runs one command and reads the instance again, whatever came of it. Both
  /// are part of the command, so that a `Retry` does them too.
  ///
  /// Outside Incus the answer comes when the guest has done it, so the wait is
  /// drawn ([truenasVirtDoingProvider]) and the outcome is said as [done].
  /// Incus keeps the words it always had, in the present tense ([asked]).
  Future<void> _command(
    BuildContext context,
    WidgetRef ref,
    TrueNasVirtDoing doing, {
    required Future<void> Function() action,
    required String asked,
    required String done,
    required String failure,
  }) async {
    // Taken now: the wait can outlive the page, and `ref` does not.
    final container = ProviderScope.containerOf(context, listen: false);
    final connectionId = readTrueNasConnectionId(ref);
    final underWay = container.read(truenasVirtDoingProvider.notifier);
    await runTrueNasAction(
      context,
      ref,
      action: () async {
        if (!instance.isIncus) underWay.begin(connectionId, instance.id, doing);
        try {
          await action();
        } finally {
          if (!instance.isIncus) underWay.end(connectionId, instance.id);
          container.invalidate(truenasVirtInstancesProvider(type));
          container.invalidate(truenasVirtInstanceProvider(instance.id));
        }
      },
      successMessage: instance.isIncus ? asked : '$done ${instance.name}',
      failureMessage: failure,
      connectionId: connectionId,
    );
  }
}
