import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/lifecycle/page_activity.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/duration_format.dart';
import 'package:cupola/core/utils/percent_format.dart';
import 'package:cupola/core/utils/string_utils.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/domain/pve_access.dart';
import 'package:cupola/features/proxmox/domain/pve_collection.dart';
import 'package:cupola/features/proxmox/domain/pve_guest_config.dart';
import 'package:cupola/features/proxmox/domain/pve_root_only.dart';
import 'package:cupola/features/proxmox/domain/pve_words.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_administration.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_guest_specs.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_storage_specs.dart';
import 'package:cupola/features/proxmox/presentation/console/pve_console.dart';
import 'package:cupola/features/proxmox/presentation/pages/pve_agent_pages.dart';
import 'package:cupola/features/proxmox/presentation/pages/pve_graphs_page.dart';
import 'package:cupola/features/proxmox/presentation/pages/pve_guest_backups_page.dart';
import 'package:cupola/features/proxmox/presentation/pages/pve_hardware_page.dart';
import 'package:cupola/features/proxmox/presentation/pages/pve_pending_page.dart';
import 'package:cupola/features/proxmox/presentation/pages/pve_root_only_page.dart';
import 'package:cupola/features/proxmox/presentation/pages/pve_snapshots_page.dart';
import 'package:cupola/features/proxmox/presentation/pages/pve_task_history_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_collection_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_entries.dart';
import 'package:cupola/features/proxmox/presentation/pve_guest_commands.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/proxmox/presentation/pve_runner.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_usage.dart';

/// Ctrl+Alt+Del for a VM nobody has to open the screen of.
final pveSendKeys = PveCommand(
  label: 'Send Ctrl+Alt+Del',
  verb: 'PUT',
  path: '/nodes/{node}/qemu/{vmid}/sendkey',
  body: const {'key': 'ctrl-alt-delete'},
  need: pveGuestNeed('VM.Console'),
  care: PveCare.ask,
  warning: 'Most systems restart when they get it.',
  done: 'Ctrl+Alt+Del sent',
  when: (row) => row['state'] == PveGuestState.running.name,
);

/// The settings of a guest, both sides of them.
PveQuery pveConfigQuery(PveGuestRef guest) => PveQuery('${guest.path}/pending');

/// A virtual machine or a container: how it stands, what it uses, what can be
/// done to it, and the doors to everything it is made of.
class PveGuestPage extends ConsumerWidget {
  const PveGuestPage({super.key, required this.vmid});

  final int vmid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final read = ref.watch(pveReadingProvider);
    final guest = read.value?.guest(vmid);
    if (guest == null) {
      return PvePushedPage(
        title: 'Guest $vmid',
        onRefresh: () async => ref.invalidate(pveReadingProvider),
        children: (context) => [
          if (read.hasError)
            PveFailure(
              error: read.error,
              consequence: 'the guest is not shown',
              onRetry: () => ref.invalidate(pveReadingProvider),
            )
          else if (!read.hasValue)
            const ListRowsShimmer(count: 5)
          else
            PveQuiet(
              'Proxmox has no guest $vmid, or the token may not see it.',
            ),
        ],
      );
    }
    return _GuestPage(guest: guest, reading: read.value!, failure: read.error);
  }
}

class _GuestPage extends ConsumerWidget {
  const _GuestPage({
    required this.guest,
    required this.reading,
    required this.failure,
  });

  final PveGuest guest;
  final PveReading reading;
  final Object? failure;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final where = guest.ref;
    ref.watchWhileLive(context, pveGuestPollingProvider(where));
    final read = ref.watch(pveGuestStatusProvider(where));
    final status = read.value;
    // A paused VM is `running` in the list and says better on its own.
    final state = status?.state ?? guest.state;
    final held = ref.watch(pveReadProvider(pveConfigQuery(where)));
    final config = held.hasValue
        ? PveGuestConfig.fromPending(held.value)
        : null;
    final kind = guest.kind;
    final scope = pveGuestScope(where);
    final several = reading.nodes.length > 1;
    final row = {
      ...pveGuestRow(state),
      'name': guest.name,
      ':template': guest.isTemplate,
    };
    final power = pvePowerFor(guest, state);
    // A deleted guest takes this page's place with it before the command's
    // answer comes back, so where to leave from is known beforehand.
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    final underway = watchPveGuestCommand(ref, guest.vmid);

