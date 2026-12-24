/// VMs and containers: creating them, their devices, their options, and the
/// commands that copy, move and delete them.
library;

import 'dart:convert';

import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/domain/pve_access.dart';
import 'package:cupola/features/proxmox/domain/pve_collection.dart';
import 'package:cupola/features/proxmox/domain/pve_form.dart';
import 'package:cupola/features/proxmox/domain/pve_property.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_sources.dart';

PveNeed pveGuestNeed(String privilege) =>
    PveNeed(const ['/vms/{vmid}'], [privilege]);

// ─── Shared fields ──────────────────────────────────────────────────────────

const pveOsTypes = [
  PveOption('l26', 'Linux'),
  PveOption('win11', 'Windows 11, 2022, 2025'),
  PveOption('win10', 'Windows 10, 2016, 2019'),
  PveOption('win8', 'Windows 8, 2012'),
  PveOption('win7', 'Windows 7, 2008 R2'),
  PveOption('w2k8', 'Windows Vista, 2008'),
  PveOption('wvista', 'Windows Vista'),
  PveOption('w2k3', 'Windows 2003'),
  PveOption('wxp', 'Windows XP'),
  PveOption('w2k', 'Windows 2000'),
  PveOption('solaris', 'Solaris'),
  PveOption('l24', 'Linux 2.4'),
  PveOption('other', 'Something else'),
];

const _tags = PveText(
  'tags',
  'Tags',
  hint: 'home;prod',
  help: 'With a semicolon between them.',
);

/// The order guests start in, which VMs and containers write the same way.
const List<PveField> pveStartFields = [
  PveFlag('onboot', 'Start with the node'),
  PveNumber(
    'startup',
    'Order',
    part: 'order',
    min: 0,
    hint: 'After the ones that have one',
    help: 'The lowest starts first and shuts down last.',
  ),
  PveNumber(
    'startup',
    'Wait after starting it',
    part: 'up',
    min: 0,
    unit: 'seconds',
  ),
  PveNumber(
    'startup',
    'Wait for it to shut down',
    part: 'down',
    min: 0,
    unit: 'seconds',
    hint: '180',
  ),
];

// ─── VM hardware ────────────────────────────────────────────────────────────

const List<PveField> pveCpuFields = [
  PveNumber('sockets', 'Sockets', min: 1, hint: '1', initial: '1'),
  PveNumber('cores', 'Cores', min: 1, hint: '1', initial: '2'),
  PveChoice(
    'cpu',
    'Type',
    part: 'cputype',
    source: PveSource(
      '/nodes/{node}/capabilities/qemu/cpu',
      value: 'name',
      detail: 'vendor',
    ),
    open: true,
    initial: 'x86-64-v2-AES',
    unset: 'kvm64',
    help: 'host is the fastest, and ties the VM to nodes with the same CPU.',
  ),
  PveNumber(
    'vcpus',
    'Virtual CPUs in use',
    min: 1,
    hint: 'All of them',
    advanced: true,
    help: 'Fewer than sockets by cores, to add more while it runs.',
  ),
  PveNumber(
    'cpulimit',
    'CPU limit',
    min: 0,
    max: 128,
    decimal: true,
    hint: 'No limit',
    help: 'In cores: 2 is two whole ones.',
    advanced: true,
  ),
  PveNumber(
    'cpuunits',
    'CPU priority',
    min: 1,
    max: 262144,
    hint: '100',
    advanced: true,
  ),
  PveFlag('numa', 'NUMA', advanced: true),
  PveText(
    'cpu',
    'Flags',
    part: 'flags',
    hint: '+aes;-pcid',
    help: 'A plus adds one and a minus takes it away.',
    advanced: true,
  ),
  PveFlag('cpu', 'Hide that it is virtual', part: 'hidden', advanced: true),
  PveText('cpu', 'Hyper-V vendor ID', part: 'hv-vendor-id', advanced: true),
  PveText(
    'cpu',
    'Reported model',
    part: 'reported-model',
    advanced: true,
    hint: 'kvm64',
  ),
  PveText(
    'cpu',
    'Address bits',
    part: 'phys-bits',
    hint: 'host',
    advanced: true,
  ),
  PveNumber(
    'cpu',
    'Address bits the guest uses',
    part: 'guest-phys-bits',
    min: 32,
    max: 64,
    advanced: true,
  ),
  PveNumber('cpu', 'CPUID level', part: 'level', min: 0, advanced: true),
];

const List<PveField> pveMemoryFields = [
  PveNumber(
    'memory',
    'Memory',
    required: true,
    min: 16,
    unit: 'MiB',
    initial: '2048',
  ),
  PveNumber(
    'balloon',
    'Can go down to',
    min: 0,
    unit: 'MiB',
    hint: 'The same as Memory',
    help: 'When the node is short of memory. 0 turns the balloon off.',
  ),
  PveNumber(
    'shares',
    'Memory priority',
    min: 0,
    max: 50000,
    hint: '1000',
    advanced: true,
  ),
  PveFlag(
    'allow-ksm',
    'Share equal pages with other guests',
    fallback: true,
    advanced: true,
  ),
];

const List<PveField> pveSystemFields = [
  PveChoice(
    'bios',
    'Firmware',
    fallback: 'seabios',
    options: [PveOption('seabios', 'SeaBIOS'), PveOption('ovmf', 'UEFI')],
    consequence:
        'A system installed with one firmware does not start with the other.',
  ),
  PveChoice(
    'machine',
    'Machine',
    part: 'type',
    unset: 'i440fx',
    open: true,
    options: [PveOption('pc', 'i440fx'), PveOption('q35')],
    help: 'q35 is needed to give it PCI Express devices.',
  ),
  PveChoice(
    'machine',
    'Virtual IOMMU',
    part: 'viommu',
    unset: 'None',
    options: [PveOption('intel', 'Intel'), PveOption('virtio', 'VirtIO')],
    advanced: true,
  ),
  PveNumber(
    'machine',
    'IOMMU address width',
    part: 'aw-bits',
    min: 32,
    max: 64,
    advanced: true,
  ),
  PveFlag('machine', 'S3 sleep', part: 'enable-s3', advanced: true),
  PveFlag('machine', 'S4 sleep', part: 'enable-s4', advanced: true),
  PveChoice(
    'scsihw',
    'SCSI controller',
    fallback: 'lsi',
    initial: 'virtio-scsi-single',
    options: [
      PveOption('virtio-scsi-single', 'VirtIO SCSI, one for each disk'),
      PveOption('virtio-scsi-pci', 'VirtIO SCSI'),
      PveOption('lsi', 'LSI 53C895A'),
      PveOption('lsi53c810', 'LSI 53C810'),
      PveOption('megasas', 'MegaRAID SAS'),
      PveOption('pvscsi', 'VMware PVSCSI'),
    ],
    consequence:
        'A system without the driver for the new controller does not start.',
  ),
];

const List<PveField> pveDisplayFields = [
  PveChoice(
    'vga',
    'Display',
    part: 'type',
    fallback: 'std',
    options: [
      PveOption('std', 'Standard VGA'),
      PveOption('virtio', 'VirtIO'),
      PveOption('virtio-gl', 'VirtIO with 3D'),
      PveOption('qxl', 'SPICE'),
      PveOption('qxl2', 'SPICE, 2 screens'),
      PveOption('qxl3', 'SPICE, 3 screens'),
      PveOption('qxl4', 'SPICE, 4 screens'),
      PveOption('vmware', 'VMware'),
      PveOption('cirrus', 'Cirrus'),
      PveOption('serial0', 'Serial port 0'),
      PveOption('serial1', 'Serial port 1'),
      PveOption('serial2', 'Serial port 2'),
      PveOption('serial3', 'Serial port 3'),
      PveOption('none', 'None'),
    ],
    help: 'With a serial port, the text console works too.',
  ),
  PveNumber(
    'vga',
    'Video memory',
    part: 'memory',
    min: 4,
    max: 512,
    unit: 'MiB',
    hint: 'The usual for its type',
  ),
  PveChoice(
    'vga',
    'Clipboard',
    part: 'clipboard',
    unset: 'SPICE',
    options: [PveOption('vnc', 'VNC')],
    advanced: true,
  ),
];

/// The bus a disk is on, with the numbers each has.
const kPveDiskBuses = {'scsi': 31, 'virtio': 16, 'sata': 6, 'ide': 4};
const pveDiskBusTypes = [
  PveType('scsi', 'SCSI', 'The one to pick, unless you know why not'),
  PveType('virtio', 'VirtIO Block'),
  PveType('sata', 'SATA', 'For systems without VirtIO drivers'),
  PveType('ide', 'IDE', 'For very old systems'),
];

bool pveIsDiskKey(String key) =>
    kPveDiskBuses.containsKey(pveSettingFamily(key)) &&
    pveSettingNumber(key) != null;

/// The first free number of a numbered setting, or null with none left.
String? pveFreeKey(Iterable<String> taken, String family, int count) {
  for (var number = 0; number < count; number++) {
    if (!taken.contains('$family$number')) return '$family$number';
  }
  return null;
}

/// How a disk behaves, under [key]: `scsi0`, or `disk` for one that has no
/// number yet.
List<PveField> pveDiskFields(String key, {bool cdrom = false}) => [
  PveChoice(
    key,
    'Cache',
    part: 'cache',
    fallback: 'none',
    options: const [
      PveOption('none', 'None'),
      PveOption('directsync', 'Direct sync'),
      PveOption('writethrough', 'Write through'),
      PveOption('writeback', 'Write back'),
      PveOption('unsafe', 'Write back, unsafe'),
    ],
    consequence:
        'With write back, a power cut can lose what the guest thinks it '
        'wrote.',
  ),
  PveFlag(
    key,
    'Discard',
    part: 'discard',
    yes: 'on',
    no: 'ignore',
    help: 'Gives back to the storage the space the guest frees.',
  ),
  PveFlag(
    key,
    'Shown as an SSD',
    part: 'ssd',
    types: const ['scsi', 'sata', 'ide'],
  ),
  PveFlag(key, 'I/O thread', part: 'iothread', types: const ['scsi', 'virtio']),
  PveFlag(key, 'In the backups', part: 'backup', fallback: true),
  PveFlag(
    key,
    'Read only',
    part: 'ro',
    types: const ['scsi', 'virtio'],
    advanced: true,
  ),
  PveFlag(
    key,
    'Skip in replication',
    part: 'replicate',
    inverted: true,
    fallback: true,
    advanced: true,
  ),
  PveChoice(
    key,
    'Asynchronous I/O',
    part: 'aio',
    unset: 'Automatic',
    advanced: true,
    options: const [
      PveOption('io_uring'),
      PveOption('native'),
      PveOption('threads'),
    ],
  ),
  PveText(key, 'Serial number', part: 'serial', advanced: true),
  PveText(
    key,
    'World Wide Name',
    part: 'wwn',
    types: const ['scsi', 'sata', 'ide'],
    advanced: true,
  ),
  PveText(key, 'Vendor', part: 'vendor', types: const ['scsi'], advanced: true),
  PveText(
    key,
    'Product',
    part: 'product',
    types: const ['scsi'],
    advanced: true,
  ),
  PveText(key, 'Model', part: 'model', types: const ['ide'], advanced: true),
  PveNumber(
    key,
    'Queues',
    part: 'queues',
    types: const ['scsi'],
    min: 2,
    advanced: true,
  ),
  PveFlag(
    key,
    'Pass SCSI commands through',
    part: 'scsiblock',
    types: const ['scsi'],
    advanced: true,
  ),
  PveFlag(key, 'On every node', part: 'shared', advanced: true),
  PveFlag(
    key,
    'Throw changes away',
    part: 'snapshot',
    advanced: true,
    help: 'What the guest writes is lost when it stops.',
  ),
  PveFlag(
    key,
    'Notice zeros',
    part: 'detect_zeroes',
    fallback: true,
    advanced: true,
  ),
  PveChoice(
    key,
    'When a read fails',
    part: 'rerror',
    unset: 'The usual',
    advanced: true,
    options: const [
      PveOption('ignore', 'Go on'),
      PveOption('report', 'Tell the guest'),
      PveOption('stop', 'Freeze the VM'),
    ],
  ),
  PveChoice(
    key,
    'When a write fails',
    part: 'werror',
    unset: 'The usual',
    advanced: true,
    options: const [
      PveOption('enospc', 'Freeze it when the space is over'),
      PveOption('ignore', 'Go on'),
      PveOption('report', 'Tell the guest'),
      PveOption('stop', 'Freeze the VM'),
    ],
  ),
];

