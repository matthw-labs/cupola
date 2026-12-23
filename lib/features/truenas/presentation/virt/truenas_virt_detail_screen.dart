import 'package:material_ui/material_ui.dart';
import 'package:cupola/core/widgets/floating_bottom_nav_bar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/widgets/app_card.dart';
import 'package:cupola/core/widgets/app_dialog.dart';
import 'package:cupola/core/widgets/app_skeleton.dart';
import 'package:cupola/core/widgets/inline_error_retry.dart';
import 'package:cupola/core/widgets/section_header.dart';
import 'package:cupola/features/qbittorrent/domain/models/parse_utils.dart';
import 'package:cupola/features/settings/domain/connection_presentation.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/domain/models/virt_instance.dart';
import 'package:cupola/features/truenas/domain/truenas_words.dart';
import 'package:cupola/features/truenas/presentation/truenas_actions.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';
import 'package:cupola/features/truenas/presentation/virt/truenas_virt_providers.dart';
import 'package:cupola/features/truenas/presentation/virt/truenas_virt_screen.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_async_body.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_info_row.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_section_scaffold.dart';
import 'package:cupola/features/truenas/presentation/truenas_capability.dart';

class TrueNasVirtDetailScreen extends ConsumerWidget {
  final String id;
  final String type;
  const TrueNasVirtDetailScreen({
    super.key,
    required this.id,
    required this.type,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final instance = ref.watch(truenasVirtInstanceProvider(id));
    final source = trueNasVirtRef(id).source;
    final loaded = instance.value;

    return TrueNasSectionScaffold(
      // Incus's id is the name; the others' is a number, so the page waits
      // for the name under the word for what it is.
      title: source == TrueNasVirtSource.incus
          ? id
          : loaded?.name ?? instanceTypeWord(type),
      capabilityAreas: {source.area.key},
      actions: [
        // Cupola does not delete a classic VM, so the page has no control
        // that says it does.
        if (source != TrueNasVirtSource.vm)
          trueNasGatedIcon(
            ref: ref,
            area: source.area.key,
            verbPhrase: source == TrueNasVirtSource.incus
                ? 'delete instances'
                : 'delete containers',
            icon: const Icon(Symbols.delete_rounded),
            tooltip: source == TrueNasVirtSource.incus
                ? 'Delete instance'
                : 'Delete container',
            onTap: () => source == TrueNasVirtSource.incus
                ? _delete(
                    context,
                    ref,
                    name: id,
                    message:
                        'This permanently deletes the instance and its disks. '
                        'This cannot be undone.',
                    confirmLabel: 'Delete instance',
                  )
                : _deleteContainer(context, ref, loaded),
          ),
      ],
      body: TrueNasAsyncBody(
        value: instance,
        onRetry: () {
          ref.invalidate(truenasVirtInstanceProvider(id));
          ref.invalidate(truenasVirtDevicesProvider(id));
          ref.invalidate(truenasVirtMemoryUsageProvider(id));
        },
        skeleton: ListView(
          padding: const EdgeInsets.all(AppSpacing.gutter),
          children: [AppSkeleton.detailBody()],
        ),
        data: (data) => data == null
            ? ListView(
                children: const [
                  Padding(
                    padding: EdgeInsets.all(AppSpacing.x2l),
                    child: Text('Instance not found.'),
                  ),
                ],
              )
            : _DetailBody(instance: data, type: type),
      ),
    );
  }

  /// TrueNAS refuses to delete a container that is up, so that is said before
  /// the question rather than after the answer.
  Future<void> _deleteContainer(
    BuildContext context,
    WidgetRef ref,
    TrueNasVirtInstance? container,
  ) async {
    if (container == null) return;
    if (container.isRunning || container.isSuspended) {
      SnackBarHelper.info(context, 'Stop ${container.name} to delete it.');
      return;
    }
    await _delete(
      context,
      ref,
      name: container.name,
      message:
          'This permanently deletes the container and its files. This cannot '
          'be undone.',
      confirmLabel: 'Delete container',
    );
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref, {
    required String name,
    required String message,
    required String confirmLabel,
  }) async {
    final result = await showAppConfirmDialog(
      context: context,
      title: 'Delete "$name"?',
      message: message,
      confirmLabel: confirmLabel,
    );
    if (!result.confirmed || !context.mounted) return;
    final ok = await runTrueNasAction(
      context,
      ref,
      action: () => ref.read(truenasVirtApiProvider).delete(id),
      successMessage: 'Deleted "$name"',
      failureMessage: 'Could not delete',
      invalidate: [truenasVirtInstancesProvider(type)],
    );
    if (ok && context.mounted) context.pop();
  }
}

class _DetailBody extends ConsumerWidget {
  final TrueNasVirtInstance instance;
  final String type;
  const _DetailBody({required this.instance, required this.type});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doing = trueNasVirtDoingOf(ref, instance);
    final memory = instance.memoryBytes;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        AppSpacing.l,
        AppSpacing.gutter,
        FloatingNavBarMetrics.getScrollViewBottomPadding(context),
      ),
      children: [
        AppCard.surfaceOutlined(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TrueNasInfoRow(
                      label: 'Status',
                      value:
                          doing?.label ??
                          instanceStatusWord(instance.status).label,
                    ),
                  ),
                  VirtLifecycleButton(instance: instance, type: type),
                ],
              ),
              TrueNasInfoRow(
                label: 'Type',
                value: instanceTypeWord(instance.type),
              ),
              if (instance.isIncus)
                TrueNasInfoRow(label: 'Image', value: instance.image),
              // A 27 container shares the NAS's CPUs and has no count.
              if (instance.source != TrueNasVirtSource.container)
                TrueNasInfoRow(
                  label: 'vCPUs',
                  value: instance.cpuCount?.toString(),
                ),
              if (instance.cpuLayout case final layout?
                  when instance.cpuCount != 1)
                TrueNasInfoRow(
                  label: 'CPU layout',
                  value: trueNasCpuLayout(layout),
                ),
              if (instance.source == TrueNasVirtSource.container)
                TrueNasInfoRow(
                  label: 'Memory limit',
                  value: memory == null ? 'None' : formatSize(memory),
                )
              else
                TrueNasInfoRow(
                  label: 'Memory',
                  value: memory == null ? null : formatSize(memory),
                ),
              if (instance.source == TrueNasVirtSource.vm && instance.isRunning)
                _MemoryUsed(id: instance.id),
              TrueNasInfoRow(
                label: 'Autostart',
                value: instance.autostart ? 'Yes' : 'No',
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.l),
        if (instance.isIncus)
          ..._incusDevices(context, ref)
        else ...[
          if (instance.isVm) ...[
            ..._devices(
              context,
              title: 'Disks',
              empty: 'No disks.',
              devices: [
                for (final device in instance.devices)
                  if (device.isDisk) device,
              ],
            ),
            const SizedBox(height: AppSpacing.l),
          ],
          ..._devices(
            context,
            title: instance.isVm ? 'Other devices' : 'Devices',
            empty: instance.isVm ? 'No other devices.' : 'No devices.',
            devices: [
              for (final device in instance.devices)
                if (!device.isDisk) device,
            ],
          ),
        ],
      ],
    );
  }

  /// Incus lists its devices with a call of their own, which loads and fails
  /// by itself.
  List<Widget> _incusDevices(BuildContext context, WidgetRef ref) {
    final devices = ref.watch(truenasVirtDevicesProvider(instance.id));
    return [
      const SectionHeader.flush(title: 'Devices', showChevron: false),
      const SizedBox(height: AppSpacing.m),
      devices.when(
        loading: () => AppSkeleton.listRows(count: 3),
        error: (error, _) => InlineErrorRetry(
          message: sectionFailureMessage(
            ServiceKey.truenas,
            error,
            consequence: 'the devices are not shown',
          ),
          error: error,
          service: ServiceKey.truenas,
          onRetry: () =>
              ref.invalidate(truenasVirtDevicesProvider(instance.id)),
        ),
        data: (list) =>
            _DeviceRows(devices: list, empty: 'No devices.', describes: false),
      ),
    ];
  }

  List<Widget> _devices(
    BuildContext context, {
    required String title,
    required String empty,
    required List<TrueNasVirtDevice> devices,
  }) => [
    SectionHeader.flush(title: title, showChevron: false),
    const SizedBox(height: AppSpacing.m),
    _DeviceRows(devices: devices, empty: empty, describes: true),
  ];
}