    return PvePushedPage(
      title: guest.name,
      summary: Text(
        [
          where.label,
          if (several) 'on ${where.node}',
          if (guest.pool case final pool?) 'in pool $pool',
          ...guest.tags,
        ].join(dotSeparator),
      ),
      onRefresh: () async {
        ref
          ..invalidate(pveReadingProvider)
          ..invalidate(pveGuestStatusProvider(where))
          ..invalidate(pveReadProvider);
      },
      actions: [
        PveCommandMenu(
          commands: [
            ...power,
            if (kind == PveGuestKind.vm) pveSendKeys,
            pveBackUpNow,
            pveCloneCommand(kind, template: guest.isTemplate),
            if (several) pveMigrateCommand(kind, running: state.isUp),
            pveRemoteMigrateCommand(kind, running: state.isUp),
            if (!guest.isTemplate) pveTemplateCommand(kind),
            pveDeleteCommand(kind),
          ],
          scope: scope,
          name: guest.name,
          row: row,
          commandKey: pveGuestKey(guest.vmid),
          onDone: (command) {
            if (command.leaves && (route?.isCurrent ?? false)) navigator.pop();
          },
        ),
      ],
      children: (context) => [
        _State(
          word:
              underway ??
              (guest.isTemplate ? 'Template' : pveCapital(state.word)),
          tone: underway != null
              ? StatusTone.info
              : guest.hasFault
              ? StatusTone.warning
              : guest.isTemplate
              ? StatusTone.neutral
              : state.tone,
          underway: underway != null,
        ),
        if (failure != null || read.hasError)
          PveFailure(
            error: failure ?? read.error,
            consequence: 'this is from the last read',
            onRetry: () => ref
              ..invalidate(pveReadingProvider)
              ..invalidate(pveGuestStatusProvider(where)),
          ),
        ..._notices(status, config, state),
        if (!guest.isTemplate) ...[
          const SizedBox(height: AppSpacing.l),
          Wrap(
            spacing: AppSpacing.m,
            runSpacing: AppSpacing.m,
            children: [
              for (final command in power.take(2))
                PveActionButton(
                  label: command.label,
                  waiting: underway != null,
                  hold: watchPveGuestHold(ref, guest, command),
                  onPressed: () => runPveGuestCommand(
                    context,
                    ref,
                    guest,
                    command,
                    state: state,
                  ),
                ),
              if (state.isUp)
                PveActionButton(
                  label: 'Console',
                  hold: pveConsoleHold(ref.watch(pveAccessProvider), where),
                  onPressed: () =>
                      openPveConsole(context, ref, where, guest.name),
                ),
              if (state.isUp &&
                  kind == PveGuestKind.vm &&
                  (status?.hasSerial ?? false))
                PveActionButton(
                  label: 'Text console',
                  hold: pveConsoleHold(ref.watch(pveAccessProvider), where),
                  onPressed: () => openPveConsole(
                    context,
                    ref,
                    where,
                    guest.name,
                    text: true,
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.l),
          _Usage(guest: guest, status: status, state: state),
        ],
        const PveHeading('Configuration'),
        PveCard(
          children: [
            PveLine(
              title: 'Hardware',
              detail: config == null ? null : _hardwareWords(config),
              onTap: () => pushPvePage<void>(
                context,
                (_) => PveHardwarePage(guest: guest),
              ),
            ),
            PveEntryLine(
              entry: kind == PveGuestKind.vm
                  ? PveSettings(
                      title: 'Options',
                      path: '/nodes/{node}/qemu/{vmid}/config',
                      form: pveVmOptionsForm,
                      need: pveGuestNeed('VM.Config.Options'),
                      adapt: pveVmOptionsRow,
                    )
                  : PveSettings(
                      title: 'Options',
                      path: '/nodes/{node}/lxc/{vmid}/config',
                      form: pveContainerOptionsForm,
                      need: pveGuestNeed('VM.Config.Options'),
                    ),
              scope: scope,
              name: guest.name,
              detail: 'Its name, when it starts and how it behaves',
            ),
            if (kind == PveGuestKind.vm) ...[
              PveEntryLine(
                entry: PveSettings(
                  title: 'Boot order',
                  path: '/nodes/{node}/qemu/{vmid}/config',
                  form: pveBootForm(config?.next.keys ?? const []),
                  need: pveGuestNeed('VM.Config.Options'),
                ),
                scope: scope,
                name: guest.name,
              ),
              PveLine(
                title: 'Cloud-init',
                detail: config == null || config.hasCloudInit
                    ? 'What a cloud image takes when it starts'
                    : 'It has no cloud-init drive: add one in Hardware',
                onTap: () => pushPvePage<void>(
                  context,
                  (_) => PveSettingsPage(
                    settings: PveSettings(
                      title: 'Cloud-init',
                      path: '/nodes/{node}/qemu/{vmid}/config',
                      form: pveCloudInitForm(config?.cards ?? const [0]),
                      need: const PveNeed(
                        ['/vms/{vmid}'],
                        ['VM.Config.Cloudinit', 'VM.Config.Network'],
                      ),
                      adapt: pveCloudInitRow,
                    ),
                    scope: scope,
                    summary: guest.name,
                    below: (context, row) => [
                      PveAreas(
                        areas: [
                          for (final area in pveGuestAreas(kind))
                            if (area.title == pveCloudInitAreaTitle) area,
                        ],
                        scope: scope,
                        name: guest.name,
                      ),
                    ],
                  ),
                ),
              ),
            ],
            PveLine(
              title: 'Firewall',
              onTap: () => _area(context, pveFirewallAreaTitle, scope),
            ),
            PveLine(
              title: 'Notes',
              onTap: () => openPveEntry(
                context,
                ref,
                pveGuestNotes,
                scope: scope,
                name: guest.name,
              ),
            ),
          ],
        ),
        const PveHeading('History'),
        PveCard(
          children: [
            PveLine(
              title: 'Snapshots',
              onTap: () => pushPvePage<void>(
                context,
                (_) => PveSnapshotsPage(guest: guest),
              ),
            ),
            PveLine(
              title: 'Backups',
              onTap: () => pushPvePage<void>(
                context,
                (_) => PveGuestBackupsPage(guest: guest),
              ),
            ),
            PveLine(
              title: 'Graphs',
              onTap: () => pushPvePage<void>(
                context,
                (_) => PveGraphsPage.guest(guest: guest),
              ),
            ),
            PveLine(
              title: 'Tasks',
              onTap: () => pushPvePage<void>(
                context,
                (_) => PveTaskHistoryPage(
                  node: where.node,
                  vmid: guest.vmid,
                  subject: guest.name,
                ),
              ),
            ),
          ],
        ),
        const PveHeading('Advanced'),
        PveCard(
          children: [
            if (kind == PveGuestKind.vm) ...[
              PveLine(
                title: 'Inside the VM',
                detail: status == null || status.agentEnabled
                    ? 'What its guest agent says and can do'
                    : 'Its guest agent is off: turn it on in Options',
                onTap: () => pushPvePage<void>(
                  context,
                  (_) => PveAgentPage(guest: guest),
                ),
              ),
              PveLine(
                title: 'QEMU monitor',
                detail: 'Commands for the machine itself',
                onTap: () => pushPvePage<void>(
                  context,
                  (_) => PveMonitorPage(guest: guest),
                ),
              ),
            ],
            PveLine(
              title: 'Only from the shell',
              detail: 'What Proxmox gives root alone',
              onTap: () => pushPvePage<void>(
                context,
                (_) => PveRootOnlyPage.guest(
                  settings: kind == PveGuestKind.vm
                      ? kPveVmRootOnly
                      : kPveContainerRootOnly,
                  node: where.node,
                  scope: scope,
                  row: config?.next ?? const {},
                  summary: guest.name,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  void _area(BuildContext context, String title, PveScope scope) =>
      pushPvePage<void>(
        context,
        (_) => PvePushedPage(
          title: title,
          summary: Text(guest.name),
          children: (context) => [
            PveAreas(
              areas: [
                for (final area in pveGuestAreas(guest.kind))
                  if (area.title == title)
                    // The page has said the name already.
                    PveArea('', area.entries),
              ],
              scope: scope,
              name: guest.name,
            ),
          ],
        ),
      );

  String _hardwareWords(PveGuestConfig config) {
    final disks = pveDevicesIn(config, PveDeviceGroup.disks)
        .where(
          (key) =>
              !pveIsDrive(key, config.next[key] ?? config.now[key]) &&
              !key.startsWith('unused'),
        )
        .length;
    return [
      if (guest.cpus case final cores?)
        countLabel(cores.round(), 'core')
      else if (guest.kind == PveGuestKind.vm)
        pveProcessorWords(config.next),
      ?pveOfTotal(null, guest.maxMemory),
      if (disks > 0) countLabel(disks, 'disk'),
      if (config.cards.isNotEmpty)
        countLabel(config.cards.length, 'network card'),
    ].join(dotSeparator);
  }

  List<Widget> _notices(
    PveGuestStatus? status,
    PveGuestConfig? config,
    PveGuestState state,
  ) {
    final lock = status?.lock ?? guest.lock;
    final waiting = config?.waitingSettings ?? const [];
    return [
      if (guest.hasFault)
        _Notice(
          tone: StatusTone.warning,
          title: guest.haState == 'error'
              ? 'High availability gave up on it'
              : 'Hibernating it did not finish',
          sentence: guest.haState == 'error'
              ? 'It is left alone until you ask for it to be stopped, and then '
                    'started again, in System, High availability.'
              : null,
        )
      else if (lock != null && lock != 'suspended')
        _Notice(
          tone: StatusTone.info,
          title: pveLockWords(lock),
          sentence:
              'Proxmox takes no other change until it is over. If the task '
              'behind it is gone, the command that unlocks it is under Only '
              'from the shell.',
        ),
      if (waiting.isNotEmpty && state.isUp)
        _Notice(
          tone: StatusTone.info,
          title:
              '${countLabel(waiting.length, 'change')} '
              '${waiting.length == 1 ? 'waits' : 'wait'} for a restart',
          actions: (context) => [
            noticeAction(
              context,
              waiting.length == 1 ? 'See the change' : 'See the changes',
              () => pushPvePage<void>(
                context,
                (_) => PvePendingPage(guest: guest),
              ),
            ),
          ],
        ),
    ];
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.tone,
    required this.title,
    this.sentence,
    this.actions,
  });

  final StatusTone tone;
  final String title;
  final String? sentence;
  final List<Widget> Function(BuildContext context)? actions;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.l),
    child: NoticeLine(
      tone: tone,
      title: title,
      sentence: sentence,
      actions: actions?.call(context) ?? const [],
    ),
  );
}

class _State extends StatelessWidget {
  const _State({
    required this.word,
    required this.tone,
    required this.underway,
  });

  final String word;
  final StatusTone tone;
  final bool underway;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        if (underway) ...[
          const SizedBox.square(
            dimension: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: AppSpacing.m),
        ],
        Semantics(
          liveRegion: true,
          child: Text(
            word,
            style: theme.textTheme.titleSmall!.copyWith(
              color: statusToneColor(theme.colorScheme, tone),
            ),
          ),
        ),
      ],
    );
  }
}

/// What the guest takes, and where it can be reached.
class _Usage extends ConsumerWidget {
  const _Usage({
    required this.guest,
    required this.status,
    required this.state,
  });

  final PveGuest guest;
  final PveGuestStatus? status;
  final PveGuestState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The list's figure first: it is Proxmox's own average. A guest asked for
    // directly answers 0 the first time, for want of a reading to compare with.
    final cpu = guest.cpu ?? status?.cpu;
    final cpus = status?.cpus ?? guest.cpus;
    final memory = status?.memory ?? guest.memory;
    final maxMemory = status?.maxMemory ?? guest.maxMemory;
    final disk = status?.disk ?? guest.disk;
    final maxDisk = status?.maxDisk ?? guest.maxDisk;
    final uptime = status?.uptime ?? guest.uptime;
    return PveCard(
      padded: true,
      children: [
        if (state.isUp) ...[
          PveUsage(
            label: 'CPU',
            words: cpu == null
                ? null
                : [
                    formatPercent(cpu * 100),
                    if (cpus != null) 'of ${countLabel(cpus.round(), 'core')}',
                  ].join(' '),
            share: cpu,
            sayShare: false,
          ),
          PveUsage(
            label: 'Memory',
            words: pveOfTotal(memory, maxMemory),
            share: _share(memory, maxMemory),
          ),
          if ((status?.maxSwap ?? 0) > 0)
            PveUsage(
              label: 'Swap',
              words: pveOfTotal(status!.swap, status!.maxSwap),
              share: _share(status!.swap, status!.maxSwap),
            ),
        ],
        // Proxmox does not look inside a VM's disk: its size is all there is.
        PveUsage(
          label: guest.kind == PveGuestKind.vm ? 'Disk size' : 'Root disk',
          words: pveOfTotal(disk, maxDisk),
          share: _share(disk, maxDisk),
        ),
        if (state.isUp) ...[
          PveUsage(
            label: 'Up',
            words: uptime == null ? null : formatTimeSpan(uptime),
          ),
          _Addresses(guest: guest, status: status),
        ],
        if (status?.haManaged ?? false)
          PveUsage(
            label: 'High availability',
            words: pveCapital(status?.haState ?? guest.haState ?? 'managed'),
          ),
      ],
    );
  }

  static double? _share(int? used, int? total) =>
      used == null || total == null || total == 0 ? null : used / total;
}

class _Addresses extends ConsumerWidget {
  const _Addresses({required this.guest, required this.status});

  final PveGuest guest;
  final PveGuestStatus? status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asks =
        guest.kind == PveGuestKind.container || (status?.agentEnabled ?? false);
    if (!asks) return const SizedBox.shrink();
    final read = ref.watch(
      pveReadProvider(
        PveQuery(
          guest.kind == PveGuestKind.container
              ? '${guest.ref.path}/interfaces'
              : '${guest.ref.path}/agent/network-get-interfaces',
        ),
      ),
    );
    final addresses = pveAddressesIn(read.value);
    return PveUsage(
      label: addresses.length > 1 ? 'Addresses' : 'Address',
      words: read.hasError && !read.hasValue
          ? guest.kind == PveGuestKind.vm
                ? 'Its guest agent does not answer'
                : null
          : addresses.isEmpty
          ? null
          : addresses.take(3).join('\n'),
    );
  }
}
