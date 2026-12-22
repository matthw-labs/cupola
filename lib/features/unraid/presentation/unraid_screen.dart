import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_animation.dart';
import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/capability/capability_copy.dart';
import 'package:cupola/core/capability/connection_capability.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/lifecycle/page_activity.dart';
import 'package:cupola/core/network/write_outcome.dart';
import 'package:cupola/core/service_theme.dart';
import 'package:cupola/core/status/silence_age.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/percent_format.dart';
import 'package:cupola/core/utils/service_action.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/services/presentation/service_kpi_provider.dart';
import 'package:cupola/features/services/presentation/service_tab_well.dart';
import 'package:cupola/features/services/presentation/services_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/connection_presentation.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/unraid/domain/models/unraid_models.dart';
import 'package:cupola/features/unraid/domain/unraid_alerts.dart';
import 'package:cupola/features/unraid/domain/unraid_array_words.dart';
import 'package:cupola/features/unraid/domain/unraid_view.dart';
import 'package:cupola/features/unraid/presentation/unraid_actions.dart';
import 'package:cupola/features/unraid/presentation/unraid_capability.dart';
import 'package:cupola/features/unraid/presentation/unraid_provider.dart';

/// Which tab of Unraid this page is: Storage (its Array and Shares views),
/// Docker, the virtual machines, or the notifications.
///
/// Public since the tab model: each is an entry on Unraid's own bar now, so the
/// choice is made by the router rather than by scrolling past one section to
/// reach the other.
enum UnraidSection { storage, docker, vms, notifications }

/// One tab of Unraid: the array and its shares, the Docker containers, the
/// virtual machines, or the notifications.
///
/// **It used to be one page**, every section under the other at
/// `/dashboard/unraid`. Unraid's bar draws them as separate destinations, so
/// the page split; each tab asks only for the document it draws.
///
/// Named constructors rather than a `section:` argument or a boolean, following
/// `lib/core/widgets/AGENTS.md`: a call site says which tab it wants in the
/// constructor name, and there is no third value to handle.
///
/// The readouts are **not** here. `ServiceKpiPeek` sat on the single page
/// because the single page was the service; under the tab model the Overview is
/// the tab that carries the identity block and the readouts, and repeating them
/// on a section tab would be the same four figures twice in one scroll.
///
/// **Three pages write, and Storage and System read.** The contract this app is
/// written against (`test/fixtures/unraid/schema_v4.25.3.graphql` and
/// `schema_v4.37.11.graphql`) declares the mutations under each: VMs (`vm {
/// start stop pause resume forceStop reboot }`), containers (`docker { start
/// stop }`), the parity check (`parityCheck { start pause resume cancel }`) and
/// notifications (`archiveNotification`, `archiveAll`). Each tab's writes are
/// gated on the key's scope for that resource (`unraid_capability.dart`), as
/// the VMs tab always was. Container **restart**, **update** and **remove** are
/// not offered: they exist from 4.37.11 only, and a document asking for one is
/// rejected whole by a 7.2 server. Shares, services and `vars` have no mutation
/// in either capture, so those pages say so instead of drawing a control the
/// server would refuse.
///
/// No tab root prints its own heading. The tab bar names the place, as it does
/// on TrueNAS, and "Containers" under **Docker** was the same word twice.
class UnraidScreen extends ConsumerWidget {
  /// The Storage tab, on one of its two views: the array's slots (Array, the
  /// tab's own root) or the user shares (`?view=shares`).
  const UnraidScreen.storage({
    super.key,
    this.view = UnraidView.array,
    this.topPadding = 0,
  }) : section = UnraidSection.storage;

  /// The Docker tab.
  const UnraidScreen.docker({super.key, this.topPadding = 0})
    : section = UnraidSection.docker,
      view = null;

  const UnraidScreen.vms({super.key, this.topPadding = 0})
    : section = UnraidSection.vms,
      view = null;

  const UnraidScreen.notifications({super.key, this.topPadding = 0})
    : section = UnraidSection.notifications,
      view = null;

  final UnraidSection section;

  /// The Storage view this page shows, or null for a tab with no views.
  final UnraidView? view;

  /// Room those two glass bands take above this page, since they float over it
  /// rather than pushing it down.
  final double topPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(currentSettingsProvider);
    // Checked **before** any provider is read, not after: `unraidClientProvider`
    // throws when Unraid is not configured, and a `FutureProvider` that throws
    // is a failed provider: it schedules a retry with backoff for a condition
    // no waiting changes, and surfaces in tests as a pending timer.
    final isConfigured = settings.isServiceConfigured(ServiceKey.unraid);

    return AmbientScaffold(
      accent: ServiceKey.unraid.accent,
      // The inset is consumed here with or without an app bar: with one the
      // `Scaffold` has already taken it off the body, and without one (the tab
      // shell) the band above consumes it and the tab bar sits an inset lower
      // than `topPadding` says.
      body: SafeArea(
        bottom: false,
        // The shared placeholder, not a private copy: four dashboards had each
        // grown their own "this service isn't set up" card, which is the state
        // `NotConfiguredPlaceholder` exists to unify.
        child: isConfigured
            // Keyed by section so the five cannot share one list state:
            // each is a separate branch of the service shell and keeps its own
            // scroll offset.
            ? _UnraidSection(
                key: ValueKey((section, view)),
                section: section,
                view: view,
                topPadding: topPadding,
              )
            : NotConfiguredPlaceholder.forService(ServiceKey.unraid),
      ),
    );
  }
}

class _UnraidSection extends ConsumerWidget {
  const _UnraidSection({
    super.key,
    required this.section,
    required this.view,
    required this.topPadding,
  });

  final UnraidSection section;
  final UnraidView? view;
  final double topPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final well = ServiceTabWell.insetOf(context);
    final summaryAsync = ref.watch(serviceSummaryProvider(ServiceKey.unraid));
    // A failed probe, in its own words: "did not answer" only when nothing did,
    // the refusal and its remedy when the key was refused.
    final failed = summaryAsync.whenOrNull(
      data: (summary) => summary.isOnline ? null : summary,
    );
    // How long the connection has not answered, said only when that is what
    // the probe found: a fault is an answer, and carries no span.
    final silentFor = ref.watchSilence(
      context,
      ServiceKey.unraid,
      silent: failed?.didNotAnswer ?? false,
    );