/// The limits of a disk, which take a page of their own.
List<PveField> pveDiskLimitFields(String key) => [
  for (final (part, label) in const [
    ('mbps_rd', 'Reading'),
    ('mbps_wr', 'Writing'),
    ('mbps', 'Both together'),
    ('mbps_rd_max', 'Reading, in a burst'),
    ('mbps_wr_max', 'Writing, in a burst'),
    ('mbps_max', 'Both together, in a burst'),
  ])
    PveNumber(
      key,
      label,
      part: part,
      min: 0,
      decimal: true,
      unit: 'MB/s',
      hint: 'No limit',
      advanced: true,
    ),
  for (final (part, label) in const [
    ('iops_rd', 'Reads'),
    ('iops_wr', 'Writes'),
    ('iops', 'Both together'),
    ('iops_rd_max', 'Reads, in a burst'),
    ('iops_wr_max', 'Writes, in a burst'),
    ('iops_max', 'Both together, in a burst'),
  ])
    PveNumber(
      key,
      label,
      part: part,
      min: 0,
      unit: 'a second',
      hint: 'No limit',
      advanced: true,
    ),
  for (final (part, label) in const [
    ('bps_rd_max_length', 'Reading burst lasts'),
    ('bps_wr_max_length', 'Writing burst lasts'),
    ('bps_max_length', 'Burst of both lasts'),
    ('iops_rd_max_length', 'Burst of reads lasts'),
    ('iops_wr_max_length', 'Burst of writes lasts'),
    ('iops_max_length', 'Burst of operations lasts'),
  ])
    PveNumber(
      key,
      label,
      part: part,
      min: 1,
      unit: 'seconds',
      hint: '1',
      advanced: true,
    ),
];

/// A network card of a VM.
List<PveField> pveNetFields(String key) => [
  PveChoice(
    key,
    'Bridge',
    part: 'bridge',
    source: pveBridges,
    open: true,
    unset: 'None: the node routes it (NAT)',
  ),
  PveChoice(
    key,
    'Model',
    part: 'model',
    required: true,
    initial: 'virtio',
    options: const [
      PveOption('virtio', 'VirtIO'),
      PveOption('e1000e', 'Intel E1000E'),
      PveOption('e1000', 'Intel E1000'),
      PveOption('rtl8139', 'Realtek RTL8139'),
      PveOption('vmxnet3', 'VMware vmxnet3'),
      PveOption('e1000-82540em', 'Intel 82540EM'),
      PveOption('e1000-82544gc', 'Intel 82544GC'),
      PveOption('e1000-82545em', 'Intel 82545EM'),
      PveOption('i82551', 'Intel 82551'),
      PveOption('i82557b', 'Intel 82557B'),
      PveOption('i82559er', 'Intel 82559ER'),
      PveOption('ne2k_isa', 'NE2000 (ISA)'),
      PveOption('ne2k_pci', 'NE2000 (PCI)'),
      PveOption('pcnet', 'AMD PCnet'),
    ],
  ),
  PveNumber(key, 'VLAN', part: 'tag', min: 1, max: 4094, hint: 'None'),
  PveFlag(key, 'Firewall', part: 'firewall', initial: '1'),
  PveText(
    key,
    'MAC address',
    part: 'macaddr',
    unsetWords: 'A new one',
    pattern: r'^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$',
    patternWords: 'Six pairs, such as BC:24:11:2E:6F:01',
  ),
  PveFlag(key, 'Unplugged', part: 'link_down'),
  PveNumber(
    key,
    'Speed limit',
    part: 'rate',
    min: 0,
    decimal: true,
    unit: 'MB/s',
    hint: 'No limit',
    advanced: true,
  ),
  PveNumber(
    key,
    'MTU',
    part: 'mtu',
    min: 1,
    max: 65520,
    advanced: true,
    help: '1 takes the one of the bridge.',
  ),
  PveNumber(key, 'Queues', part: 'queues', min: 0, max: 64, advanced: true),
  PveText(
    key,
    'VLANs it can use',
    part: 'trunks',
    hint: '10;20;30',
    advanced: true,
  ),
  PveFlag(
    key,
    'Tunnel offload of the node',
    part: 'host-tunnel',
    advanced: true,
  ),
];

/// One of the other things that can be in a VM.
class PveDevice {
  const PveDevice(
    this.family,
    this.label, {
    required this.count,
    required this.fields,
    this.detail,
    this.need = 'VM.Config.HWType',
    this.numbered = true,
  });

  /// `usb` for `usb0`.
  final String family;
  final String label;
  final String? detail;

  /// How many there can be.
  final int count;
  final List<PveField> Function(String key) fields;
  final String need;

  /// Whether the setting has a number at all.
  final bool numbered;
}

const _diskNeed = 'VM.Config.Disk';

/// What can be added to a VM beside its disks, drives and network cards.
final List<PveDevice> pveVmDevices = [
  PveDevice(
    'hostpci',
    'PCI device',
    detail: 'A card of the node, such as a GPU',
    count: 16,
    fields: (key) => [
      PveChoice(
        key,
        'Device',
        part: 'mapping',
        required: true,
        source: const PveSource(
          '/cluster/mapping/pci',
          value: 'id',
          detail: 'description',
        ),
        help:
            'From the PCI devices mapped in the datacenter. Proxmox takes one '
            'without a mapping only from root@pam.',
      ),
      PveFlag(key, 'PCI Express', part: 'pcie', help: 'Needs a q35 machine.'),
      PveFlag(key, 'The VM\'s main display', part: 'x-vga'),
      PveFlag(key, 'Show its ROM', part: 'rombar', fallback: true),
      PveText(key, 'Mediated device', part: 'mdev', hint: 'nvidia-47'),
      PveText(key, 'ROM file', part: 'romfile', advanced: true),
      PveChoice(
        key,
        'Driver on the node',
        part: 'driver',
        fallback: 'vfio',
        advanced: true,
        options: const [
          PveOption('vfio', 'VFIO'),
          PveOption('keep', 'Keep the one it has'),
        ],
      ),
      PveFlag(key, 'Older Intel graphics', part: 'legacy-igd', advanced: true),
      for (final (part, label) in const [
        ('vendor-id', 'Vendor ID to show'),
        ('device-id', 'Device ID to show'),
        ('sub-vendor-id', 'Subsystem vendor ID to show'),
        ('sub-device-id', 'Subsystem device ID to show'),
      ])
        PveText(key, label, part: part, hint: '0x10de', advanced: true),
    ],
  ),
  PveDevice(
    'usb',
    'USB device',
    count: 14,
    fields: (key) => [
      PveChoice(
        ':usb',
        'Device',
        initial: 'mapping',
        options: const [
          PveOption('mapping', 'One mapped in the datacenter'),
          PveOption('spice', 'A SPICE port'),
        ],
        on: PveOn.create,
      ),
      PveChoice(
        key,
        'Mapping',
        part: 'mapping',
        required: true,
        when: const PveWhen(':usb', ['mapping']),
        source: const PveSource(
          '/cluster/mapping/usb',
          value: 'id',
          detail: 'description',
        ),
        help: 'Proxmox takes one without a mapping only from root@pam.',
      ),
      PveFlag(key, 'USB 3', part: 'usb3'),
    ],
  ),
  PveDevice(
    'efidisk',
    'EFI disk',
    detail: 'Where the UEFI firmware keeps its settings',
    count: 1,
    need: _diskNeed,
    fields: (key) => [
      ..._newDisk(key, sized: false),
      PveChoice(
        key,
        'Type',
        part: 'efitype',
        on: PveOn.create,
        initial: '4m',
        options: const [
          PveOption('4m', '4\u00A0MB'),
          PveOption('2m', '2\u00A0MB', 'For VMs made before 2021'),
        ],
      ),
      PveFlag(
        key,
        'Secure Boot, with the usual keys',
        part: 'pre-enrolled-keys',
        on: PveOn.create,
        initial: '1',
      ),
    ],
  ),
  PveDevice(
    'tpmstate',
    'TPM',
    detail: 'Windows 11 needs one',
    count: 1,
    need: _diskNeed,
    fields: (key) => [
      ..._newDisk(key, sized: false),
      PveChoice(
        key,
        'Version',
        part: 'version',
        on: PveOn.create,
        initial: 'v2.0',
        options: const [PveOption('v2.0', '2.0'), PveOption('v1.2', '1.2')],
      ),
    ],
  ),
  PveDevice(
    'serial',
    'Serial port',
    detail: 'For the text console',
    count: 4,
    fields: (key) => [
      PveChoice(
        key,
        'Goes to',
        required: true,
        initial: 'socket',
        options: const [PveOption('socket', 'The console')],
      ),
    ],
  ),
  PveDevice(
    'audio',
    'Audio device',
    count: 1,
    fields: (key) => [
      PveChoice(
        key,
        'Device',
        part: 'device',
        required: true,
        initial: 'ich9-intel-hda',
        options: const [
          PveOption('ich9-intel-hda', 'Intel HDA (ICH9)'),
          PveOption('intel-hda', 'Intel HDA'),
          PveOption('AC97'),
        ],
      ),
      PveChoice(
        key,
        'Heard through',
        part: 'driver',
        fallback: 'spice',
        options: const [
          PveOption('spice', 'SPICE'),
          PveOption('none', 'Nothing'),
        ],
      ),
    ],
  ),
  PveDevice(
    'rng',
    'Random numbers',
    detail: 'Of the node, for a guest that waits for them',
    count: 1,
    fields: (key) => [
      PveChoice(
        key,
        'Source',
        part: 'source',
        required: true,
        initial: '/dev/urandom',
        options: const [
          PveOption('/dev/urandom'),
          PveOption('/dev/random'),
          PveOption('/dev/hwrng'),
        ],
      ),
      PveNumber(key, 'Bytes at most', part: 'max_bytes', min: 0, hint: '1024'),
      PveNumber(
        key,
        'In every',
        part: 'period',
        min: 0,
        unit: 'ms',
        hint: '1000\u00A0ms',
      ),
    ],
  ),
  PveDevice(
    'virtiofs',
    'Shared folder',
    detail: 'A folder of the node, mapped in the datacenter',
    count: 10,
    fields: (key) => [
      PveChoice(
        key,
        'Folder',
        part: 'dirid',
        required: true,
        source: const PveSource(
          '/cluster/mapping/dir',
          value: 'id',
          detail: 'description',
        ),
      ),
      PveChoice(
        key,
        'Cache',
        part: 'cache',
        fallback: 'auto',
        options: const [
          PveOption('auto', 'Automatic'),
          PveOption('always', 'Always'),
          PveOption('metadata', 'Only the metadata'),
          PveOption('never', 'Never'),
        ],
      ),
      PveFlag(key, 'Direct I/O', part: 'direct-io'),
      PveFlag(key, 'Extended attributes', part: 'expose-xattr'),
      PveFlag(key, 'ACLs', part: 'expose-acl'),
    ],
  ),
  PveDevice(
    'watchdog',
    'Watchdog',
    detail: 'Acts when the guest hangs',
    count: 1,
    numbered: false,
    fields: (key) => [
      PveChoice(
        key,
        'Model',
        part: 'model',
        fallback: 'i6300esb',
        initial: 'i6300esb',
        options: const [
          PveOption('i6300esb', 'Intel 6300ESB'),
          PveOption('ib700', 'iBASE 700'),
        ],
      ),
      PveChoice(
        key,
        'When it hangs',
        part: 'action',
        initial: 'reset',
        options: const [
          PveOption('reset', 'Reset it'),
          PveOption('shutdown', 'Shut it down'),
          PveOption('poweroff', 'Cut its power'),
          PveOption('pause', 'Freeze it'),
          PveOption('debug', 'Only say so in the log'),
          PveOption('none', 'Nothing'),
        ],
      ),
    ],
  ),
  PveDevice(
    'numa',
    'NUMA node',
    count: 8,
    fields: (key) => [
      PveText(key, 'CPUs', part: 'cpus', required: true, hint: '0-3'),
      PveNumber(
        key,
        'Memory',
        part: 'memory',
        unit: 'MiB',
        min: 0,
        decimal: true,
      ),
      PveText(key, 'Nodes of the machine', part: 'hostnodes', hint: '0'),
      PveChoice(
        key,
        'Policy',
        part: 'policy',
        options: const [
          PveOption('preferred', 'Preferred'),
          PveOption('bind', 'Only there'),
          PveOption('interleave', 'Spread'),
        ],
      ),
    ],
  ),
];