/// What a running classic VM holds of the NAS's memory: libvirt's balloon, so
/// all of [TrueNasVirtInstance.memoryBytes] unless the VM may give some back.
/// It is not what the guest uses inside it, which TrueNAS does not say, and the
/// label does not claim it. Its own read: a figure that does not come is the
/// unknown dash, and the page stands without it.
class _MemoryUsed extends ConsumerWidget {
  const _MemoryUsed({required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final used = ref.watch(truenasVirtMemoryUsageProvider(id)).value;
    return TrueNasInfoRow(
      label: 'Memory held',
      value: used == null ? null : formatSize(used),
    );
  }
}

/// One card per device: its name, and what it is at the trailing edge.
/// [describes] adds the line under the name (a disk's bus, where a folder is
/// mounted), which Incus's rows do not draw.
class _DeviceRows extends StatelessWidget {
  const _DeviceRows({
    required this.devices,
    required this.empty,
    required this.describes,
  });

  final List<TrueNasVirtDevice> devices;
  final String empty;
  final bool describes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quiet = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    if (devices.isEmpty) {
      return AppCard.surfaceOutlined(
        child: Text(empty, style: theme.textTheme.bodySmall),
      );
    }
    return Column(
      spacing: describes ? AppSpacing.m : 0,
      children: [
        for (final device in devices)
          AppCard.surfaceOutlined(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.l,
              vertical: AppSpacing.m,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(device.name, style: theme.textTheme.bodyMedium),
                      if (describes && device.description.isNotEmpty)
                        Text(device.description, style: quiet),
                    ],
                  ),
                ),
                if (describes) const SizedBox(width: AppSpacing.l),
                Text(device.type, style: quiet),
              ],
            ),
          ),
      ],
    );
  }
}