    final sharesView = view == UnraidView.shares;
    // What this section has already read, if anything. With nothing to keep
    // the failure is the page; over a read it is a band, and the read stays
    // under it as it was last said.
    final AsyncValue<Object?> read = switch (section) {
      UnraidSection.storage =>
        sharesView
            ? ref.watch(unraidSharesProvider)
            : ref.watch(unraidArrayProvider),
      UnraidSection.docker => ref.watch(unraidDockerProvider),
      UnraidSection.vms => ref.watch(unraidVmsProvider),
      UnraidSection.notifications => ref.watch(unraidNotificationsProvider),
    };
    if (failed != null && !read.hasValue) {
      return ServiceOfflineState.fromSummary(
        summary: failed,
        since: silentFor,
        onRetry: () => _invalidate(ref, section, view),
      );
    }
    AsyncValue<T> lastSaid<T>(AsyncValue<T> value) =>
        lastReadUnderBand(value, banded: failed != null);
    final connectionId = capabilityConnectionId(ref, ServiceKey.unraid);

    // The views bar belongs to the rows under it, and on a wide window they
    // stand in the same reading well (`ServiceTabWell`).
    final views = UnraidView.of(ServiceTab.storage);
    final rowsTop = section == UnraidSection.storage ? 0.0 : topPadding;

    final rows = RefreshIndicator(
      onRefresh: () async {
        _invalidate(ref, section, view);
        await Future<void>.delayed(AppAnimation.durationMd);
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          well,
          rowsTop,
          well,
          FloatingNavBarMetrics.getScrollViewBottomPadding(context),
        ),
        children: [
          if (failed != null)
            FaultBand.fromSummary(
              summary: failed,
              since: silentFor,
              onRetry: () => _invalidate(ref, section, view),
            ),
          ...switch (section) {
            UnraidSection.storage => [
              if (sharesView)
                _ShareList(
                  sharesAsync: lastSaid(ref.watch(unraidSharesProvider)),
                )
              else ...[
                CapabilityBannerSlot(
                  connectionId: connectionId,
                  copy: unraidArrayCopy,
                  resources: {UnraidResource.array.name},
                ),
                _ParitySection(
                  arrayAsync: lastSaid(ref.watch(unraidArrayProvider)),
                ),
                _DiskList(arrayAsync: lastSaid(ref.watch(unraidArrayProvider))),
              ],
            ],
            UnraidSection.docker => [
              CapabilityBannerSlot(
                connectionId: connectionId,
                copy: unraidDockerCopy,
                resources: {UnraidResource.docker.name},
              ),
              _DockerList(
                dockerAsync: lastSaid(ref.watch(unraidDockerProvider)),
              ),
            ],
            UnraidSection.vms => [
              CapabilityBannerSlot(
                connectionId: connectionId,
                copy: unraidVmsCopy,
                resources: {UnraidResource.vms.name},
              ),
              _VmList(vmsAsync: lastSaid(ref.watch(unraidVmsProvider))),
            ],
            UnraidSection.notifications => [
              CapabilityBannerSlot(
                connectionId: connectionId,
                copy: unraidNotificationsCopy,
                resources: {UnraidResource.notifications.name},
              ),
              _NotificationsTab(
                connectionId: connectionId,
                unread: lastSaid(ref.watch(unraidNotificationsProvider)),
                banded: failed != null,
              ),
            ],
          },
        ],
      ),
    );

    if (section != UnraidSection.storage) return rows;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.gutter + well,
            topPadding,
            AppSpacing.gutter + well,
            AppSpacing.xs,
          ),
          child: PageTabs<UnraidView>(
            values: views,
            selected: view ?? views.first,
            labelBuilder: (view) => view.label,
            semanticLabel: '${ServiceTab.storage.label} views',
            onSelected: (selected) => context.go(selected.location),
          ),
        ),
        Expanded(child: rows),
      ],
    );
  }
}

/// Re-reads what the tab on screen draws, and nothing else.
///
/// A pull on Storage no longer re-fetches the container list: the two are
/// separate branches now, and refreshing a page the user cannot see is a round
/// trip they did not ask for. The KPI and summary providers are shared and are
/// invalidated by both, because both are what the Dashboard card reads.
void _invalidate(WidgetRef ref, UnraidSection section, UnraidView? view) {
  // A refresh is the moment to find out the key was given permissions it did
  // not have when the page opened, on every section that has writes.
  void recheck() => recheckCapability(
    ref,
    ref.read(activeInstanceProvider(ServiceKey.unraid))?.id ?? '',
  );
  switch (section) {
    case UnraidSection.storage:
      // Shares are read-only in both captures, so a pull on them rechecks
      // nothing; the array carries the parity check's writes.
      if (view == UnraidView.shares) {
        ref.invalidate(unraidSharesProvider);
      } else {
        ref.invalidate(unraidArrayProvider);
        recheck();
      }
    case UnraidSection.docker:
      ref.invalidate(unraidDockerProvider);
      recheck();
    case UnraidSection.vms:
      ref.invalidate(unraidVmsProvider);
      recheck();
    case UnraidSection.notifications:
      ref.invalidate(unraidNotificationsProvider);
      ref.invalidate(unraidArchivedNotificationsProvider);
      recheck();
  }
  // The probe too, not only the wrapper around it: `serviceSummaryProvider`
  // delegates to a probe that stays cached, so a Retry that dropped only the
  // wrapper redrew the band from the answer it already had and never asked
  // the server again.
  invalidateServiceReadout(ref, ServiceKey.unraid);
}

class _VmList extends ConsumerWidget {
  const _VmList({required this.vmsAsync});
  final AsyncValue<List<UnraidVm>> vmsAsync;