/// The questions a disk that does not exist yet asks: which storage, how big.
List<PveField> _newDisk(
  String key, {
  bool sized = true,
  String content = 'images',
  String size = '32',
  bool advancedFormat = true,
}) => [
  PveChoice(
    ':$key.storage',
    'Storage',
    required: true,
    on: PveOn.create,
    source: pveStoragesFor(content),
  ),
  if (sized)
    PveNumber(
      ':$key.size',
      'Size',
      required: true,
      on: PveOn.create,
      min: 0.001,
      decimal: true,
      unit: 'GiB',
      initial: size,
    ),
  if (advancedFormat)
    PveChoice(
      key,
      'Format',
      part: 'format',
      on: PveOn.create,
      unset: 'The usual for the storage',
      options: const [PveOption('raw'), PveOption('qcow2'), PveOption('vmdk')],
      advanced: true,
      help: 'Only a storage of files has a choice.',
    ),
];

/// `local-lvm:32,ssd=1`: how a new disk is asked for. [rest] are the parts the
/// form already put together.
String pveDiskToMake(String storage, String size, [Object? rest]) =>
    ['$storage:$size', if (rest != null && '$rest' != '') '$rest'].join(',');

/// Turns `:key.storage` and `:key.size` into the volume of [key].
Map<String, Object?> pveComposeDisk(
  Map<String, Object?> body,
  PveValues values,
  String key, {
  String? as,
  String fixedSize = '1',
}) {
  final storage = values[':$key.storage'];
  final rest = body[key];
  final out = {...body}..remove(key);
  if (storage == null || storage.isEmpty) return out;
  out[as ?? key] = pveDiskToMake(
    storage,
    values[':$key.size']?.trim() ?? fixedSize,
    rest,
  );
  return out;
}

/// Adding a disk to a VM. Its bus is the type of the form, and [taken] the
/// settings the VM has.
PveForm pveAddDiskForm(Iterable<String> taken) => PveForm(
  types: pveDiskBusTypes,
  sendsType: false,
  sections: [
    PveSection('Disk', [
      const PveChoice(
        ':source',
        'Start from',
        initial: 'new',
        options: [
          PveOption('new', 'An empty disk'),
          PveOption('import', 'A disk image'),
        ],
      ),
      ..._newDisk('disk', advancedFormat: false).map(
        (field) => switch (field) {
          final PveNumber size => PveNumber(
            size.key,
            size.label,
            required: true,
            on: size.on,
            min: size.min,
            decimal: true,
            unit: size.unit,
            initial: size.initial,
            when: const PveWhen(':source', ['new']),
          ),
          _ => field,
        },
      ),
      const PveChoice(
        ':import',
        'Disk image',
        required: true,
        source: PveSource.volumes('import'),
        when: PveWhen(':source', ['import']),
      ),
      ...pveDiskFields('disk'),
    ]),
  ],
  compose: (body, values, {required creating}) {
    final bus = values[':type'] ?? 'scsi';
    final key = pveFreeKey(taken, bus, kPveDiskBuses[bus]!) ?? '${bus}0';
    if (values[':source'] == 'import') {
      final rest = body['disk'];
      return {...body}
        ..remove('disk')
        ..[key] = [
          '${values[':disk.storage']}:0',
          'import-from=${values[':import']}',
          if (rest != null) '$rest',
        ].join(',');
    }
    return pveComposeDisk(body, values, 'disk', as: key);
  },
);

/// The disc in a drive, or the drive itself.
PveForm pveDriveForm({required Iterable<String> taken, String? key}) => PveForm(
  sections: [
    PveSection('Drive', [
      const PveChoice(
        ':disc',
        'In it',
        initial: 'iso',
        options: [
          PveOption('iso', 'An ISO image'),
          PveOption('none', 'Nothing'),
          PveOption('cdrom', 'The drive of the node'),
          PveOption('cloudinit', 'The cloud-init settings'),
        ],
      ),
      const PveChoice(
        ':iso',
        'ISO image',
        required: true,
        source: PveSource.volumes('iso'),
        when: PveWhen(':disc', ['iso']),
      ),
      PveChoice(
        ':storage',
        'Storage',
        required: true,
        source: pveStoragesFor('images'),
        when: const PveWhen(':disc', ['cloudinit']),
      ),
    ]),
  ],
  compose: (body, values, {required creating}) => {
    ...body,
    key ?? pveFreeDrive(taken): switch (values[':disc']) {
      'none' => 'none,media=cdrom',
      'cdrom' => 'cdrom,media=cdrom',
      'cloudinit' => '${values[':storage']}:cloudinit',
      _ => '${values[':iso']},media=cdrom',
    },
  },
);

/// Where a new CD drive goes: `ide2` as Proxmox itself does, or the first free
/// slot.
String pveFreeDrive(Iterable<String> taken) {
  if (!taken.contains('ide2')) return 'ide2';
  return pveFreeKey(taken, 'ide', 4) ??
      pveFreeKey(taken, 'sata', 6) ??
      pveFreeKey(taken, 'scsi', 31) ??
      'ide2';
}

/// Adding one of [pveVmDevices].
PveForm pveAddDeviceForm(PveDevice device, String key) => PveForm(
  sections: [PveSection(device.label, device.fields(key))],
  compose: (body, values, {required creating}) => switch (device.family) {
    'efidisk' || 'tpmstate' => pveComposeDisk(body, values, key),
    'usb' when values[':usb'] == 'spice' => {
      ...body,
      key: 'spice${'${body[key] ?? ''}'.contains('usb3=1') ? ',usb3=1' : ''}',
    },
    _ => body,
  },
);

/// The name of a device a person reads: `Disk scsi0`, `Network card net0`.
String pveDeviceName(String key, {String? value}) {
  final family = pveSettingFamily(key);
  if (pveIsDiskKey(key)) {
    final text = value ?? '';
    if (text.contains('cloudinit')) return 'Cloud-init drive $key';
    if (text.contains('media=cdrom')) return 'CD drive $key';
    return 'Disk $key';
  }
  final device = pveVmDevices
      .where((device) => device.family == family)
      .firstOrNull;
  return switch (family) {
    'net' => 'Network card $key',
    'unused' => 'Unused disk $key',
    'rootfs' => 'Root disk',
    'mp' => 'Mount point $key',
    'dev' => 'Device $key',
    'parallel' => 'Parallel port $key',
    _ when device != null =>
      device.count > 1 ? '${device.label} $key' : device.label,
    _ => key,
  };
}

/// What a person calls a setting of a guest, whether it is a device or an
/// option: `Processor type`, `Disk scsi0`. A key this app has no form for keeps
/// Proxmox's own name.
String pveSettingName(PveGuestKind kind, String key, {String? value}) {
  final device = pveDeviceName(key, value: value);
  if (device != key) return device;
  const whole = {
    'cpu': 'Processor type',
    'machine': 'Machine',
    'vga': 'Display',
    'startup': 'Order at start and shutdown',
    'agent': 'Guest agent',
    'spice_enhancements': 'SPICE',
    'smbios1': 'SMBIOS',
    'boot': 'Boot order',
    'cicustom': 'Cloud-init files',
    'searchdomain': 'DNS domain',
    'nameserver': 'DNS servers',
    'features': 'Features',
    'description': 'Notes',
    'cipassword': 'Cloud-init password',
    'ciuser': 'Cloud-init user',
    'citype': 'Cloud-init format',
  };
  if (whole[key] case final name?) return name;
  if (pveSettingFamily(key) == 'ipconfig') {
    return 'Address of net${pveSettingNumber(key) ?? 0}';
  }
  final fields = kind == PveGuestKind.vm
      ? [
          ...pveCpuFields,
          ...pveMemoryFields,
          ...pveSystemFields,
          ...pveDisplayFields,
          for (final section in pveVmOptionsForm.sections) ...section.fields,
          for (final section in pveCloudInitForm(const []).sections)
            ...section.fields,
        ]
      : [
          ...pveContainerResourceFields,
          ...pveContainerDnsFields,
          for (final section in pveContainerOptionsForm.sections)
            ...section.fields,
        ];
  return fields
          .where((field) => field.key == key && field.part == null)
          .firstOrNull
          ?.label ??
      key;
}

// ─── VM options ─────────────────────────────────────────────────────────────

