import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/providers/async_value_kept.dart';
import 'package:cupola/core/utils/byte_format.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/domain/pve_access.dart';
import 'package:cupola/features/proxmox/domain/pve_collection.dart';
import 'package:cupola/features/proxmox/domain/pve_form.dart';
import 'package:cupola/features/proxmox/domain/pve_guest_config.dart';
import 'package:cupola/features/proxmox/domain/pve_property.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_guest_specs.dart';
import 'package:cupola/features/proxmox/presentation/pve_collection_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_entries.dart';
import 'package:cupola/features/proxmox/presentation/pve_form_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_gate.dart';
import 'package:cupola/features/proxmox/presentation/pve_guest_commands.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/proxmox/presentation/pve_runner.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';

const _config = '/nodes/{node}/{kind}/{vmid}/config';

/// The settings of a guest from the one read both the guest's page and these
/// share.
AsyncValue<PveGuestConfig> _watchConfig(WidgetRef ref, PveGuest guest) => ref
    .watch(pveReadProvider(PveQuery('${guest.ref.path}/pending')))
    .whenDataKept(PveGuestConfig.fromPending);

/// The settings of a guest that are one for the whole machine.
List<PveSettings> pveHardwareSettings(PveGuestKind kind) {
  PveSettings group(String title, List<PveField> fields, String privilege) =>
      PveSettings(
        title: title,
        path: _config,
        form: PveForm(sections: [PveSection(title, fields)]),
        need: pveGuestNeed(privilege),
      );
  return kind == PveGuestKind.vm
      ? [
          group('Processor', pveCpuFields, 'VM.Config.CPU'),
          group('Memory', pveMemoryFields, 'VM.Config.Memory'),
          group('Machine and firmware', pveSystemFields, 'VM.Config.HWType'),
          group('Display', pveDisplayFields, 'VM.Config.HWType'),
        ]
      : [
          group(
            'Processor and memory',
            pveContainerResourceFields,
            'VM.Config.Memory',
          ),
          group('DNS', pveContainerDnsFields, 'VM.Config.Network'),
        ];
}

/// What a guest is made of: its processor and memory, its disks, its network
/// cards and the rest, each with what can be done to it.
class PveHardwarePage extends ConsumerWidget {
  const PveHardwarePage({super.key, required this.guest});

  final PveGuest guest;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final read = _watchConfig(ref, guest);
    final config = read.value;
    final isVm = guest.kind == PveGuestKind.vm;
    final scope = pveGuestScope(guest.ref);
    return PvePushedPage(
      title: 'Hardware',
      summary: Text(guest.name),
      onRefresh: () async => ref.invalidate(pveReadProvider),
      children: (context) => [
        if (read.hasError)
          PveFailure(
            error: read.error,
            consequence: config == null
                ? 'the hardware is not shown'
                : 'this is from the last read',
            onRetry: () => ref.invalidate(pveReadProvider),
          ),
        if (config == null && !read.hasError)
          const ListRowsShimmer(count: 6)
        else if (config != null) ...[
          PveCard(
            children: [
              for (final settings in pveHardwareSettings(guest.kind))
                PveEntryLine(
                  entry: settings,
                  scope: scope,
                  name: guest.name,
                  detail: _words(settings, config),
                ),
            ],
          ),
          PveHeading(isVm ? 'Disks and drives' : 'Disks'),
          _Devices(guest: guest, config: config, group: PveDeviceGroup.disks),
          _Adders(
            children: [
              if (isVm) ...[
                _AddButton(
                  guest: guest,
                  label: 'Add disk',
                  privilege: 'VM.Config.Disk',
                  form: () => pveAddDiskForm(config.keys),
                ),
                _AddButton(
                  guest: guest,
                  label: 'Add drive',
                  privilege: 'VM.Config.CDROM',
                  form: () => pveDriveForm(taken: config.keys),
                ),
              ] else if (pveFreeKey(config.keys, 'mp', 256) case final key?)
                _AddButton(
                  guest: guest,
                  label: 'Add mount point',
                  privilege: 'VM.Config.Disk',
                  form: () => pveAddMountForm(key),
                ),
            ],
          ),
          const PveHeading('Network cards'),
          _Devices(guest: guest, config: config, group: PveDeviceGroup.network),
          if (pveFreeKey(config.keys, 'net', 32) case final key?)
            _Adders(
              children: [
                _AddButton(
                  guest: guest,
                  label: 'Add network card',
                  privilege: 'VM.Config.Network',
                  form: () => pveNetForm(guest.kind, key),
                ),
              ],
            ),
          if (isVm ||
              pveDevicesIn(config, PveDeviceGroup.other).isNotEmpty) ...[
            const PveHeading('Other devices'),
            _Devices(guest: guest, config: config, group: PveDeviceGroup.other),
            if (isVm)
              _Adders(
                children: [
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(44, 44),
                      visualDensity: VisualDensity.standard,
                    ),
                    onPressed: () => _pickDevice(context, config),
                    child: const Text('Add device'),
                  ),
                ],
              ),
          ],
        ],
      ],
    );
  }

  static String? _words(PveSettings settings, PveGuestConfig config) {
    final row = config.next;
    return switch (settings.title) {
      'Processor' => pveProcessorWords(row),
      'Memory' => _memoryWords(row, usual: 512),
      'Processor and memory' => [
        if (intOrNull(row['cores']) case final cores?)
          '$cores ${cores == 1 ? 'core' : 'cores'}',
        _memoryWords(row, usual: 512),
      ].join(dotSeparator),
      'Machine and firmware' => [
        row['bios'] == 'ovmf' ? 'UEFI' : 'BIOS',
        ?pvePropertyParts('machine', pveSettingText(row['machine']))['type'],
      ].join(dotSeparator),
      'Display' =>
        pvePropertyParts('vga', pveSettingText(row['vga']))['type'] ??
            'Default',
      _ => null,
    };
  }

  static String _memoryWords(PveRow row, {required int usual}) => formatBytes(
    // Older releases keep it bare, newer ones as a part.
    (int.tryParse(
              pvePropertyParts(
                    'memory',
                    pveSettingText(row['memory']),
                  )['current'] ??
                  pveSettingText(row['memory']) ??
                  '',
            ) ??
            usual) *
        1024 *
        1024,
  );

  void _pickDevice(BuildContext context, PveGuestConfig config) =>
      pushPvePage<void>(
        context,
        (_) => _DevicePickPage(guest: guest, taken: config.keys),
      );
}