  @override
  Widget build(BuildContext context, WidgetRef ref) => vmsAsync.when(
    data: (vms) => vms.isEmpty
        ? const AppEmptyState(
            icon: Symbols.computer_rounded,
            title: 'No virtual machines',
            message: 'Unraid reports no virtual machines on this server.',
          )
        : Column(children: [for (final vm in vms) _VmTile(vm: vm)]),
    loading: () => const ListRowsShimmer(count: 3),
    error: (error, _) => InlineErrorRetry(
      message: sectionFailureMessage(
        ServiceKey.unraid,
        error,
        consequence: 'its virtual machines are not shown',
      ),
      error: error,
      service: ServiceKey.unraid,
      onRetry: () => ref.invalidate(unraidVmsProvider),
    ),
  );
}

class _VmTile extends ConsumerWidget {
  const _VmTile({required this.vm});
  final UnraidVm vm;

  /// The actions a VM offers, by the state it is in. The same ladder TrueNAS's
  /// instances use, with the arms Unraid's API also declares: a paused or
  /// suspended (`PMSUSPENDED`) VM can be resumed or force-stopped, an idle
  /// one (`IDLE`, running but blocked) takes the running verbs, and a wedged
  /// one can be force-stopped instead of waiting on a stop that will not land.
  List<UnraidVmAction> get _actions => vm.isRunning
      ? const [
          UnraidVmAction.stop,
          UnraidVmAction.reboot,
          UnraidVmAction.forceStop,
        ]
      : vm.isPaused || vm.isSuspended
      ? const [UnraidVmAction.resume, UnraidVmAction.forceStop]
      : const [UnraidVmAction.start];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final color = statusToneColor(
      Theme.of(context).colorScheme,
      vm.tone,
      surface: Theme.of(context).colorScheme.surface,
    );
    final connectionId = capabilityConnectionId(ref, ServiceKey.unraid);
    final actions = _actions;
    return _UnraidTile(
      icon: Symbols.computer_rounded,
      iconColor: color,
      title: vm.name,
      // `PMSUSPENDED` and `SHUTOFF` are libvirt's words, not anyone else's.
      detail: _vmStateLabel(vm.state),
      trailing: actions.length == 1
          ? CapabilityGatedAction.icon(
              service: ServiceKey.unraid,
              connectionId: connectionId,
              resource: UnraidResource.vms.name,
              hint: unraidVmsCopy.hint,
              blockedMessage: 'This Unraid key can\'t start or stop VMs.',
              tooltip: '${_actionVerb(actions.single)} ${vm.name}',
              onTap: () => _run(context, ref, actions.single, connectionId),
              // Green for a start, as TrueNAS's stopped instances draw it.
              icon: Icon(
                actions.single == UnraidVmAction.start
                    ? Symbols.play_arrow_rounded
                    : Symbols.stop_rounded,
                size: DesignTokens.sizeIcon,
                color: actions.single == UnraidVmAction.start
                    ? statusToneColor(
                        Theme.of(context).colorScheme,
                        StatusTone.success,
                      )
                    : null,
              ),
            )
          : PopupMenuButton<UnraidVmAction>(
              icon: const Icon(
                Symbols.more_vert_rounded,
                size: DesignTokens.sizeIcon,
              ),
              tooltip: 'Actions for ${vm.name}',
              onSelected: (action) async {
                // Never a disabled item: it drops off the screen reader's path
                // and takes the explanation with it. The label is dimmed and
                // the tap answers instead.
                if (!capabilityWriteAllowed(
                  context,
                  ref,
                  service: ServiceKey.unraid,
                  connectionId: connectionId,
                  resource: UnraidResource.vms.name,
                  blockedMessage: 'This Unraid key can\'t start or stop VMs.',
                )) {
                  return;
                }
                await _run(context, ref, action, connectionId);
              },
              itemBuilder: (context) => [
                for (final action in actions)
                  PopupMenuItem(
                    value: action,
                    child: CapabilityGatedMenuLabel(
                      service: ServiceKey.unraid,
                      connectionId: connectionId,
                      resource: UnraidResource.vms.name,
                      text: _actionLabel(action),
                      hint: unraidVmsCopy.hint,
                    ),
                  ),
              ],
            ),
    );
  }

  /// One write per VM at a time: a second tap while the mutation is in flight
  /// does nothing, instead of sending a duplicate the server answers as a
  /// refusal for an action that succeeded.
  Future<void> _run(
    BuildContext context,
    WidgetRef ref,
    UnraidVmAction action,
    String connectionId,
  ) => guardedUnraidWrite(
    'vm:${vm.id}:${identityHashCode(context)}',
    () => _runConfirmed(context, ref, action, connectionId),
  );

  Future<void> _runConfirmed(
    BuildContext context,
    WidgetRef ref,
    UnraidVmAction action,
    String connectionId,
  ) async {
    // The scope is gated at the tap (`CapabilityGatedAction.icon` for the one
    // action a VM has, `capabilityWriteAllowed` for the menu), before the
    // confirmation below is ever drawn.
    switch (action) {
      case UnraidVmAction.stop:
      case UnraidVmAction.reboot:
        // The shared question, the same TrueNAS's instances ask: one definition
        // for both servers, so a stop reads the same on each.
        final confirmed = await confirmInstanceStopOrRestart(
          context,
          name: vm.name,
          restart: action == UnraidVmAction.reboot,
        );
        if (!confirmed || !context.mounted) return;
        break;
      case UnraidVmAction.forceStop:
        // Always asks, and says what it is: a force stop is the plug, and
        // whatever is inside goes with it.
        final result = await showAppConfirmDialog(
          context: context,
          title: 'Force stop ${vm.name}?',
          message:
              'It is like pulling the plug: anything running inside it is '
              'lost.',
          confirmLabel: 'Force stop',
          icon: Symbols.power_settings_new_rounded,
        );
        if (!result.confirmed || !context.mounted) return;
        break;
      case UnraidVmAction.start:
      case UnraidVmAction.pause:
      case UnraidVmAction.resume:
        break;
    }
    try {
      // **The boolean is the answer, not the absence of a throw.** Unraid
      // answers 200 with `{"vm":{"stop":false}}` when it ran the mutation and
      // refused it: the VM is already stopping, libvirt is busy, the key has
      // a privilege the coarse capability check cannot see. Ignoring it
      // refreshed the list and told the user nothing, which reads exactly like
      // a tap that did not register.
      final accepted = await ref
          .read(unraidClientProvider)
          .runVmAction(vm.id, action);
      ref.invalidate(unraidVmsProvider);
      if (accepted || !context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${vm.name} did not accept ${_actionVerb(action)}. '
            'It may already be changing state.',
          ),
        ),
      );
    } catch (error) {
      if (!context.mounted) return;
      // A `FORBIDDEN` is the key answering the question the probe asked: it
      // marks the connection read-only and says so, rather than reading as a
      // failure.
      if (reportCapabilityRefusal(
        context,
        ref,
        CapabilityTarget(connectionId: connectionId, copy: unraidVmsCopy),
        error,
      )) {
        return;
      }
      // The VM may have changed state anyway: read the list back so the row
      // offers what the server now holds, as a container's row does.
      if (writeMayHaveLanded(error)) ref.invalidate(unraidVmsProvider);
      SnackBarHelper.error(
        context,
        'Could not ${_actionVerb(action)} ${vm.name}. '
        '${writeFailureReason(ServiceKey.unraid, error)}',
        cause: error,
      );
    }
  }
}