final pveVmOptionsForm = PveForm(
  sections: [
    const PveSection('VM', [
      PveText('name', 'Name', pattern: _dnsName, patternWords: _dnsWords),
      _tags,
      PveChoice('ostype', 'System', options: pveOsTypes, fallback: 'other'),
      PveFlag(
        'protection',
        'Protected',
        help: 'It cannot be deleted, and neither can its disks.',
      ),
    ]),
    const PveSection('Start and shutdown', pveStartFields),
    const PveSection('Guest agent', [
      PveFlag(
        'agent',
        'Use the QEMU guest agent',
        part: 'enabled',
        help: 'It has to be installed in the guest too.',
      ),
      PveFlag(
        'agent',
        'Trim cloned and moved disks',
        part: 'fstrim_cloned_disks',
        when: PveWhen('agent.enabled', ['1']),
      ),
      PveFlag(
        'agent',
        'Pause the file systems for a backup',
        part: 'freeze-fs',
        fallback: true,
        when: PveWhen('agent.enabled', ['1']),
      ),
      PveFlag(
        'agent',
        'Set its clock after a resume',
        part: 'sync-time-on-resume',
        fallback: true,
        when: PveWhen('agent.enabled', ['1']),
      ),
      PveChoice(
        'agent',
        'Attached as',
        part: 'type',
        fallback: 'virtio',
        options: [PveOption('virtio', 'VirtIO'), PveOption('isa', 'ISA')],
        when: PveWhen('agent.enabled', ['1']),
        advanced: true,
      ),
    ]),
    PveSection('Hardware', [
      const PveChoice(
        'hotplug',
        'Change while it runs',
        multiple: true,
        unset: 'Disks, network, USB',
        options: [
          PveOption('disk', 'Disks'),
          PveOption('network', 'Network'),
          PveOption('usb', 'USB'),
          PveOption('memory', 'Memory'),
          PveOption('cpu', 'CPU'),
          PveOption('cloudinit', 'Cloud-init'),
          PveOption('0', 'Nothing'),
        ],
      ),
      const PveFlag('tablet', 'Pointer as a tablet', fallback: true),
      const PveFlag('acpi', 'ACPI', fallback: true),
      const PveFlag('kvm', 'KVM hardware virtualization', fallback: true),
      const PveFlag(
        'localtime',
        'Its clock in local time',
        help: 'Windows expects it.',
      ),
      const PveFlag('tdf', 'Correct the drift of its clock', advanced: true),
      const PveText(
        'startdate',
        'Clock when it starts',
        hint: 'now',
        advanced: true,
      ),
      const PveFlag('freeze', 'Do not start its CPU', advanced: true),
      const PveFlag(
        'reboot',
        'Let it reboot',
        fallback: true,
        advanced: true,
        help: 'Off, it stops instead.',
      ),
      const PveFlag(
        'autostart',
        'Start it again if it crashes',
        advanced: true,
      ),
      const PveChoice(
        'keyboard',
        'Console keyboard',
        options: pveKeyboards,
        unset: 'The datacenter\'s',
        advanced: true,
      ),
      const PveFlag(
        'spice_enhancements',
        'Share folders through SPICE',
        part: 'foldersharing',
        advanced: true,
      ),
      const PveChoice(
        'spice_enhancements',
        'Video through SPICE',
        part: 'videostreaming',
        fallback: 'off',
        options: [
          PveOption('off', 'Off'),
          PveOption('all', 'Everything'),
          PveOption('filter', 'What looks like a video'),
        ],
        advanced: true,
      ),
      PveChoice(
        'vmstatestorage',
        'Storage of its saved memory',
        source: pveStoragesFor('images'),
        unset: 'Automatic',
        advanced: true,
      ),
      const PveNumber(
        'migrate_downtime',
        'Longest pause when it moves',
        min: 0,
        decimal: true,
        unit: 'seconds',
        hint: '0.1',
        advanced: true,
      ),
      const PveNumber(
        'migrate_speed',
        'Fastest it moves',
        min: 0,
        unit: 'MB/s',
        hint: 'No limit',
        advanced: true,
      ),
      const PveText(
        'hookscript',
        'Hook script',
        hint: 'local:snippets/hook.pl',
        advanced: true,
      ),
    ]),
    PveSection('SMBIOS', [
      const PveText('smbios1', 'UUID', part: 'uuid', advanced: true),
      for (final (part, label) in _smbios)
        PveText('smbios1', label, part: part, advanced: true),
    ]),
  ],
  compose: _smbiosBody,
);

const _smbios = [
  ('manufacturer', 'Manufacturer'),
  ('product', 'Product'),
  ('version', 'Version'),
  ('serial', 'Serial number'),
  ('sku', 'SKU'),
  ('family', 'Family'),
];

const _dnsName = r'^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$';
const _dnsWords = 'Letters, digits, dots and dashes';

/// Proxmox keeps the words of SMBIOS in base64 once it is told so, which it
/// has to be for a space. The form shows them plain and writes them back
/// encoded.
PveRow pveVmOptionsRow(PveRow row) {
  final parts = pvePropertyParts('smbios1', stringOrNull(row['smbios1']));
  if (parts.remove('base64') != '1') return row;
  for (final (part, _) in _smbios) {
    if (parts[part] case final text?) parts[part] = _unbase64(text);
  }
  return {...row, 'smbios1': pvePropertyText('smbios1', parts)};
}

String _unbase64(String text) {
  try {
    return utf8.decode(base64.decode(base64.normalize(text)));
  } on FormatException {
    return text;
  }
}

Map<String, Object?> _smbiosBody(
  Map<String, Object?> body,
  PveValues values, {
  required bool creating,
}) {
  final text = body['smbios1'];
  if (text is! String) return body;
  final parts = pvePropertyParts('smbios1', text);
  var encoded = false;
  for (final (part, _) in _smbios) {
    if (parts[part] case final words?) {
      parts[part] = base64.encode(utf8.encode(words));
      encoded = true;
    }
  }
  if (encoded) parts['base64'] = '1';
  return {...body, 'smbios1': pvePropertyText('smbios1', parts)};
}

/// The boot order, picked among [devices], the ones the VM has.
PveForm pveBootForm(Iterable<String> devices) => PveForm(
  sections: [
    PveSection('Boot order', [
      PveChoice(
        'boot',
        'Boot from',
        part: 'order',
        multiple: true,
        ordered: true,
        separator: ';',
        unset: 'The first disk',
        options: [
          for (final key in devices)
            if (pveIsDiskKey(key) ||
                const {'net', 'usb', 'hostpci'}.contains(pveSettingFamily(key)))
              PveOption(key, pveDeviceName(key)),
        ],
        help: 'The first one that starts is used.',
      ),
    ]),
  ],
);

// ─── Cloud-init ─────────────────────────────────────────────────────────────

/// The settings a cloud image takes when it starts. [cards] are the numbers of
/// the VM's network cards.
PveForm pveCloudInitForm(Iterable<int> cards) => PveForm(
  sections: [
    const PveSection('User', [
      PveText('ciuser', 'User name', unsetWords: 'The usual for the system'),
      PveText('cipassword', 'Password', kind: PveTextKind.secret),
      PveText(
        'sshkeys',
        'SSH public keys',
        kind: PveTextKind.block,
        hint: 'ssh-ed25519 …',
        help: 'One to a line.',
      ),
      PveFlag('ciupgrade', 'Update its packages', fallback: true),
    ]),
    const PveSection('DNS', [
      PveText('searchdomain', 'Domain', unsetWords: 'The node\'s'),
      PveText(
        'nameserver',
        'Servers',
        unsetWords: 'The node\'s',
        kind: PveTextKind.address,
        help: 'With a space between them.',
      ),
    ]),
    for (final number in cards)
      PveSection('Network card net$number', [
        PveText(
          'ipconfig$number',
          'IPv4',
          part: 'ip',
          hint: '192.168.1.20/24 or dhcp',
          kind: PveTextKind.address,
        ),
        PveText(
          'ipconfig$number',
          'IPv4 gateway',
          part: 'gw',
          kind: PveTextKind.address,
        ),
        PveText(
          'ipconfig$number',
          'IPv6',
          part: 'ip6',
          hint: 'auto, dhcp or an address',
          kind: PveTextKind.address,
        ),
        PveText(
          'ipconfig$number',
          'IPv6 gateway',
          part: 'gw6',
          kind: PveTextKind.address,
        ),
      ]),
    PveSection('Details', [
      const PveChoice(
        'citype',
        'Format',
        unset: 'The usual for the system',
        advanced: true,
        options: [
          PveOption('nocloud', 'NoCloud'),
          PveOption('configdrive2', 'Config drive'),
          PveOption('opennebula', 'OpenNebula'),
        ],
      ),
      for (final (part, label) in const [
        ('user', 'Your own user data'),
        ('network', 'Your own network settings'),
        ('meta', 'Your own metadata'),
        ('vendor', 'Your own vendor data'),
      ])
        PveText(
          'cicustom',
          label,
          part: part,
          hint: 'local:snippets/user.yaml',
          advanced: true,
        ),
    ]),
  ],
  compose: _sshKeysBody,
);

/// Proxmox keeps the SSH keys percent-encoded, and wants them so.
PveRow pveCloudInitRow(PveRow row) => {
  ...row,
  if (row['sshkeys'] case final String keys)
    'sshkeys': Uri.decodeComponent(keys).trim(),
  // Given back as stars.
  'cipassword': null,
};

Map<String, Object?> _sshKeysBody(
  Map<String, Object?> body,
  PveValues values, {
  required bool creating,
}) => switch (body['sshkeys']) {
  final String keys => {...body, 'sshkeys': Uri.encodeComponent(keys)},
  _ => body,
};

// ─── A new VM ───────────────────────────────────────────────────────────────

const _vmid = PveNumber(
  'vmid',
  'ID',
  required: true,
  on: PveOn.create,
  min: 100,
  max: 999999999,
  suggest: '/cluster/nextid',
);
const _node = PveChoice(
  'node',
  'Node',
  required: true,
  on: PveOn.create,
  source: pveNodes,
);
const _pool = PveChoice(
  'pool',
  'Pool',
  on: PveOn.create,
  source: pvePools,
  unset: 'None',
);
const _startNow = PveFlag('start', 'Start it once it is made');

