/// What Proxmox accepts only from `root@pam` signed in with its password, never
/// from an API token, whatever its privileges.
///
/// Cupola signs in with a token, so a control for these would only ever fail.
/// It shows what they are set to and gives the command that sets them, ready
/// for the node's shell, which Cupola opens.
library;

import 'package:cupola/features/proxmox/domain/pve_token_setup.dart';

/// One of them, and the command that does it. Words in angle brackets are for
/// the person to fill in.
class PveRootOnly {
  const PveRootOnly(this.label, this.command, {this.key, this.detail});

  final String label;

  /// With the names of the page in braces: `qm set {vmid} --args '<arguments>'`.
  final String command;

  /// The setting it is about, to say what it holds now.
  final String? key;
  final String? detail;

  String commandFor(Map<String, String> scope) => command.replaceAllMapped(
    RegExp(r'\{([a-z]+)\}'),
    (match) => switch (scope[match.group(1)!]) {
      final value? => pveShellWord(value),
      null => match.group(0)!,
    },
  );
}

const kPveVmRootOnly = [
  PveRootOnly(
    'Extra QEMU arguments',
    "qm set {vmid} --args '<arguments>'",
    key: 'args',
  ),
  PveRootOnly(
    'CPU affinity',
    'qm set {vmid} --affinity <0-3>',
    key: 'affinity',
    detail: 'The cores of the node it may run on.',
  ),
  PveRootOnly(
    'PCI device without a mapping',
    'qm set {vmid} --hostpci0 <0000:01:00.0>,pcie=1',
    detail: 'With a mapping, Cupola can add it from Hardware.',
  ),
  PveRootOnly(
    'USB device without a mapping',
    'qm set {vmid} --usb0 host=<1a86:55d4>',
    detail: 'With a mapping, Cupola can add it from Hardware.',
  ),
  PveRootOnly(
    'Serial port of the node',
    'qm set {vmid} --serial1 </dev/ttyS0>',
  ),
  PveRootOnly(
    'Parallel port of the node',
    'qm set {vmid} --parallel0 </dev/parport0>',
    key: 'parallel0',
  ),
  PveRootOnly(
    'Whole disk of the node',
    'qm set {vmid} --scsi1 </dev/disk/by-id/…>',
  ),
  PveRootOnly('Huge pages', 'qm set {vmid} --hugepages any', key: 'hugepages'),
  PveRootOnly(
    'Keep the huge pages',
    'qm set {vmid} --keephugepages 1',
    key: 'keephugepages',
  ),
  PveRootOnly(
    'Shared memory with the node',
    'qm set {vmid} --ivshmem size=<32>',
    key: 'ivshmem',
  ),
  PveRootOnly(
    'AMD memory encryption',
    'qm set {vmid} --amd-sev type=<snp>',
    key: 'amd-sev',
  ),
  PveRootOnly(
    'Intel trust domain',
    'qm set {vmid} --intel-tdx type=tdx',
    key: 'intel-tdx',
  ),
  PveRootOnly('Architecture', 'qm set {vmid} --arch <aarch64>', key: 'arch'),
  PveRootOnly(
    'Generation ID',
    'qm set {vmid} --vmgenid 1',
    key: 'vmgenid',
    detail: '1 makes a new one.',
  ),
  PveRootOnly(
    'Unlock',
    'qm unlock {vmid}',
    key: 'lock',
    detail: 'For a lock left by a task that is gone.',
  ),
];

const kPveContainerRootOnly = [
  PveRootOnly(
    'Folder of the node',
    'pct set {vmid} --mp0 </srv/data>,mp=</data>',
    detail: 'A bind mount.',
  ),
  PveRootOnly(
    'Device of the node',
    'pct set {vmid} --dev0 </dev/dri/renderD128>,gid=<104>',
    key: 'dev0',
  ),
  PveRootOnly(
    'Other features',
    'pct set {vmid} --features nesting=1,keyctl=1,fuse=1',
    key: 'features',
    detail: 'keyctl, fuse, mknod and mounting file systems.',
  ),
  PveRootOnly(
    'Hook script',
    'pct set {vmid} --hookscript <local:snippets/hook.pl>',
    key: 'hookscript',
  ),
  PveRootOnly(
    'Unlock',
    'pct unlock {vmid}',
    key: 'lock',
    detail: 'For a lock left by a task that is gone.',
  ),
];

const kPveNodeRootOnly = [
  PveRootOnly(
    'Wipe a disk',
    'pvesh set /nodes/{node}/disks/wipedisk --disk </dev/sdb>',
    detail: 'Everything on it is lost.',
  ),
  PveRootOnly(
    'Create a Ceph OSD',
    'pveceph osd create </dev/sdb>',
    detail: 'Everything on the disk is lost.',
  ),
  PveRootOnly('Destroy a Ceph OSD', 'pveceph osd destroy <0> --cleanup'),
];

const kPveClusterRootOnly = [
  PveRootOnly(
    'Create a cluster',
    'pvecm create <name>',
    detail: 'On the first node. Its name cannot be changed later.',
  ),
  PveRootOnly(
    'Join a cluster',
    'pvecm add <address of a node>',
    detail: 'On the node that joins, which has to have no guests.',
  ),
  PveRootOnly(
    'Remove a node',
    'pvecm delnode <node>',
    detail: 'Once it is off and will never come back as it was.',
  ),
  PveRootOnly(
    'Add an ACME account',
    'pvenode acme account register <default> <you@example.com>',
  ),
  PveRootOnly(
    'Close an ACME account',
    'pvenode acme account deactivate <default>',
  ),
];