/// A libvirt domain state as a reader would say it.
///
/// Unknown states fall back to the lower-cased wire value rather than to a
/// guess: a state this app has not been taught is still better shown than
/// hidden behind "unknown".
String _vmStateLabel(String state) => switch (state.toUpperCase()) {
  'RUNNING' => 'running',
  'PAUSED' => 'paused',
  'SHUTOFF' || 'SHUTDOWN' => 'stopped',
  'CRASHED' => 'crashed',
  'PMSUSPENDED' => 'suspended',
  'IDLE' => 'idle',
  'NOSTATE' => 'state unknown',
  _ => state.toLowerCase(),
};

/// The action as a user would name it, rather than as GraphQL spells it.
String _actionVerb(UnraidVmAction action) => switch (action) {
  UnraidVmAction.start => 'start',
  UnraidVmAction.stop => 'stop',
  UnraidVmAction.pause => 'pause',
  UnraidVmAction.resume => 'resume',
  UnraidVmAction.forceStop => 'force stop',
  UnraidVmAction.reboot => 'restart',
};

/// The action as a menu names it: the verb, capitalised.
String _actionLabel(UnraidVmAction action) => switch (action) {
  UnraidVmAction.start => 'Start',
  UnraidVmAction.stop => 'Stop',
  UnraidVmAction.pause => 'Pause',
  UnraidVmAction.resume => 'Resume',
  UnraidVmAction.forceStop => 'Force stop',
  UnraidVmAction.reboot => 'Restart',
};

/// The Notifications tab: the unread list, the archived one, and the one action
/// that clears them all.
///
/// Two lists because Unraid keeps two: `notifications { list(filter:) }` takes
/// the type, and archiving moves a record from one to the other. The archived
/// list is read only when its pill is chosen, so a page nobody archives from
/// costs one request.
class _NotificationsTab extends ConsumerStatefulWidget {
  const _NotificationsTab({
    required this.connectionId,
    required this.unread,
    required this.banded,
  });

  final String connectionId;

  /// The unread read, as the section has it (already collapsed under a band
  /// when the probe failed but the read stands).
  final AsyncValue<UnraidNotifications> unread;

  /// Whether a fault band sits above this tab, so a later read of the archived
  /// half is drawn the same way the unread half is.
  final bool banded;

  @override
  ConsumerState<_NotificationsTab> createState() => _NotificationsTabState();
}

class _NotificationsTabState extends ConsumerState<_NotificationsTab> {
  UnraidNotificationType _type = UnraidNotificationType.unread;

  @override
  Widget build(BuildContext context) {
    final archived = _type == UnraidNotificationType.archive
        ? lastReadUnderBand(
            ref.watch(unraidArchivedNotificationsProvider),
            banded: widget.banded,
          )
        : null;
    final current = archived ?? widget.unread;
    // Both counts ride on either payload: `notifications { overview }` answers
    // the unread and the archived totals together, so a pill's figure does not
    // depend on which list is drawn.
    final counts = current.value;
    final unreadCount = counts?.unread.total?.toString();
    final archivedCount = counts?.archived.total?.toString();
    // Offered over the unread list alone, and only while it holds something:
    // over the archive, or over nothing, the button would promise a change
    // that cannot happen.
    final canArchiveAll =
        _type == UnraidNotificationType.unread &&
        (widget.unread.value?.items.isNotEmpty ?? false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          // On the rows' gutter: the pills are the tab's header row, and a
          // header that starts 16pt left of its list reads as another page's.
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
          child: Row(
            children: [
              Expanded(
                child: SelectionPills.wrap(
                  values: UnraidNotificationType.values,
                  selected: _type,
                  labelBuilder: (type) => type == UnraidNotificationType.unread
                      ? 'Unread'
                      : 'Archived',
                  countBuilder: (type) => type == UnraidNotificationType.unread
                      ? unreadCount
                      : archivedCount,
                  onSelected: (type) => setState(() => _type = type),
                ),
              ),
              // The tab's end of the header row, where a section's action sits.
              if (canArchiveAll)
                CapabilityGatedAction.builder(
                  service: ServiceKey.unraid,
                  connectionId: widget.connectionId,
                  resource: UnraidResource.notifications.name,
                  hint: unraidNotificationsCopy.hint,
                  blockedMessage:
                      'This Unraid key can\'t archive notifications.',
                  onTap: () => archiveAllUnraidNotifications(
                    context,
                    ref,
                    connectionId: widget.connectionId,
                  ),
                  builder: (context, onPressed, annotate) => TextButton(
                    onPressed: onPressed,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(44, 44),
                      visualDensity: VisualDensity.standard,
                    ),
                    child: annotate(const Text('Archive all')),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        _NotificationList(
          notificationsAsync: current,
          connectionId: widget.connectionId,
          archived: _type == UnraidNotificationType.archive,
        ),
      ],
    );
  }
}

class _NotificationList extends ConsumerWidget {
  const _NotificationList({
    required this.notificationsAsync,
    required this.connectionId,
    required this.archived,
  });
  final AsyncValue<UnraidNotifications> notificationsAsync;
  final String connectionId;
  final bool archived;

  @override
  Widget build(BuildContext context, WidgetRef ref) => notificationsAsync.when(
    data: (value) => value.items.isEmpty
        ? AppEmptyState(
            icon: Symbols.notifications_none_rounded,
            title: archived ? 'Nothing archived' : 'No unread notifications',
            message: archived
                ? 'Notifications Unraid has archived are kept here.'
                : 'Unraid has nothing waiting for you.',
          )
        : Column(
            children: [
              // The read is capped (see `unraidNotificationsLimit`): when the
              // server holds more than the list shows, say so here, where the
              // list is drawn, rather than letting the first hundred read as
              // the whole of unread.
              if (unraidNotificationsTruncationNote(value, archived: archived)
                  case final String note)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.gutter,
                      AppSpacing.xs,
                      AppSpacing.gutter,
                      AppSpacing.m,
                    ),
                    child: Text(
                      note,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: CupolaThemeColors.of(context).dimText,
                      ),
                    ),
                  ),
                ),
              for (final item in value.items)
                _NotificationTile(
                  item: item,
                  // An archived row offers nothing: it is a record, not a
                  // thing to act on.
                  archival: archived ? null : connectionId,
                ),
            ],
          ),
    loading: () => const ListRowsShimmer(count: 4),
    error: (error, _) => InlineErrorRetry(
      message: sectionFailureMessage(
        ServiceKey.unraid,
        error,
        consequence: 'its notifications are not shown',
      ),
      error: error,
      service: ServiceKey.unraid,
      onRetry: () => archived
          ? ref.invalidate(unraidArchivedNotificationsProvider)
          : ref.invalidate(unraidNotificationsProvider),
    ),
  );
}