final pveNewVmForm = PveForm(
  sections: [
    const PveSection('VM', [
      _node,
      _vmid,
      PveText('name', 'Name', pattern: _dnsName, patternWords: _dnsWords),
      _pool,
      _tags,
      _startNow,
      PveFlag('onboot', 'Start with the node'),
      PveFlag(
        'ha-managed',
        'Keep it running (HA)',
        help: 'High availability starts it on another node if this one fails.',
        advanced: true,
      ),
    ]),
    PveSection('System', [
      const PveChoice(
        ':disc',
        'Install from',
        initial: 'iso',
        options: [
          PveOption('iso', 'An ISO image'),
          PveOption('none', 'Nothing yet'),
        ],
      ),
      const PveChoice(
        ':iso',
        'ISO image',
        required: true,
        source: PveSource.volumes('iso'),
        when: PveWhen(':disc', ['iso']),
      ),
      const PveChoice(
        'ostype',
        'System',
        options: pveOsTypes,
        fallback: 'other',
        initial: 'l26',
      ),
      for (final field in pveSystemFields) field,
      PveChoice(
        ':efi.storage',
        'EFI disk on',
        required: true,
        source: pveStoragesFor('images'),
        when: const PveWhen('bios', ['ovmf']),
      ),
      const PveFlag(':tpm', 'TPM', help: 'Windows 11 needs one.'),
      PveChoice(
        ':tpm.storage',
        'TPM on',
        required: true,
        source: pveStoragesFor('images'),
        when: const PveWhen(':tpm', ['1']),
      ),
      const PveFlag(
        'agent',
        'Use the QEMU guest agent',
        part: 'enabled',
        initial: '1',
        help: 'It has to be installed in the guest too.',
      ),
    ]),
    PveSection('Disk', [
      const PveChoice(
        ':source',
        'Start from',
        initial: 'new',
        options: [
          PveOption('new', 'An empty disk'),
          PveOption('import', 'A disk image'),
          PveOption('none', 'No disk'),
        ],
      ),
      PveChoice(
        ':disk.storage',
        'Storage',
        required: true,
        source: pveStoragesFor('images'),
        when: const PveWhen(':source', ['new', 'import']),
      ),
      const PveNumber(
        ':disk.size',
        'Size',
        required: true,
        min: 0.001,
        decimal: true,
        unit: 'GiB',
        initial: '32',
        when: PveWhen(':source', ['new']),
      ),
      const PveChoice(
        ':import',
        'Disk image',
        required: true,
        source: PveSource.volumes('import'),
        when: PveWhen(':source', ['import']),
      ),
      const PveFlag(
        'scsi0',
        'Discard',
        part: 'discard',
        yes: 'on',
        no: 'ignore',
        initial: 'on',
        help: 'Gives back to the storage the space the guest frees.',
      ),
      const PveFlag('scsi0', 'Shown as an SSD', part: 'ssd', initial: '1'),
      const PveFlag('scsi0', 'I/O thread', part: 'iothread', initial: '1'),
    ]),
    PveSection('CPU', [for (final field in pveCpuFields) field]),
    PveSection('Memory', [for (final field in pveMemoryFields) field]),
    PveSection('Network', [
      const PveFlag(':net', 'A network card', initial: '1'),
      for (final field in pveNetFields('net0').take(5)) _whenNet(field),
    ]),
    PveSection('Cloud-init', [
      PveChoice(
        ':cloudinit.storage',
        'Cloud-init drive on',
        source: pveStoragesFor('images'),
        unset: 'No drive',
        advanced: true,
        help: 'For a cloud image. Its settings are on the page of the VM.',
      ),
    ]),
  ],
  compose: (body, values, {required creating}) {
    final out = {...body};
    final disk = out.remove('scsi0');
    final rest = disk == null ? '' : ',$disk';
    switch (values[':source']) {
      case 'new':
        out['scsi0'] =
            '${values[':disk.storage']}:${values[':disk.size']?.trim()}$rest';
      case 'import':
        out['scsi0'] =
            '${values[':disk.storage']}:0,import-from=${values[':import']}'
            '$rest';
    }
    if (values[':disc'] == 'iso') {
      out['ide2'] = '${values[':iso']},media=cdrom';
    }
    if (values['bios'] == 'ovmf') {
      out['efidisk0'] =
          '${values[':efi.storage']}:1,efitype=4m,pre-enrolled-keys=1';
    }
    if (values[':tpm'] == '1') {
      out['tpmstate0'] = '${values[':tpm.storage']}:1,version=v2.0';
    }
    if (values[':net'] != '1') out.remove('net0');
    if (values[':cloudinit.storage'] case final storage?
        when storage.isNotEmpty) {
      out['ide0'] = '$storage:cloudinit';
    }
    out['boot'] =
        'order=${[if (out['scsi0'] != null) 'scsi0', if (out['ide2'] != null) 'ide2', if (out['net0'] != null) 'net0'].join(';')}';
    return out;
  },
);

/// The same field, asked only while the new VM has a network card.
PveField _whenNet(PveField field) => switch (field) {
  final PveChoice choice => PveChoice(
    choice.key,
    choice.label,
    part: choice.part,
    help: choice.help,
    initial: choice.initial,
    required: choice.required,
    options: choice.options,
    source: choice.source,
    open: choice.open,
    unset: choice.unset,
    when: const PveWhen(':net', ['1']),
  ),
  final PveNumber number => PveNumber(
    number.key,
    number.label,
    part: number.part,
    min: number.min,
    max: number.max,
    hint: number.hint,
    when: const PveWhen(':net', ['1']),
  ),
  final PveFlag flag => PveFlag(
    flag.key,
    flag.label,
    part: flag.part,
    initial: flag.initial,
    when: const PveWhen(':net', ['1']),
  ),
  final PveText text => PveText(
    text.key,
    text.label,
    part: text.part,
    unsetWords: text.unsetWords,
    pattern: text.pattern,
    patternWords: text.patternWords,
    when: const PveWhen(':net', ['1']),
  ),
  // Nothing about a card has a day it ends.
  PveDay() => field,
};

final pveNewVm = PveCommand(
  label: 'Create VM',
  path: '/nodes/{node}/qemu',
  need: const PveNeed(['/vms', '/pool'], ['VM.Allocate']),
  follow: PveFollow.page,
  form: pveNewVmForm,
);

// ─── Containers ─────────────────────────────────────────────────────────────

/// A network card of a container, which also carries its addresses.
List<PveField> pveContainerNetFields(String key) => [
  PveText(
    key,
    'Name',
    part: 'name',
    required: true,
    initial: 'eth${pveSettingNumber(key) ?? 0}',
  ),
  PveChoice(
    key,
    'Bridge',
    part: 'bridge',
    source: pveBridges,
    open: true,
    unset: 'None',
  ),
  PveText(
    key,
    'IPv4',
    part: 'ip',
    initial: 'dhcp',
    hint: '192.168.1.20/24, dhcp or manual',
    kind: PveTextKind.address,
  ),
  PveText(key, 'IPv4 gateway', part: 'gw', kind: PveTextKind.address),
  PveText(
    key,
    'IPv6',
    part: 'ip6',
    hint: 'auto, dhcp, manual or an address',
    kind: PveTextKind.address,
  ),
  PveText(key, 'IPv6 gateway', part: 'gw6', kind: PveTextKind.address),
  PveNumber(key, 'VLAN', part: 'tag', min: 1, max: 4094, hint: 'None'),
  PveFlag(key, 'Firewall', part: 'firewall', initial: '1'),
  PveText(
    key,
    'MAC address',
    part: 'hwaddr',
    unsetWords: 'A new one',
    pattern: r'^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$',
    patternWords: 'Six pairs, such as BC:24:11:2E:6F:01',
  ),
  PveFlag(key, 'Unplugged', part: 'link_down'),
  PveNumber(
    key,
    'Speed limit',
    part: 'rate',
    min: 0,
    decimal: true,
    unit: 'MB/s',
    hint: 'No limit',
    advanced: true,
  ),
  PveNumber(key, 'MTU', part: 'mtu', min: 64, max: 65535, advanced: true),
  PveText(
    key,
    'VLANs it can use',
    part: 'trunks',
    hint: '10;20;30',
    advanced: true,
  ),
  PveFlag(
    key,
    'Set up by the node',
    part: 'host-managed',
    help: 'For an image that does not set up its own network.',
    advanced: true,
  ),
];

/// How a volume of a container is mounted.
List<PveField> pveMountFields(String key) => [
  if (pveSettingFamily(key) == 'mp') ...[
    PveText(
      key,
      'Path in the container',
      part: 'mp',
      required: true,
      hint: '/data',
      pattern: '^/',
      patternWords: 'A path starts with /',
    ),
    PveFlag(key, 'In the backups', part: 'backup'),
  ],
  PveFlag(key, 'Read only', part: 'ro'),
  PveText(
    key,
    'Mount options',
    part: 'mountoptions',
    hint: 'noatime;discard',
    advanced: true,
  ),
  PveChoice(
    key,
    'ACLs',
    part: 'acl',
    unset: 'The usual',
    options: const [PveOption('1', 'On'), PveOption('0', 'Off')],
    advanced: true,
  ),
  PveFlag(key, 'Quotas', part: 'quota', advanced: true),
  PveFlag(
    key,
    'Skip in replication',
    part: 'replicate',
    inverted: true,
    fallback: true,
    advanced: true,
  ),
  PveFlag(key, 'On every node', part: 'shared', advanced: true),
  PveText(key, 'ID mapping', part: 'idmap', advanced: true),
  if (pveSettingFamily(key) == 'mp')
    PveFlag(
      key,
      'Keep the owner and mode of the folder',
      part: 'keepattrs',
      advanced: true,
    ),
];

PveForm pveAddMountForm(String key) => PveForm(
  sections: [
    PveSection('Mount point', [
      ..._newDisk(key, content: 'rootdir', size: '8', advancedFormat: false),
      ...pveMountFields(key),
    ]),
  ],
  compose: (body, values, {required creating}) =>
      pveComposeDisk(body, values, key),
);

const List<PveField> pveContainerResourceFields = [
  PveNumber('cores', 'Cores', min: 1, max: 8192, hint: 'All of the node\'s'),
  PveNumber(
    'cpulimit',
    'CPU limit',
    min: 0,
    max: 8192,
    decimal: true,
    hint: 'No limit',
    help: 'In cores: 2 is two whole ones.',
    advanced: true,
  ),
  PveNumber(
    'cpuunits',
    'CPU priority',
    min: 0,
    max: 500000,
    hint: '100',
    advanced: true,
  ),
  PveNumber(
    'memory',
    'Memory',
    min: 16,
    unit: 'MiB',
    hint: '512\u00A0MiB',
    initial: '1024',
  ),
  PveNumber('swap', 'Swap', min: 0, unit: 'MiB', hint: '512\u00A0MiB'),
];

const List<PveField> pveContainerDnsFields = [
  PveText('searchdomain', 'Domain', unsetWords: 'The node\'s'),
  PveText(
    'nameserver',
    'Servers',
    unsetWords: 'The node\'s',
    kind: PveTextKind.address,
    help: 'With a space between them.',
  ),
];

const _containerSystems = [
  PveOption('debian', 'Debian'),
  PveOption('ubuntu', 'Ubuntu'),
  PveOption('alpine', 'Alpine'),
  PveOption('fedora', 'Fedora'),
  PveOption('centos', 'CentOS'),
  PveOption('archlinux', 'Arch Linux'),
  PveOption('opensuse', 'openSUSE'),
  PveOption('gentoo', 'Gentoo'),
  PveOption('nixos', 'NixOS'),
  PveOption('devuan', 'Devuan'),
  PveOption('unmanaged', 'Something else: leave its files alone'),
];

const pveContainerOptionsForm = PveForm(
  sections: [
    PveSection('Container', [
      PveText(
        'hostname',
        'Hostname',
        pattern: _dnsName,
        patternWords: _dnsWords,
      ),
      _tags,
      PveChoice('ostype', 'System', options: _containerSystems),
      PveFlag(
        'protection',
        'Protected',
        help: 'It cannot be deleted, and neither can its disks.',
      ),
      PveFlag(
        'features',
        'Nesting',
        part: 'nesting',
        help:
            'Lets it run containers of its own, and newer systemd work. It '
            'also shows it more of the node.',
        consequence:
            'With nesting, a container that is broken into can see more of '
            'the node.',
      ),
      PveText(
        'timezone',
        'Time zone',
        hint: 'host',
        help: 'host for the node\'s.',
      ),
    ]),
    PveSection('Start and shutdown', pveStartFields),
    PveSection('Console', [
      PveFlag('console', 'Console', fallback: true),
      PveNumber('tty', 'Terminals', min: 0, max: 6, hint: '2'),
      PveChoice(
        'cmode',
        'The console opens',
        fallback: 'tty',
        options: [
          PveOption('tty', 'A sign-in'),
          PveOption('console', 'What the system writes'),
          PveOption('shell', 'A shell, without signing in'),
        ],
        consequence:
            'With a shell, whoever may open the console is root in the '
            'container.',
      ),
      PveFlag('debug', 'More in the log of its start', advanced: true),
    ]),
    PveSection('Image', [
      PveText('entrypoint', 'What it runs', hint: '/sbin/init', advanced: true),
      PveText(
        'env',
        'Environment',
        kind: PveTextKind.block,
        hint: 'NAME=value',
        advanced: true,
      ),
    ], note: 'For a container made from an application image.'),
  ],
);