/// The form of a network card, a VM's or a container's.
PveForm pveNetForm(PveGuestKind kind, String key) => PveForm(
  sections: [
    PveSection(
      'Network card',
      kind == PveGuestKind.vm ? pveNetFields(key) : pveContainerNetFields(key),
    ),
  ],
);

/// The buttons under a card, for what can be added to it.
class _Adders extends StatelessWidget {
  const _Adders({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.m),
    child: Wrap(
      spacing: AppSpacing.m,
      runSpacing: AppSpacing.m,
      children: children,
    ),
  );
}

/// Opens the form that adds something to a guest. A VM makes a disk as a task;
/// a container answers when it is there.
class _AddButton extends ConsumerWidget {
  const _AddButton({
    required this.guest,
    required this.label,
    required this.privilege,
    required this.form,
  });

  final PveGuest guest;
  final String label;
  final String privilege;
  final PveForm Function() form;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PveActionButton(
    label: label,
    hold: _hold(ref, guest, privilege),
    onPressed: () => _openAdd(context, guest, label: label, form: form()),
  );
}

PveHold? _hold(WidgetRef ref, PveGuest guest, String privilege) => pveHoldFor(
  ref.watch(pveAccessProvider),
  verb: _addVerb(guest.kind),
  path: _config,
  need: pveGuestNeed(privilege),
  scope: pveGuestScope(guest.ref),
);

String _addVerb(PveGuestKind kind) => kind == PveGuestKind.vm ? 'POST' : 'PUT';

Future<bool?> _openAdd(
  BuildContext context,
  PveGuest guest, {
  required String label,
  required PveForm form,
}) => pushPvePage<bool>(
  context,
  (_) => PveFormPage(
    title: label,
    summary: guest.name,
    form: form,
    path: _config,
    verb: _addVerb(guest.kind),
    mode: PveFormMode.create,
    scope: pveGuestScope(guest.ref),
    submit: label,
    follow: PveFollow.wait,
    done: '${guest.name} has it now',
  ),
);

/// The devices of one card. One that changes when the guest starts again says
/// so.
class _Devices extends StatelessWidget {
  const _Devices({
    required this.guest,
    required this.config,
    required this.group,
  });

  final PveGuest guest;
  final PveGuestConfig config;
  final PveDeviceGroup group;

  @override
  Widget build(BuildContext context) {
    final keys = pveDevicesIn(config, group);
    return PveCard(
      children: [
        if (keys.isEmpty) const PveQuiet('None.'),
        for (final key in keys)
          PveLine(
            key: ValueKey(key),
            title: pveDeviceName(key, value: '${_valueOf(config, key)}'),
            detail: pveDeviceDetail(key, _valueOf(config, key)),
            machine: pveSettingFamily(key) == 'unused',
            tone: config.waiting.contains(key) ? StatusTone.info : null,
            state: !config.waiting.contains(key)
                ? null
                : !config.next.containsKey(key)
                ? 'Goes at a restart'
                : 'Waits for a restart',
            onTap: () => pushPvePage<void>(
              context,
              (_) => PveDevicePage(guest: guest, device: key),
            ),
          ),
      ],
    );
  }
}