class _NotificationTile extends ConsumerWidget {
  const _NotificationTile({required this.item, required this.archival});
  final UnraidNotification item;

  /// The connection to archive against, or null for a row that offers nothing
  /// (an archived one).
  final String? archival;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final color = statusToneColor(
      Theme.of(context).colorScheme,
      item.tone,
      surface: Theme.of(context).colorScheme.surface,
    );
    final archive = archival;
    return _UnraidTile(
      icon: Symbols.notifications_rounded,
      iconColor: color,
      title: item.title.isEmpty ? item.subject : item.title,
      detail: item.description.isEmpty ? item.subject : item.description,
      trailing: archive == null
          ? null
          : CapabilityGatedAction.icon(
              service: ServiceKey.unraid,
              connectionId: archive,
              resource: UnraidResource.notifications.name,
              hint: unraidNotificationsCopy.hint,
              blockedMessage: 'This Unraid key can\'t archive notifications.',
              tooltip: 'Archive notification',
              onTap: () => archiveUnraidNotification(
                context,
                ref,
                notification: item,
                connectionId: archive,
              ),
              icon: const Icon(Symbols.archive_rounded),
            ),
    );
  }
}

class _ShareList extends ConsumerWidget {
  const _ShareList({required this.sharesAsync});
  final AsyncValue<List<UnraidShare>> sharesAsync;

  @override
  Widget build(BuildContext context, WidgetRef ref) => sharesAsync.when(
    data: (shares) => shares.isEmpty
        ? const AppEmptyState(
            icon: Symbols.folder_rounded,
            title: 'No shares',
            message: 'Unraid reports no user shares on this server.',
          )
        : Column(
            children: shares
                .map((share) {
                  final used = share.usedFraction == null
                      ? '—'
                      : '${formatPercent(share.usedFraction! * 100)} used';
                  final detail = [
                    used,
                    if (share.cached != null)
                      share.cached! ? 'cached' : 'array',
                    if (share.comment.isNotEmpty) share.comment,
                  ].join(dotSeparator);
                  return _UnraidTile(
                    icon: Symbols.folder_rounded,
                    // The accent walked for contrast against the surface it
                    // lands on, not the raw brand orange: Unraid's is one of
                    // the seven that fails the check on a light ground.
                    iconColor: ServiceTheme.onTint(
                      ServiceKey.unraid.accent,
                      surface: Theme.of(context).colorScheme.surface,
                      tintAlpha: 0,
                    ),
                    title: share.name,
                    detail: detail,
                    onTap: share.id.isEmpty
                        ? null
                        : () =>
                              context.push(ServiceRoutes.unraidShare(share.id)),
                    doorHint: share.id.isEmpty ? null : 'opens ${share.name}',
                  );
                })
                .toList(growable: false),
          ),
    loading: () => const ListRowsShimmer(count: 4),
    error: (error, _) => InlineErrorRetry(
      message: sectionFailureMessage(
        ServiceKey.unraid,
        error,
        consequence: 'its shares are not shown',
      ),
      error: error,
      service: ServiceKey.unraid,
      onRetry: () => ref.invalidate(unraidSharesProvider),
    ),
  );
}

class _UnraidTile extends StatelessWidget {
  const _UnraidTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.detail,
    this.trailing,
    this.onTap,
    this.doorHint,
  });
  final IconData icon;
  final Color iconColor;
  final String title;
  final String detail;
  final Widget? trailing;

  /// Where the row leads, when it leads anywhere: a slot's page, a share's.
  final VoidCallback? onTap;

  /// What [onTap] does, for a screen reader. Null on a row that goes nowhere.
  final String? doorHint;

  // One sentence for the row, and the parts it is made of silenced, but only
  // the parts, not the trailing control. `ExcludeSemantics` around the whole
  // `ListTile` would take the Archive and start/stop buttons with it, and a
  // bare `container: true` leaves the title and detail as their own stops, so
  // the row read as three. The icon, title and subtitle are excluded
  // individually; `trailing` stays outside that and keeps its own node.
  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    explicitChildNodes: true,
    label: '$title, $detail',
    hint: doorHint,
    onTap: onTap,
    button: onTap != null,
    child: Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.gutter,
        vertical: AppSpacing.xs,
      ),
      // The ink is the pointer's; the row's own node above carries the name,
      // the sentence and the tap, so an excluded InkWell does not publish a
      // second, unlabelled button. The transparency Material is what clips
      // the ripple to the row's corner.
      child: Material(
        type: MaterialType.transparency,
        shape: RoundedSuperellipseBorder(
          borderRadius: AppRadius.borderRadiusControl,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          customBorder: RoundedSuperellipseBorder(
            borderRadius: AppRadius.borderRadiusControl,
          ),
          onTap: onTap,
          excludeFromSemantics: true,
          child: ListTile(
            shape: RoundedSuperellipseBorder(
              borderRadius: AppRadius.borderRadiusControl,
              side: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            leading: ExcludeSemantics(
              child: Icon(icon, color: iconColor, size: DesignTokens.sizeIcon),
            ),
            title: ExcludeSemantics(child: Text(title)),
            subtitle: ExcludeSemantics(
              child: Text(detail, maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
            trailing: trailing,
          ),
        ),
      ),
    ),
  );
}