final pveNewContainerForm = PveForm(
  sections: [
    const PveSection('Container', [
      _node,
      _vmid,
      PveText(
        'hostname',
        'Hostname',
        pattern: _dnsName,
        patternWords: _dnsWords,
      ),
      _pool,
      _tags,
      PveFlag(
        'unprivileged',
        'Unprivileged',
        fallback: true,
        initial: '1',
        help: 'Its root is nobody on the node. Leave it on.',
        consequence:
            'A privileged container that is broken into is root on the node.',
      ),
      PveFlag(
        'features',
        'Nesting',
        part: 'nesting',
        initial: '1',
        help: 'Newer systemd needs it.',
      ),
      _startNow,
      PveFlag('onboot', 'Start with the node'),
      PveFlag(
        'ha-managed',
        'Keep it running (HA)',
        help: 'High availability starts it on another node if this one fails.',
        advanced: true,
      ),
    ]),
    const PveSection('Template', [
      PveChoice(
        'ostemplate',
        'Template',
        required: true,
        source: PveSource.volumes('vztmpl'),
        help: 'Download one from the page of a storage.',
      ),
    ]),
    const PveSection('Root', [
      PveText(
        'password',
        'Password',
        kind: PveTextKind.secret,
        pattern: r'^.{5,}$',
        patternWords: 'At least 5 characters',
      ),
      PveText(
        'ssh-public-keys',
        'SSH public keys',
        kind: PveTextKind.block,
        hint: 'ssh-ed25519 …',
        help: 'One to a line.',
      ),
    ]),
    PveSection('Disk', [
      ..._newDisk(
        'rootfs',
        content: 'rootdir',
        size: '8',
        advancedFormat: false,
      ),
      ...pveMountFields('rootfs'),
    ]),
    const PveSection('Resources', pveContainerResourceFields),
    PveSection('Network', pveContainerNetFields('net0')),
    const PveSection('DNS', pveContainerDnsFields),
  ],
  compose: (body, values, {required creating}) =>
      pveComposeDisk(body, values, 'rootfs'),
);

final pveNewContainer = PveCommand(
  label: 'Create container',
  path: '/nodes/{node}/lxc',
  need: const PveNeed(['/vms', '/pool'], ['VM.Allocate']),
  follow: PveFollow.page,
  form: pveNewContainerForm,
);

// ─── Power ──────────────────────────────────────────────────────────────────

/// The state a row says, by [PveGuestState.name].
bool Function(PveRow row) _in(Set<PveGuestState> states) =>
    (row) => states.any((state) => state.name == row['state']);

PveCommand _status(
  String label,
  String verb, {
  required Set<PveGuestState> when,
  Map<String, Object?> body = const {},
  PveCare care = PveCare.none,
  String? warning,
  List<PveConfirmSwitch> options = const [],
  required PveGuestKind kind,
  required String doing,
  required String done,
}) => PveCommand(
  label: label,
  submit: '$label ${kind.word}',
  path: '/nodes/{node}/{kind}/{vmid}/status/$verb',
  body: body,
  need: pveGuestNeed('VM.PowerMgmt'),
  care: care,
  warning: warning,
  options: options,
  follow: PveFollow.wait,
  doing: doing,
  done: done,
  when: _in(when),
);

const _up = {PveGuestState.running};

List<PveCommand> pvePowerCommands(PveGuestKind kind) => [
  _status(
    'Start',
    'start',
    when: {
      PveGuestState.stopped,
      PveGuestState.suspended,
      PveGuestState.unknown,
    },
    kind: kind,
    doing: 'Starting',
    done: '{name} started',
  ),
  if (kind == PveGuestKind.vm)
    _status(
      'Resume',
      'resume',
      when: {PveGuestState.paused},
      kind: kind,
      doing: 'Resuming',
      done: '{name} resumed',
    ),
  _status(
    'Shut down',
    'shutdown',
    when: _up,
    care: PveCare.ask,
    warning: 'The system is asked to shut down, and it takes its time.',
    options: const [
      PveConfirmSwitch(
        'forceStop',
        'Cut the power if it does not',
        detail: 'After the time in its options, 3 minutes unless changed.',
      ),
    ],
    kind: kind,
    doing: 'Shutting down',
    done: '{name} shut down',
  ),
  _status(
    'Reboot',
    'reboot',
    when: _up,
    care: PveCare.ask,
    warning:
        'The system is asked to shut down and starts again, with the hardware '
        'changes that were waiting.',
    kind: kind,
    doing: 'Rebooting',
    done: '{name} rebooted',
  ),
  if (kind == PveGuestKind.vm) ...[
    _status(
      'Freeze',
      'suspend',
      when: _up,
      care: PveCare.ask,
      warning:
          'It stops where it is, and keeps its memory on the node. Proxmox '
          'calls it a pause.',
      kind: kind,
      doing: 'Freezing',
      done: '{name} frozen',
    ),
    _status(
      'Hibernate',
      'suspend',
      body: const {'todisk': true},
      when: _up,
      care: PveCare.ask,
      warning:
          'Its memory is written to disk and it stops. Starting it goes on '
          'from there.',
      kind: kind,
      doing: 'Hibernating',
      done: '{name} hibernated',
    ),
    _status(
      'Reset',
      'reset',
      when: {PveGuestState.running, PveGuestState.paused},
      care: PveCare.ask,
      warning:
          'Like the reset button: what was not saved is lost, and the system '
          'starts again.',
      kind: kind,
      doing: 'Resetting',
      done: '{name} reset',
    ),
  ],
  _status(
    'Stop',
    'stop',
    when: {PveGuestState.running, PveGuestState.paused},
    care: PveCare.ask,
    warning:
        'Like pulling the plug: what was not saved is lost, and a disk can '
        'need a check.',
    options: const [
      PveConfirmSwitch('overrule-shutdown', 'Give up on a shutdown under way'),
    ],
    kind: kind,
    doing: 'Stopping',
    done: '{name} stopped',
  ),
];

// ─── Copies, moves, the end ─────────────────────────────────────────────────

PveCommand pveCloneCommand(PveGuestKind kind, {bool template = false}) =>
    PveCommand(
      label: 'Clone ${kind.word}',
      path: '/nodes/{node}/{kind}/{vmid}/clone',
      need: pveGuestNeed('VM.Clone'),
      follow: PveFollow.page,
      form: PveForm(
        sections: [
          PveSection('Clone', [
            const PveNumber(
              'newid',
              'New ID',
              required: true,
              min: 100,
              max: 999999999,
              suggest: '/cluster/nextid',
            ),
            PveText(
              kind == PveGuestKind.vm ? 'name' : 'hostname',
              kind == PveGuestKind.vm ? 'Name' : 'Hostname',
              pattern: _dnsName,
              patternWords: _dnsWords,
            ),
            const PveChoice(
              'target',
              'On node',
              source: pveNodes,
              unset: 'The same node',
              help: 'Another node needs a storage both have.',
            ),
            const PveChoice('pool', 'Pool', source: pvePools, unset: 'None'),
            PveChoice(
              'snapname',
              'From',
              unset: 'As it is now',
              source: const PveSource(
                '/nodes/{node}/{kind}/{vmid}/snapshot',
                value: 'name',
                detail: 'description',
                // The guest as it is, which Proxmox lists among them.
                except: ['current'],
              ),
            ),
          ]),
          PveSection('Disks', [
            PveFlag(
              'full',
              'A full copy',
              initial: template ? '0' : '1',
              help: template
                  ? 'Off, the clone needs the template for as long as it lives.'
                  : 'Only a template or a snapshot can be cloned without '
                        'copying its disks.',
            ),
            PveChoice(
              'storage',
              'To storage',
              source: pveStoragesFor(
                kind == PveGuestKind.vm ? 'images' : 'rootdir',
              ),
              unset: 'The same as now',
              when: const PveWhen('full', ['1']),
            ),
            if (kind == PveGuestKind.vm)
              const PveChoice(
                'format',
                'Format',
                unset: 'The same as now',
                when: PveWhen('full', ['1']),
                options: [
                  PveOption('raw'),
                  PveOption('qcow2'),
                  PveOption('vmdk'),
                ],
                advanced: true,
              ),
            _bwlimit,
            const PveText(
              'description',
              'Notes',
              kind: PveTextKind.notes,
              advanced: true,
            ),
          ]),
        ],
      ),
    );

const _bwlimit = PveNumber(
  'bwlimit',
  'Speed limit',
  min: 0,
  unit: 'KiB/s',
  hint: 'The storage\'s',
  advanced: true,
);

/// Moving a guest to another node of the cluster.
PveCommand pveMigrateCommand(PveGuestKind kind, {required bool running}) =>
    PveCommand(
      label: 'Migrate ${kind.word}',
      path: '/nodes/{node}/{kind}/{vmid}/migrate',
      need: pveGuestNeed('VM.Migrate'),
      body: {
        if (running)
          if (kind == PveGuestKind.vm) 'online': true else 'restart': true,
      },
      follow: PveFollow.page,
      form: PveForm(
        sections: [
          PveSection(
            'Migrate',
            [
              const PveChoice(
                'target',
                'To node',
                required: true,
                source: pveNodes,
              ),
              if (kind == PveGuestKind.vm) ...[
                const PveFlag(
                  'with-local-disks',
                  'With its local disks',
                  help: 'They are copied over while it moves.',
                ),
                PveChoice(
                  'targetstorage',
                  'To storage',
                  source: pveStoragesFor('images', node: '{target}'),
                  unset: 'One with the same name',
                ),
                if (running)
                  const PveFlag(
                    'with-conntrack-state',
                    'Keep its connections open',
                    advanced: true,
                  ),
                const PveChoice(
                  'migration_type',
                  'Traffic',
                  unset: 'The datacenter\'s',
                  advanced: true,
                  options: [
                    PveOption('secure', 'Encrypted, over SSH'),
                    PveOption('insecure', 'In clear'),
                  ],
                ),
                const PveText(
                  'migration_network',
                  'Over the network',
                  hint: '10.0.0.0/24',
                  unsetWords: 'The datacenter\'s',
                  advanced: true,
                ),
              ] else ...[
                PveChoice(
                  'target-storage',
                  'To storage',
                  source: pveStoragesFor('rootdir', node: '{target}'),
                  unset: 'One with the same name',
                ),
                if (running)
                  const PveNumber(
                    'timeout',
                    'Wait for it to shut down',
                    unit: 'seconds',
                    hint: '180',
                    advanced: true,
                  ),
              ],
              _bwlimit,
            ],
            note: running
                ? kind == PveGuestKind.vm
                      ? 'It keeps running while it moves.'
                      : 'A running container shuts down here and starts there.'
                : null,
          ),
        ],
      ),
    );