Object? _valueOf(PveGuestConfig config, String key) =>
    config.next[key] ?? config.now[key];

/// What can still be added to a VM, one of each kind.
class _DevicePickPage extends ConsumerWidget {
  const _DevicePickPage({required this.guest, required this.taken});

  final PveGuest guest;
  final Set<String> taken;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PvePushedPage(
    title: 'Add device',
    summary: Text(guest.name),
    children: (context) => [
      PveCard(
        children: [
          for (final device in pveVmDevices)
            if (_freeKey(device) case final key?)
              PveLine(
                title: device.label,
                detail: device.detail,
                held: _hold(ref, guest, device.need) != null,
                onTap: () => ref.throughPveGate(
                  context,
                  _hold(ref, guest, device.need),
                  () async {
                    final navigator = Navigator.of(context);
                    final added = await _openAdd(
                      context,
                      guest,
                      label: 'Add ${_lower(device.label)}',
                      form: pveAddDeviceForm(device, key),
                    );
                    if ((added ?? false) && context.mounted) navigator.pop();
                  },
                ),
              ),
        ],
      ),
    ],
  );

  String? _freeKey(PveDevice device) => device.numbered
      ? pveFreeKey(taken, device.family, device.count)
      : taken.contains(device.family)
      ? null
      : device.family;

  /// `PCI device` keeps its capitals; `Serial port` does not.
  static String _lower(String label) {
    final first = label.split(' ').first;
    return first == first.toUpperCase()
        ? label
        : '${label[0].toLowerCase()}${label.substring(1)}';
  }
}

/// One device of a guest: what it is set to and what can be done to it.
class PveDevicePage extends ConsumerWidget {
  const PveDevicePage({super.key, required this.guest, required this.device});

  final PveGuest guest;

  /// `scsi0`, `net1`.
  final String device;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final read = _watchConfig(ref, guest);
    final config = read.value;
    final value = config == null ? null : _valueOf(config, device);
    final title = pveDeviceName(device, value: '${value ?? ''}');
    final kind = guest.kind;
    final scope = pveGuestScope(guest.ref);
    return PvePushedPage(
      title: title,
      summary: Text(guest.name),
      onRefresh: () async => ref.invalidate(pveReadProvider),
      children: (context) {
        if (config == null) {
          return [
            if (read.hasError)
              PveFailure(
                error: read.error,
                consequence: 'the device is not shown',
                onRetry: () => ref.invalidate(pveReadProvider),
              )
            else
              const ListRowsShimmer(count: 3),
          ];
        }
        if (value == null) {
          return const [PveQuiet('It is not there any more.')];
        }
        final form = pveDeviceForm(kind, device, value, config);
        final waits = config.waiting.contains(device);
        return [
          if (waits) ...[
            NoticeLine(
              tone: StatusTone.info,
              title: config.next.containsKey(device)
                  ? 'Its new settings wait for a restart'
                  : 'It goes when the guest restarts',
              sentence: switch (config.now[device]) {
                final now? => 'Until then: $now',
                null => null,
              },
            ),
            const SizedBox(height: AppSpacing.l),
          ],
          if (pveDiskFacts(device, value) case final facts
              when facts.isNotEmpty) ...[
            PveCard(
              children: [
                for (final MapEntry(:key, :value) in facts.entries)
                  PveFact(key, value),
              ],
            ),
            const SizedBox(height: AppSpacing.m),
          ],
          if (form != null) ...pveFactGroups(form, {device: value}),
          const SizedBox(height: AppSpacing.m),
          PveCard(
            children: [
              PveFact('As Proxmox writes it', '$value', machine: true),
            ],
          ),
          const SizedBox(height: AppSpacing.l),
          Wrap(
            spacing: AppSpacing.m,
            runSpacing: AppSpacing.m,
            children: [
              if (form != null && config.next.containsKey(device))
                PveActionButton(
                  label: pveIsDrive(device, value) ? 'Change disc' : 'Edit',
                  hold: pveHoldFor(
                    ref.watch(pveAccessProvider),
                    verb: 'PUT',
                    path: _config,
                    need: pveDeviceNeed(device, value),
                    scope: scope,
                  ),
                  onPressed: () => _edit(context, ref, config, form, title),
                ),
              if (pveSettingFamily(device) == 'unused')
                PveActionButton(
                  label: 'Attach disk',
                  hold: _hold(ref, guest, 'VM.Config.Disk'),
                  onPressed: () async {
                    final navigator = Navigator.of(context);
                    final done = await _openAdd(
                      context,
                      guest,
                      label: 'Attach disk',
                      form: pveAttachForm(kind, '$value', config.keys),
                    );
                    if ((done ?? false) && context.mounted) navigator.pop();
                  },
                ),
              for (final command in pveDeviceCommands(
                kind,
                device,
                value,
                waits: waits,
              ))
                PveActionButton(
                  label: command.label,
                  hold: pveHoldForCommand(
                    ref.watch(pveAccessProvider),
                    command,
                    scope,
                  ),
                  onPressed: () => runPveCommand(
                    context,
                    ref,
                    command,
                    scope: scope,
                    name: device,
                  ),
                ),
            ],
          ),
        ];
      },
    );
  }

  void _edit(
    BuildContext context,
    WidgetRef ref,
    PveGuestConfig config,
    PveForm form,
    String title,
  ) {
    // Changing a disc is picking another one: there is nothing to compare.
    final isDrive = pveIsDrive(device, _valueOf(config, device));
    pushPvePage<bool>(
      context,
      (_) => PveFormPage(
        title: isDrive ? 'Change disc' : title,
        summary: guest.name,
        form: form,
        path: _config,
        verb: isDrive ? _addVerb(guest.kind) : 'PUT',
        mode: isDrive ? PveFormMode.command : PveFormMode.edit,
        row: isDrive ? const {} : config.next,
        scope: pveGuestScope(guest.ref),
        submit: isDrive ? 'Change disc' : 'Save',
        follow: isDrive ? PveFollow.wait : PveFollow.none,
        done: isDrive ? 'Disc changed' : '$title saved',
        reread: isDrive
            ? null
            : () async => PveGuestConfig.fromPending(
                await ref
                    .read(pveClientProvider)
                    .read('${guest.ref.path}/pending'),
              ).next,
      ),
    );
  }
}