/// The parity check's card: what it is doing, how far it got, and the four
/// verbs that act on it, drawn like TrueNAS's scrub card on a pool page.
///
/// Nothing when the array answered without a check (`parityCheckStatus` is
/// non-null in the SDL, so this is a server that renamed it) and nothing while
/// the array is still on its way: the disk list below says which of the two it
/// is. A check that never ran still draws: the card is where Start lives.
class _ParitySection extends ConsumerWidget {
  const _ParitySection({required this.arrayAsync});
  final AsyncValue<UnraidArray> arrayAsync;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final check = arrayAsync.value?.parityCheck;
    if (check == null) return const SizedBox.shrink();

    // A running check is read again on the Overview's five seconds, and only
    // while this tab is the page on screen.
    if (check.running) {
      ref.watchWhileLive(context, unraidParityPollProvider);
    }
    final connectionId = capabilityConnectionId(ref, ServiceKey.unraid);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final amber = statusToneColor(colorScheme, StatusTone.warning);
    final paused = check.paused;
    final running = check.running;
    final percent = check.progress;

    final errorsSoFar = running ? unraidParityErrorsSoFar(check.errors) : null;
    final errorsFound = running ? null : unraidParityErrorsFound(check.errors);
    final speed = running ? unraidParitySpeedWord(check) : '';
    final lastRun = unraidParityLastRunWord(check);
    // Nothing worth a line while a check runs and has neither a speed nor a
    // count yet, and nothing for a paused one, whose hint already says it all.
    final showFacts =
        !paused &&
        (running
            ? speed.isNotEmpty || errorsSoFar != null
            : lastRun.isNotEmpty || errorsFound != null || check.neverRun);

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.gutter,
        vertical: AppSpacing.xs,
      ),
      child: AppCard.surfaceOutlined(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              running
                  ? unraidParityRunningTitle(check)
                  : paused
                  ? unraidParityPausedTitle(check)
                  : unraidParityIdleTitle,
              style: theme.textTheme.titleSmall!.weight(FontWeight.w600),
            ),
            if (running && percent != null) ...[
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
                unraidParityResumeHint,
                style: theme.textTheme.labelSmall!.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            // The figure line: the speed and the errors while a check runs, the
            // last check's date, length and errors once it has stopped. The
            // errors are the only part that takes a tone, and only when there
            // are some: a scan that found nothing is not a fault. A paused
            // check draws neither, as TrueNAS's scrub card does: its hint says
            // what Resume does, and a figure it is not moving reads as stalled.
            if (showFacts) ...[
              const SizedBox(height: AppSpacing.xs),
              _ParityFacts(
                lead: running ? speed : lastRun,
                errors: running ? errorsSoFar : errorsFound,
                empty: !running && check.neverRun
                    ? unraidParityNeverRunWord
                    : null,
                // Amber only when the check found some: a scan that found
                // nothing is not a fault.
                fault: (check.errors ?? 0) > 0,
                errorColor: amber,
              ),
            ],
            const SizedBox(height: AppSpacing.l),
            _controls(
              context,
              ref,
              connectionId: connectionId,
              paused: paused,
              running: running,
            ),
          ],
        ),
      ),
    );
  }

  Widget _controls(
    BuildContext context,
    WidgetRef ref, {
    required String connectionId,
    required bool running,
    required bool paused,
  }) {
    Widget button(String label, VoidCallback onTap) =>
        CapabilityGatedAction.builder(
          service: ServiceKey.unraid,
          connectionId: connectionId,
          resource: UnraidResource.array.name,
          hint: unraidArrayCopy.hint,
          blockedMessage: 'This Unraid key can\'t run a parity check.',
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

    if (!running && !paused) {
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: button(
          'Start check',
          () => runUnraidParityAction(
            context,
            ref,
            action: UnraidParityAction.start,
            connectionId: connectionId,
          ),
        ),
      );
    }
    final primary = paused
        ? button(
            'Resume',
            () => runUnraidParityAction(
              context,
              ref,
              action: UnraidParityAction.resume,
              connectionId: connectionId,
            ),
          )
        : button(
            'Pause',
            () => runUnraidParityAction(
              context,
              ref,
              action: UnraidParityAction.pause,
              connectionId: connectionId,
            ),
          );
    final cancel = button(
      'Cancel check',
      () => runUnraidParityAction(
        context,
        ref,
        action: UnraidParityAction.cancel,
        connectionId: connectionId,
      ),
    );
    // Stacked past 130%, as the app page's actions stack: a label is never
    // clipped to keep two buttons on one line.
    if (MediaQuery.textScalerOf(context).scale(16) > 16 * 1.3) {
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

/// The parity card's figure line: a lead sentence, then the errors clause in
/// the fault tone when there are errors to report.
class _ParityFacts extends StatelessWidget {
  const _ParityFacts({
    required this.lead,
    required this.errors,
    required this.fault,
    required this.errorColor,
    this.empty,
  });

  final String lead;
  final String? errors;
  final String? empty;

  /// Whether the errors clause reports errors, which paints it amber.
  final bool fault;
  final Color errorColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final words = empty ?? lead;
    return Text.rich(
      TextSpan(
        style: theme.textTheme.labelSmall!.tabular.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
        children: [
          if (words.isNotEmpty) TextSpan(text: words),
          if (words.isNotEmpty && errors != null)
            const TextSpan(text: dotSeparator),
          if (errors != null)
            TextSpan(
              text: errors,
              style: fault ? TextStyle(color: errorColor) : null,
            ),
        ],
      ),
    );
  }
}

/// The slots, in Unraid's own order: parity, then the data drives, then cache.
class _DiskList extends ConsumerWidget {
  const _DiskList({required this.arrayAsync});

  final AsyncValue<UnraidArray> arrayAsync;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return arrayAsync.when(
      data: (array) {
        final drives = array.drives;
        if (drives.isEmpty) {
          return const AppEmptyState(
            icon: Symbols.storage_rounded,
            title: 'No array disks',
            message: 'Unraid reports no drives in this array.',
          );
        }
        return Column(
          children: [for (final disk in drives) _DiskTile(disk: disk)],
        );
      },
      loading: () => const ListRowsShimmer(),
      error: (error, _) => InlineErrorRetry(
        message: sectionFailureMessage(
          ServiceKey.unraid,
          error,
          consequence: 'the array is not shown',
        ),
        error: error,
        service: ServiceKey.unraid,
        onRetry: () => ref.invalidate(unraidArrayProvider),
      ),
    );
  }
}