/// Moving a guest to another cluster, with a token of the other side.
PveCommand pveRemoteMigrateCommand(
  PveGuestKind kind, {
  required bool running,
}) => PveCommand(
  label: 'Migrate to another cluster',
  path: '/nodes/{node}/{kind}/{vmid}/remote_migrate',
  need: pveGuestNeed('VM.Migrate'),
  body: {
    if (running)
      if (kind == PveGuestKind.vm) 'online': true else 'restart': true,
  },
  care: PveCare.ask,
  warning:
      'Proxmox still calls this a preview. Take a backup first. Unless '
      'you ask to delete it, it stays here too, stopped.',
  follow: PveFollow.page,
  submit: 'Migrate',
  form: PveForm(
    sections: [
      PveSection('The other cluster', [
        const PveText(
          ':host',
          'Address',
          required: true,
          kind: PveTextKind.address,
        ),
        const PveNumber(':port', 'Port', min: 1, max: 65535, hint: '8006'),
        const PveText(
          ':token',
          'Token ID there',
          required: true,
          hint: 'root@pam!move',
        ),
        const PveText(
          ':secret',
          'Token secret there',
          required: true,
          kind: PveTextKind.secret,
          help: 'It is sent to your Proxmox, which signs in there with it.',
        ),
        const PveText(
          ':fingerprint',
          'Certificate fingerprint there',
          help: 'For a certificate nobody known signed.',
        ),
      ]),
      PveSection('There', [
        const PveNumber(
          'target-vmid',
          'New ID',
          min: 100,
          max: 999999999,
          hint: 'The same',
        ),
        const PveText('target-bridge', 'Bridge', required: true, hint: 'vmbr0'),
        const PveText(
          'target-storage',
          'Storage',
          required: true,
          hint: 'local-lvm',
        ),
        const PveFlag('delete', 'Delete it here afterwards'),
        _bwlimit,
      ]),
    ],
    compose: (body, values, {required creating}) => {
      ...body,
      'target-endpoint': [
        'apitoken=PVEAPIToken=${values[':token']}=${values[':secret']}',
        'host=${values[':host']}',
        if (values[':port'] case final port? when port.isNotEmpty) 'port=$port',
        if (values[':fingerprint'] case final print? when print.isNotEmpty)
          'fingerprint=$print',
      ].join(','),
    },
  ),
);

PveCommand pveTemplateCommand(PveGuestKind kind) => PveCommand(
  label: 'Convert to template',
  path: '/nodes/{node}/{kind}/{vmid}/template',
  need: pveGuestNeed('VM.Allocate'),
  care: PveCare.typed,
  warning:
      'It can no longer start: it can only be cloned. There is no way back.',
  follow: PveFollow.wait,
  doing: 'Converting',
  done: '{name} is a template now',
);

PveCommand pveDeleteCommand(PveGuestKind kind) => PveCommand(
  label: 'Delete ${kind.word}',
  verb: 'DELETE',
  path: '/nodes/{node}/{kind}/{vmid}',
  need: pveGuestNeed('VM.Allocate'),
  care: PveCare.typed,
  warning: 'Its disks and its settings are deleted for good. Its backups stay.',
  options: const [
    PveConfirmSwitch(
      'purge',
      'Take it out of the jobs too',
      detail: 'Backups, replication and high availability.',
      on: true,
    ),
    PveConfirmSwitch(
      'destroy-unreferenced-disks',
      'Delete disks it left behind',
      detail: 'The ones with its ID that its settings do not name.',
    ),
  ],
  follow: PveFollow.wait,
  doing: 'Deleting',
  done: '{name} deleted',
  leaves: true,
);

/// Moving one disk to another storage.
PveCommand pveMoveDiskCommand(PveGuestKind kind, String key) => PveCommand(
  label: 'Move disk',
  path: kind == PveGuestKind.vm
      ? '/nodes/{node}/qemu/{vmid}/move_disk'
      : '/nodes/{node}/lxc/{vmid}/move_volume',
  body: {(kind == PveGuestKind.vm ? 'disk' : 'volume'): key},
  need: pveGuestNeed('VM.Config.Disk'),
  follow: PveFollow.page,
  form: PveForm(
    sections: [
      PveSection('Move $key', [
        PveChoice(
          'storage',
          'To storage',
          required: true,
          source: pveStoragesFor(
            kind == PveGuestKind.vm ? 'images' : 'rootdir',
          ),
        ),
        if (kind == PveGuestKind.vm)
          const PveChoice(
            'format',
            'Format',
            unset: 'The same as now',
            options: [PveOption('raw'), PveOption('qcow2'), PveOption('vmdk')],
          ),
        const PveFlag(
          'delete',
          'Delete the original',
          help: 'Off, it stays as an unused disk.',
        ),
        _bwlimit,
      ]),
    ],
  ),
);

/// Giving one disk to another guest.
PveCommand pveReassignDiskCommand(PveGuestKind kind, String key) => PveCommand(
  label: 'Give disk to another ${kind.word}',
  path: kind == PveGuestKind.vm
      ? '/nodes/{node}/qemu/{vmid}/move_disk'
      : '/nodes/{node}/lxc/{vmid}/move_volume',
  body: {(kind == PveGuestKind.vm ? 'disk' : 'volume'): key},
  need: pveGuestNeed('VM.Config.Disk'),
  submit: 'Give disk',
  care: PveCare.ask,
  warning: 'This ${kind.word} no longer has it.',
  follow: PveFollow.page,
  form: PveForm(
    sections: [
      PveSection('Give $key', [
        const PveChoice(
          'target-vmid',
          'To',
          required: true,
          source: pveGuestIds,
          help: 'On the same node, and stopped if the disk is not hotplugged.',
        ),
        PveText(
          kind == PveGuestKind.vm ? 'target-disk' : 'target-volume',
          'As',
          unsetWords: 'The same',
          hint: kind == PveGuestKind.vm ? 'scsi1' : 'mp0',
        ),
      ]),
    ],
  ),
);

/// Growing one disk. Proxmox never shrinks one.
PveCommand pveResizeDiskCommand(PveGuestKind kind, String key) => PveCommand(
  label: 'Grow disk',
  verb: 'PUT',
  path: '/nodes/{node}/${kind.wire}/{vmid}/resize',
  body: {'disk': key},
  need: pveGuestNeed('VM.Config.Disk'),
  follow: PveFollow.wait,
  doing: 'Growing',
  done: 'Disk grown',
  form: PveForm(
    sections: [
      const PveSection('Grow', [
        PveNumber(
          ':add',
          'Add',
          required: true,
          min: 1,
          unit: 'GiB',
          help:
              'A disk can only grow. The file system in the guest has to be '
              'grown afterwards.',
        ),
      ]),
    ],
    compose: (body, values, {required creating}) => {
      ...body,
      'size': '+${values[':add']?.trim()}G',
    },
  ),
);

// ─── Snapshots ──────────────────────────────────────────────────────────────

PveCommand pveSnapshotCommand(PveGuestKind kind, {required bool running}) =>
    PveCommand(
      label: 'Take snapshot',
      path: '/nodes/{node}/{kind}/{vmid}/snapshot',
      need: pveGuestNeed('VM.Snapshot'),
      follow: PveFollow.wait,
      doing: 'Taking a snapshot',
      done: 'Snapshot taken',
      form: PveForm(
        sections: [
          PveSection('Snapshot', [
            const PveText(
              'snapname',
              'Name',
              required: true,
              hint: 'before_update',
              pattern: r'^[A-Za-z][A-Za-z0-9_-]{1,39}$',
              patternWords:
                  'Start with a letter; letters, digits, dashes and '
                  'underscores, 2 to 40 of them',
            ),
            const PveText('description', 'Notes', kind: PveTextKind.notes),
            if (kind == PveGuestKind.vm && running)
              const PveFlag(
                'vmstate',
                'With its memory',
                initial: '1',
                help:
                    'Going back finds it running as it is now. It takes longer '
                    'and more space.',
              ),
          ]),
        ],
      ),
    );

final pveRollbackCommand = PveCommand(
  label: 'Roll back',
  path: '/nodes/{node}/{kind}/{vmid}/snapshot/{snapname}/rollback',
  need: const PveNeed(['/vms/{vmid}'], ['VM.Snapshot.Rollback', 'VM.Snapshot']),
  care: PveCare.typed,
  warning:
      'What changed since the snapshot is lost: files, settings and disks.',
  options: const [PveConfirmSwitch('start', 'Start it afterwards')],
  follow: PveFollow.wait,
  doing: 'Rolling back',
  done: 'Rolled back',
);

final pveDeleteSnapshotCommand = PveCommand(
  label: 'Delete snapshot',
  verb: 'DELETE',
  path: '/nodes/{node}/{kind}/{vmid}/snapshot/{snapname}',
  need: pveGuestNeed('VM.Snapshot'),
  care: PveCare.ask,
  warning: 'The guest stays as it is; you can no longer go back to this.',
  options: const [
    PveConfirmSwitch(
      'force',
      'Even if its disks cannot be cleaned',
      detail: 'For a snapshot that will not go otherwise.',
    ),
  ],
  follow: PveFollow.wait,
  doing: 'Deleting',
  done: 'Snapshot deleted',
);

final pveSnapshotSettings = PveSettings(
  title: 'Snapshot',
  path: '/nodes/{node}/{kind}/{vmid}/snapshot/{snapname}/config',
  need: pveGuestNeed('VM.Snapshot'),
  form: const PveForm(
    clear: PveClear.empty,
    sections: [
      PveSection('Snapshot', [
        PveText('description', 'Notes', kind: PveTextKind.notes),
      ]),
    ],
  ),
);

// ─── Guest agent ────────────────────────────────────────────────────────────

const _agent = 'VM.GuestAgent.Unrestricted';

final pveGuestPassword = PveCommand(
  label: 'Set a user\'s password',
  path: '/nodes/{node}/qemu/{vmid}/agent/set-user-password',
  need: pveGuestNeed(_agent),
  submit: 'Set password',
  done: 'Password set',
  form: const PveForm(
    sections: [
      PveSection('User of the guest', [
        PveText('username', 'User name', required: true),
        PveText(
          'password',
          'New password',
          required: true,
          kind: PveTextKind.secret,
          pattern: r'^.{5,}$',
          patternWords: 'At least 5 characters',
        ),
      ]),
    ],
  ),
);

final pveGuestTrim = PveCommand(
  label: 'Trim its disks',
  path: '/nodes/{node}/qemu/{vmid}/agent/fstrim',
  need: PveNeed(
    const ['/vms/{vmid}'],
    const ['VM.GuestAgent.FileSystemMgmt', _agent],
  ),
  done: 'Disks trimmed',
);

// ─── Restoring ──────────────────────────────────────────────────────────────

/// Bringing a backup back, as a new guest or over the one it was made of.
PveCommand pveRestoreCommand(PveGuestKind kind, {required bool over}) =>
    PveCommand(
      label: over ? 'Restore over ${kind.word}' : 'Restore ${kind.word}',
      path: '/nodes/{node}/${kind.wire}',
      need: const PveNeed(
        ['/vms/{vmid}', '/vms'],
        ['VM.Allocate', 'VM.Backup'],
      ),
      body: {
        if (kind == PveGuestKind.vm)
          'archive': '{volid}'
        else ...{
          'ostemplate': '{volid}',
          'restore': true,
        },
        if (over) ...{'vmid': '{vmid}', 'force': true},
      },
      care: over ? PveCare.typed : PveCare.none,
      warning: over
          ? 'Everything ${kind.word} {vmid} has now is deleted, and the backup '
                'takes its place.'
          : null,
      follow: PveFollow.page,
      submit: 'Restore',
      form: PveForm(
        sections: [
          PveSection('Restore', [
            if (!over)
              const PveNumber(
                'vmid',
                'ID',
                required: true,
                min: 100,
                max: 999999999,
                suggest: '/cluster/nextid',
              ),
            PveChoice(
              'storage',
              'To storage',
              source: pveStoragesFor(
                kind == PveGuestKind.vm ? 'images' : 'rootdir',
              ),
              // For a container left without one Proxmox takes `local`, which
              // seldom takes disks, and never the ones it had.
              required: kind == PveGuestKind.container,
              unset: 'The ones in the backup',
            ),
            PveFlag(
              'unique',
              'As a new one',
              initial: over ? null : '1',
              help: 'With new network addresses, so that both can run.',
            ),
            _startNow,
            if (kind == PveGuestKind.vm)
              const PveFlag(
                'live-restore',
                'Start it while it is restored',
                help:
                    'From a Proxmox Backup Server. If the restore fails, what '
                    'it wrote meanwhile is lost.',
                advanced: true,
              )
            else ...[
              const PveChoice(
                'unprivileged',
                'Privileges',
                unset: 'As in the backup',
                options: [
                  PveOption('1', 'Unprivileged'),
                  PveOption('0', 'Privileged'),
                ],
                advanced: true,
              ),
              const PveFlag(
                'ignore-unpack-errors',
                'Go on past errors',
                advanced: true,
              ),
            ],
            if (kind == PveGuestKind.vm)
              const PveText(
                'name',
                'Name',
                unsetWords: 'As in the backup',
                advanced: true,
              )
            else
              const PveText(
                'hostname',
                'Hostname',
                unsetWords: 'As in the backup',
                advanced: true,
              ),
            const PveNumber(
              'memory',
              'Memory',
              min: 16,
              unit: 'MiB',
              hint: 'As in the backup',
              advanced: true,
            ),
            const PveNumber(
              'cores',
              'Cores',
              min: 1,
              max: 8192,
              hint: 'As in the backup',
              advanced: true,
            ),
            _pool,
            _bwlimit,
          ]),
        ],
      ),
    );