/// The form of a device that is there, or null for one nothing can be said of.
PveForm? pveDeviceForm(
  PveGuestKind kind,
  String key,
  Object? value,
  PveGuestConfig config,
) {
  final family = pveSettingFamily(key);
  if (family == 'unused' || family == 'dev' || family == 'parallel') {
    return null;
  }
  if (pveIsDrive(key, value)) return pveDriveForm(taken: config.keys, key: key);
  if (pveIsDiskKey(key)) {
    return PveForm(
      sections: [
        PveSection('Disk', pveDiskFields(key)),
        PveSection('Limits', pveDiskLimitFields(key)),
      ],
    );
  }
  if (family == 'net') return pveNetForm(kind, key);
  if (key == 'rootfs' || family == 'mp') {
    return PveForm(sections: [PveSection('Disk', pveMountFields(key))]);
  }
  final device = pveDeviceOf(key);
  return device == null
      ? null
      : PveForm(sections: [PveSection(device.label, device.fields(key))]);
}

/// The privilege a device is changed with.
PveNeed pveDeviceNeed(String key, Object? value) => pveGuestNeed(
  pveIsDrive(key, value)
      ? 'VM.Config.CDROM'
      : pveDeviceGroupOf(key) == PveDeviceGroup.disks
      ? 'VM.Config.Disk'
      : pveSettingFamily(key) == 'net'
      ? 'VM.Config.Network'
      : pveDeviceOf(key)?.need ?? 'VM.Config.HWType',
);

/// What can be done to a device beside editing it.
List<PveCommand> pveDeviceCommands(
  PveGuestKind kind,
  String key,
  Object? value, {
  required bool waits,
}) {
  final family = pveSettingFamily(key);
  final isVm = kind == PveGuestKind.vm;
  final undo = [if (waits) pveRevertCommand(key)];
  if (family == 'unused') return [...undo, pveDeleteDiskCommand(kind, key)];
  final isDisk =
      pveIsDiskKey(key) && !pveIsDrive(key, value) ||
      key == 'rootfs' ||
      family == 'mp';
  if (isDisk) {
    return [
      ...undo,
      pveResizeDiskCommand(kind, key),
      pveMoveDiskCommand(kind, key),
      // The root of a container is the container.
      if (key != 'rootfs') ...[
        pveReassignDiskCommand(kind, key),
        pveDetachDiskCommand(kind, key),
        // A container's has to be detached first.
        if (isVm) pveDeleteDiskCommand(kind, key),
      ],
    ];
  }
  return [
    ...undo,
    if (family == 'efidisk' || family == 'tpmstate')
      pveMoveDiskCommand(kind, key),
    pveRemoveDeviceCommand(
      pveIsDrive(key, value)
          ? 'drive'
          : family == 'net'
          ? 'network card'
          : 'device',
      key,
      need: pveDeviceNeed(key, value),
    ),
  ];
}