class _DiskTile extends StatelessWidget {
  const _DiskTile({required this.disk});

  final UnraidDisk disk;

  /// The detail line's parts: the slot's state, then its size and device, then
  /// the errors it reported. The last one is painted amber on its own, as
  /// TrueNAS's disk rows paint theirs; the rest stays in the metadata ink.
  List<String> get _details => [
    if (disk.status.isNotEmpty) unraidDiskStatusWords(disk.status),
    if (unraidDiskSizeLine(disk).isNotEmpty) unraidDiskSizeLine(disk),
    if (disk.hasErrors) unraidDiskErrorsClause(disk.numErrors!),
  ];

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // A slot with no temperature is spun down, not cold. It used to render as
    // no reading at all, which left the row silent about the one thing that
    // explains a missing figure.
    final tempLabel = disk.spunDown ? 'spun down' : '${disk.temp}°C';
    final tone = statusToneColor(
      colorScheme,
      disk.tone,
      // The reading sits on the row's own card, not on the page background;
      // walking against the wrong ground is how amber ends up under 3:1 on the
      // light theme.
      surface: colorScheme.surface,
    );
    // The plate is a 12% accent wash, so its glyph is ink on that composite
    // rather than on the surface: seven of the seventeen accents lose the
    // contrast check otherwise, and Unraid's orange is one of them.
    final plateInk = ServiceTheme.onTint(
      ServiceKey.unraid.accent,
      surface: colorScheme.surface,
      tintAlpha: 0.12,
    );
    final details = _details;
    // Past 130% the reading size the row's own width cannot hold a name, a
    // clause and a figure side by side: the figure drops under the clauses
    // rather than squeezing them into a column three words wide.
    final stacked = MediaQuery.textScalerOf(context).scale(16) > 16 * 1.3;
    final reading = Text(
      tempLabel,
      style: Theme.of(context).textTheme.labelMedium!
          .weight(FontWeight.w600)
          .tabular
          .copyWith(color: disk.warm ? tone : colorScheme.onSurfaceVariant),
    );
    final onTap = disk.id.isEmpty
        ? null
        : () => context.push(ServiceRoutes.unraidDisk(disk.id));