// ─── The rest of a guest's page ─────────────────────────────────────────────

/// The notes of a guest, which Proxmox calls its description.
final pveGuestNotes = PveSettings(
  title: 'Notes',
  path: '/nodes/{node}/{kind}/{vmid}/config',
  need: pveGuestNeed('VM.Config.Options'),
  form: const PveForm(
    sections: [
      PveSection('Notes', [
        PveText(
          'description',
          'Notes',
          kind: PveTextKind.notes,
          help: 'Proxmox shows them as Markdown.',
        ),
      ]),
    ],
  ),
);

/// Takes a disk off a guest, which keeps it as unused, or deletes it for good.
PveCommand pveDetachDiskCommand(PveGuestKind kind, String key) => PveCommand(
  label: 'Detach disk',
  verb: 'PUT',
  path: '/nodes/{node}/{kind}/{vmid}/config',
  body: {'delete': key},
  need: pveGuestNeed('VM.Config.Disk'),
  care: PveCare.ask,
  warning: 'The disk stays on its storage, unused, with what is on it.',
  done: 'Disk detached',
);

PveCommand pveDeleteDiskCommand(PveGuestKind kind, String key) => PveCommand(
  label: 'Delete disk',
  verb: 'PUT',
  path: kind == PveGuestKind.vm
      ? '/nodes/{node}/{kind}/{vmid}/unlink'
      : '/nodes/{node}/{kind}/{vmid}/config',
  body: kind == PveGuestKind.vm
      ? {'idlist': key, 'force': true}
      : {'delete': key},
  need: pveGuestNeed('VM.Config.Disk'),
  care: PveCare.typed,
  warning: 'Everything on it is lost.',
  done: 'Disk deleted',
);

/// Takes any other device off.
PveCommand pveRemoveDeviceCommand(
  String label,
  String key, {
  required PveNeed need,
}) => PveCommand(
  label: 'Remove $label',
  verb: 'PUT',
  path: '/nodes/{node}/{kind}/{vmid}/config',
  body: {'delete': key},
  need: need,
  care: PveCare.ask,
  warning: 'A guest that runs may keep it until it starts again.',
  done: 'Removed',
);

/// Takes back a change that waits for the guest to start again.
PveCommand pveRevertCommand(String key) => PveCommand(
  label: 'Undo the change',
  verb: 'PUT',
  path: '/nodes/{node}/{kind}/{vmid}/config',
  body: {'revert': key},
  need: pveGuestNeed('VM.Config.Options'),
  care: PveCare.ask,
  warning: 'The setting stays as it is now.',
  done: 'Change undone',
);

/// Writes the cloud-init drive again out of its settings.
final pveCloudInitRegenerate = PveCommand(
  label: 'Write the drive again',
  verb: 'PUT',
  path: '/nodes/{node}/qemu/{vmid}/cloudinit',
  need: pveGuestNeed('VM.Config.Cloudinit'),
  care: PveCare.ask,
  warning: 'The guest reads the new settings the next time it starts.',
  done: 'Cloud-init drive written',
);

/// What the drive says, part by part.
final pveCloudInitDumps = [
  for (final (type, title) in const [
    ('user', 'User data'),
    ('network', 'Network data'),
    ('meta', 'Meta data'),
  ])
    PveReport(
      title: title,
      path: '/nodes/{node}/qemu/{vmid}/cloudinit/dump',
      query: {'type': type},
      lines: (body) => '${body ?? ''}'.trimRight().split('\n'),
      empty: 'Nothing here.',
    ),
];

const _agentFiles = PveNeed(
  ['/vms/{vmid}'],
  ['VM.GuestAgent.FileSystemMgmt', _agent],
);

/// What the guest agent can be asked, beside the password and the trim.
final pveAgentCommands = [
  pveGuestPassword,
  pveGuestTrim,
  PveCommand(
    label: 'Freeze its file systems',
    path: '/nodes/{node}/qemu/{vmid}/agent/fsfreeze-freeze',
    need: _agentFiles,
    care: PveCare.ask,
    warning:
        'Everything in the guest that writes stops until you thaw them. For '
        'a copy made by hand.',
    done: 'File systems frozen',
  ),
  PveCommand(
    label: 'Thaw its file systems',
    path: '/nodes/{node}/qemu/{vmid}/agent/fsfreeze-thaw',
    need: _agentFiles,
    done: 'File systems thawed',
  ),
  PveCommand(
    label: 'Suspend to memory',
    path: '/nodes/{node}/qemu/{vmid}/agent/suspend-ram',
    need: pveGuestNeed(_agent),
    care: PveCare.ask,
    warning: 'The guest itself goes to sleep. Resume wakes it.',
    done: 'The guest is going to sleep',
  ),
  PveCommand(
    label: 'Suspend to disk',
    path: '/nodes/{node}/qemu/{vmid}/agent/suspend-disk',
    need: pveGuestNeed(_agent),
    care: PveCare.ask,
    warning: 'The guest itself hibernates and turns off.',
    done: 'The guest is hibernating',
  ),
];

/// Writes a file inside a VM through its agent.
final pveAgentWriteFile = PveCommand(
  label: 'Write a file',
  path: '/nodes/{node}/qemu/{vmid}/agent/file-write',
  need: PveNeed(
    const ['/vms/{vmid}'],
    const ['VM.GuestAgent.FileWrite', _agent],
  ),
  care: PveCare.ask,
  warning: 'What the file held is replaced.',
  submit: 'Write file',
  done: 'File written',
  form: const PveForm(
    sections: [
      PveSection('File in the guest', [
        PveText('file', 'Path', required: true, hint: '/etc/motd'),
        PveText(
          'content',
          'Content',
          required: true,
          kind: PveTextKind.block,
          help: 'Up to 60\u00A0KiB.',
        ),
      ]),
    ],
  ),
);

/// The clone, the migration and the power of many guests at once, across the
/// cluster. Proxmox VE 9 and later.
const _vms = PveChoice(
  'vms',
  'Guests',
  source: pveGuestIds,
  multiple: true,
  unset: 'All of them',
);

const _workersAtOnce = PveNumber(
  'max-workers',
  'At once',
  min: 1,
  max: 64,
  hint: 'The datacenter\'s',
  advanced: true,
);

Map<String, Object?> _guestList(
  Map<String, Object?> body,
  PveValues values, {
  required bool creating,
}) => {...body, if (body['vms'] case final String vms) 'vms': vms.split(',')};

const pveBulkCommands = [
  PveCommand(
    label: 'Start many guests',
    path: '/cluster/bulk-action/guest/start',
    need: PveNeed(['/vms'], ['VM.PowerMgmt']),
    follow: PveFollow.page,
    submit: 'Start',
    form: PveForm(
      compose: _guestList,
      sections: [
        PveSection('Start', [
          _vms,
          PveNumber(
            'timeout',
            'Give each one',
            unit: 'seconds',
            hint: 'Its own time',
            advanced: true,
          ),
          _workersAtOnce,
        ]),
      ],
    ),
  ),
  PveCommand(
    label: 'Shut down many guests',
    path: '/cluster/bulk-action/guest/shutdown',
    need: PveNeed(['/vms'], ['VM.PowerMgmt']),
    care: PveCare.ask,
    warning: 'Every guest picked shuts down.',
    follow: PveFollow.page,
    submit: 'Shut down',
    form: PveForm(
      compose: _guestList,
      sections: [
        PveSection('Shut down', [
          _vms,
          PveNumber(
            'timeout',
            'Wait for each one',
            unit: 'seconds',
            hint: '180',
          ),
          PveFlag('force-stop', 'Then cut the power', fallback: true),
          _workersAtOnce,
        ]),
      ],
    ),
  ),
  PveCommand(
    label: 'Suspend many VMs',
    path: '/cluster/bulk-action/guest/suspend',
    need: PveNeed(['/vms'], ['VM.PowerMgmt']),
    care: PveCare.ask,
    warning: 'The VMs picked stop where they are until they are resumed.',
    follow: PveFollow.page,
    submit: 'Suspend',
    form: PveForm(
      compose: _guestList,
      sections: [
        PveSection('Suspend', [
          _vms,
          PveFlag('to-disk', 'Write their memory to disk'),
          PveChoice(
            'statestorage',
            'On storage',
            source: pveSharedStorages,
            unset: 'Each one\'s own',
            when: PveWhen('to-disk', ['1']),
          ),
          _workersAtOnce,
        ]),
      ],
    ),
  ),
  PveCommand(
    label: 'Migrate many guests',
    path: '/cluster/bulk-action/guest/migrate',
    need: PveNeed(['/vms'], ['VM.Migrate']),
    care: PveCare.ask,
    warning:
        'Running VMs move while they run. Containers stop and start again.',
    follow: PveFollow.page,
    submit: 'Migrate',
    form: PveForm(
      compose: _guestList,
      sections: [
        PveSection('Migrate', [
          PveChoice('target', 'To node', required: true, source: pveNodes),
          _vms,
          PveFlag('online', 'While they run', initial: '1'),
          PveFlag('with-local-disks', 'With their local disks'),
          _workersAtOnce,
        ]),
      ],
    ),
  ),
];

/// Giving a guest back a disk it keeps unused. [volume] is what the unused
/// setting names.
PveForm pveAttachForm(
  PveGuestKind kind,
  String volume,
  Iterable<String> taken,
) {
  if (kind == PveGuestKind.vm) {
    return PveForm(
      types: pveDiskBusTypes,
      sendsType: false,
      sections: [PveSection('Disk', pveDiskFields('disk'))],
      compose: (body, values, {required creating}) {
        final bus = values[':type'] ?? 'scsi';
        final key = pveFreeKey(taken, bus, kPveDiskBuses[bus]!) ?? '${bus}0';
        final rest = body['disk'];
        return {...body}
          ..remove('disk')
          ..[key] = [volume, if (rest != null) '$rest'].join(',');
      },
    );
  }
  final key = pveFreeKey(taken, 'mp', 256) ?? 'mp0';
  return PveForm(
    sections: [PveSection('Mount point', pveMountFields(key))],
    compose: (body, values, {required creating}) => {
      ...body,
      key: [volume, if (body[key] case final rest?) '$rest'].join(','),
    },
  );
}