    return Semantics(
      container: true,
      // Three fragments (a slot, its state and a bare numeral) read as three
      // unrelated stops. One sentence, in the order a person would say it,
      // with the unit spoken rather than glyphed.
      label: [
        unraidSlotName(disk.name),
        if (disk.status.isNotEmpty) unraidDiskStatusWords(disk.status),
        if (unraidDiskSizeLine(disk).isNotEmpty) unraidDiskSizeLine(disk),
        if (disk.hasErrors) unraidDiskErrorsClause(disk.numErrors!),
        disk.spunDown ? 'spun down' : '${disk.temp} degrees',
      ].join(', '),
      hint: onTap == null ? null : 'opens ${unraidSlotName(disk.name)}',
      onTap: onTap,
      button: onTap != null,
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.gutter,
            vertical: AppSpacing.xs,
          ),
          child: Material(
            color: colorScheme.surface,
            shape: RoundedSuperellipseBorder(
              borderRadius: AppRadius.borderRadiusControl,
            ),
            child: InkWell(
              customBorder: RoundedSuperellipseBorder(
                borderRadius: AppRadius.borderRadiusControl,
              ),
              excludeFromSemantics: true,
              onTap: onTap,
              child: Container(
                padding: const EdgeInsets.all(AppSpacing.l),
                decoration: ShapeDecoration(
                  shape: RoundedSuperellipseBorder(
                    borderRadius: AppRadius.borderRadiusControl,
                    side: BorderSide(color: colorScheme.outlineVariant),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: ShapeDecoration(
                        color: ServiceKey.unraid.accent.withValues(alpha: 0.12),
                        shape: RoundedSuperellipseBorder(
                          borderRadius: AppRadius.borderRadiusChip,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        Symbols.storage_rounded,
                        size: DesignTokens.sizeIcon,
                        color: plateInk,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.row),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            unraidSlotName(disk.name),
                            style: Theme.of(
                              context,
                            ).textTheme.bodyMedium!.weight(FontWeight.w600),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (details.isNotEmpty)
                            Text.rich(
                              TextSpan(
                                // The whole line is amber only when the slot
                                // itself is the fault (flagged by the array, or
                                // running warm), as it was before the errors
                                // clause; reported errors tint their own clause.
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      color: disk.flagged || disk.warm
                                          ? tone
                                          : colorScheme.onSurfaceVariant,
                                    ),
                                children: [
                                  for (final (index, part)
                                      in details.indexed) ...[
                                    if (index > 0)
                                      const TextSpan(text: dotSeparator),
                                    TextSpan(
                                      text: part,
                                      // Only the errors clause takes the tone:
                                      // a big drive is not a fault, and amber on
                                      // the whole line would say it was.
                                      style:
                                          disk.hasErrors &&
                                              index == details.length - 1
                                          ? TextStyle(color: tone)
                                          : null,
                                    ),
                                  ],
                                ],
                              ),
                              maxLines: stacked ? 3 : 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          if (stacked) ...[
                            const SizedBox(height: AppSpacing.x2s),
                            reading,
                          ],
                        ],
                      ),
                    ),
                    if (!stacked) ...[
                      const SizedBox(width: AppSpacing.m),
                      reading,
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DockerList extends ConsumerWidget {
  const _DockerList({required this.dockerAsync});

  final AsyncValue<List<UnraidDockerContainer>> dockerAsync;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return dockerAsync.when(
      data: (containers) {
        if (containers.isEmpty) {
          return const AppEmptyState(
            icon: Symbols.widgets_rounded,
            title: 'No containers',
            message: 'Unraid reports no Docker containers on this server.',
          );
        }
        final sorted = [
          ...containers,
        ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        return Column(
          children: [
            for (final container in sorted)
              _ContainerTile(container: container),
          ],
        );
      },
      loading: () => const ListRowsShimmer(),
      error: (error, _) => InlineErrorRetry(
        message: sectionFailureMessage(
          ServiceKey.unraid,
          error,
          consequence: 'its containers are not shown',
        ),
        error: error,
        service: ServiceKey.unraid,
        onRetry: () => ref.invalidate(unraidDockerProvider),
      ),
    );
  }
}

class _ContainerTile extends ConsumerWidget {
  const _ContainerTile({required this.container});

  final UnraidDockerContainer container;

  /// One glyph per condition, read off the condition rather than off the tone.
  ///
  /// A tone-keyed icon can only answer one picture for the four amber states,
  /// and "unhealthy while up" and "OOM-killed an hour ago" are not the same
  /// picture: the first is a warning about something running, the second is a
  /// thing that is down.
  IconData get _glyph => switch (container.condition) {
    UnraidContainerCondition.running => Symbols.play_circle_rounded,
    UnraidContainerCondition.unhealthy => Symbols.monitor_heart_rounded,
    UnraidContainerCondition.paused => Symbols.pause_circle_rounded,
    UnraidContainerCondition.stopped => Symbols.stop_circle_rounded,
    UnraidContainerCondition.exitedUnexpectedly ||
    UnraidContainerCondition.dead => Symbols.error_rounded,
    UnraidContainerCondition.restarting => Symbols.sync_problem_rounded,
    UnraidContainerCondition.created => Symbols.schedule_rounded,
    UnraidContainerCondition.unknown => Symbols.help_rounded,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    // Decision 15 in one line: green for up and healthy, amber for a fault the
    // server told us about, neutral for a stop somebody chose. The tone comes
    // from the parsed condition: the row used to paint everything that was not
    // `running` in the dim foreground, so an OOM kill and a deliberate stop
    // were the same colour and the same words.
    final tone = statusToneColor(
      colorScheme,
      container.tone,
      surface: colorScheme.surface,
    );
    final neutral = container.tone == StatusTone.neutral;
    final connectionId = capabilityConnectionId(ref, ServiceKey.unraid);
    // A container that is up can be stopped, unhealthy included; a paused
    // one offers no verb, because the floor API cannot resume it. The icons
    // are TrueNAS's app control's, so the same two verbs draw the same two
    // pictures on both servers.
    final action = unraidContainerOfferedAction(container);
    final starting = action == UnraidDockerAction.start;

    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: '${container.name}, ${container.summary}',
      hint: container.id.isEmpty ? null : 'opens ${container.name}',
      onTap: container.id.isEmpty
          ? null
          : () => context.push(ServiceRoutes.unraidContainer(container.id)),
      button: container.id.isNotEmpty,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.gutter,
          vertical: AppSpacing.xs,
        ),
        child: Material(
          color: colorScheme.surface,
          shape: RoundedSuperellipseBorder(
            borderRadius: AppRadius.borderRadiusControl,
          ),
          child: InkWell(
            customBorder: RoundedSuperellipseBorder(
              borderRadius: AppRadius.borderRadiusControl,
            ),
            excludeFromSemantics: true,
            onTap: container.id.isEmpty
                ? null
                : () =>
                      context.push(ServiceRoutes.unraidContainer(container.id)),
            child: Container(
              padding: const EdgeInsets.all(AppSpacing.l),
              decoration: ShapeDecoration(
                shape: RoundedSuperellipseBorder(
                  borderRadius: AppRadius.borderRadiusControl,
                  side: BorderSide(color: colorScheme.outlineVariant),
                ),
              ),
              child: Row(
                children: [
                  ExcludeSemantics(
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: ShapeDecoration(
                        color: tone.withValues(alpha: 0.12),
                        shape: RoundedSuperellipseBorder(
                          borderRadius: AppRadius.borderRadiusChip,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        _glyph,
                        size: DesignTokens.sizeIcon,
                        color: tone,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.row),
                  Expanded(
                    child: ExcludeSemantics(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  container.name,
                                  style: Theme.of(context).textTheme.bodyMedium!
                                      .weight(FontWeight.w600),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (container.isUpdateAvailable) ...[
                                const SizedBox(width: AppSpacing.s),
                                const UpdateBadge(),
                              ],
                            ],
                          ),
                          Text(
                            container.summary,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  // A deliberate stop says so in the ordinary
                                  // metadata voice; only a fault borrows the
                                  // tone, so amber on this screen always means
                                  // something to look at.
                                  color: neutral
                                      ? colorScheme.onSurfaceVariant
                                      : tone,
                                ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (action != null)
                    CapabilityGatedAction.icon(
                      service: ServiceKey.unraid,
                      connectionId: connectionId,
                      resource: UnraidResource.docker.name,
                      hint: unraidDockerCopy.hint,
                      blockedMessage:
                          'This Unraid key can\'t start or stop '
                          'containers.',
                      tooltip:
                          '${unraidContainerVerb(action)} ${container.name}',
                      onTap: () => runUnraidContainerAction(
                        context,
                        ref,
                        container: container,
                        action: action,
                        connectionId: connectionId,
                      ),
                      icon: Icon(
                        starting
                            ? Symbols.play_circle_rounded
                            : Symbols.stop_circle_rounded,
                        fill: starting ? 1 : 0,
                        color: starting
                            ? statusToneColor(colorScheme, StatusTone.success)
                            : null,
                        size: DesignTokens.sizeIcon,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
