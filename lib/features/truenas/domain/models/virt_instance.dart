import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/features/truenas/domain/truenas_capability.dart';

/// Which of TrueNAS's subsystems runs an instance, and so which methods answer
/// for it and which role may command it.
///
/// Read from the middleware at TS-25.04.0, TS-25.04.2.6, TS-25.10.10 and
/// TS-27.0.1. A method a release lacks answers "method not found", which is how
/// the app tells a subsystem that is not there from one that failed.
enum TrueNasVirtSource {
  /// Incus, `virt.*`: the containers of 25.04 and 25.10, and the VMs made on
  /// 25.04.0 and 25.04.1. From 25.04.2 it makes containers only; 27 drops it.
  incus(TrueNasCapabilityArea.virt),

  /// The classic virtual machines, `vm.*`: absent from 25.04.0 and 25.04.1,
  /// back from 25.04.2, and the only VMs from 27.
  vm(TrueNasCapabilityArea.vm),

  /// The containers of 27, `container.*`.
  container(TrueNasCapabilityArea.container);

  const TrueNasVirtSource(this.area);

  /// The capability area that governs this subsystem's writes.
  final TrueNasCapabilityArea area;
}

/// An instance's id as the server takes it: the name Incus gives it, or the
/// number `vm.*` and `container.*` do.
typedef TrueNasVirtRef = ({TrueNasVirtSource source, Object wire});

/// The id the app passes around (routes, provider keys) for instance [number]
/// of [source]: `vm.3`. Incus keeps its bare name, so its links stay as they
/// were, and the two never meet: an Incus name is a host name, with no dot.
String trueNasVirtId(TrueNasVirtSource source, int number) =>
    '${source.name}.$number';

/// The subsystem and the wire id behind an app [id]. The one place that tells
/// the subsystems apart: every call takes an app id and is routed from here.
TrueNasVirtRef trueNasVirtRef(String id) {
  final match = RegExp(r'^(vm|container)\.(\d+)$').firstMatch(id);
  if (match == null) return (source: TrueNasVirtSource.incus, wire: id);
  return (
    source: TrueNasVirtSource.values.byName(match.group(1)!),
    wire: int.parse(match.group(2)!),
  );
}

/// Global Incus virtualization config from `virt.global.config`.
class TrueNasVirtGlobalConfig {
  final String? pool;
  final String? dataset;
  final String state;
  final String? bridge;

  const TrueNasVirtGlobalConfig({
    this.pool,
    this.dataset,
    required this.state,
    this.bridge,
  });

  /// Whether virtualization is initialized and ready to host instances.
  bool get isReady => state.toUpperCase() == 'INITIALIZED' && pool != null;

  factory TrueNasVirtGlobalConfig.fromJson(Map<String, dynamic> json) {
    return TrueNasVirtGlobalConfig(
      pool: stringOrNull(json['pool']),
      dataset: stringOrNull(json['dataset']),
      state: stringOrNull(json['state']) ?? 'UNKNOWN',
      bridge: stringOrNull(json['bridge']),
    );
  }
}

/// A device attached to an instance: a row of `virt.instance.device_list`, or
/// an entry of the `devices` a classic VM and a 27 container carry.
class TrueNasVirtDevice {
  final String name;
  final String type;
  final String description;

  /// A disk of a classic VM, which its page lists apart from the rest.
  final bool isDisk;

  const TrueNasVirtDevice({
    required this.name,
    required this.type,
    required this.description,
    this.isDisk = false,
  });

  /// One of the `devices` of `vm.query` or `container.query`: what it is under
  /// `attributes.dtype`, and the attributes that kind has.
  factory TrueNasVirtDevice.fromAttributes(Map<String, dynamic> json) {
    final attributes = mapOrNull(json['attributes']) ?? const {};
    String? text(String key) => stringOrNull(attributes[key]);
    final model = switch (text('type')?.toUpperCase()) {
      'VIRTIO' => 'VirtIO',
      final other => other,
    };
    final dtype = text('dtype')?.toUpperCase() ?? '';
    TrueNasVirtDevice device(
      String type,
      String? name, {
      String? detail,
      bool isDisk = false,
    }) => TrueNasVirtDevice(
      name: name ?? type,
      type: type,
      description: detail ?? '',
      isDisk: isDisk,
    );
    return switch (dtype) {
      'DISK' => device(
        'Disk',
        _volumeName(text('path')),
        detail: model,
        isDisk: true,
      ),
      'RAW' => device('Disk image', text('path'), detail: model, isDisk: true),
      'CDROM' => device('CD-ROM', text('path')),
      'NIC' => device('Network', text('nic_attach'), detail: model),
      'DISPLAY' => device('Display', model),
      'PCI' => device('PCI', text('pptdev')),
      'USB' => device('USB', text('device') ?? _usbName(attributes['usb'])),
      'FILESYSTEM' => device(
        'Folder',
        text('source'),
        detail: text('target') == null ? null : 'at ${text('target')}',
      ),
      'GPU' => device('GPU', switch (text('gpu_type')) {
        'INTEL' => 'Intel',
        final maker => maker,
      }, detail: text('pci_address')),
      _ => device(dtype.isEmpty ? '—' : dtype, null),
    };
  }

  /// A volume by the name its dataset has: `/dev/zvol/tank/vms/haos` is
  /// `tank/vms/haos`, and a `+` in the path stands for a space.
  static String? _volumeName(String? path) {
    const prefix = '/dev/zvol/';
    if (path == null || !path.startsWith(prefix)) return path;
    return path.substring(prefix.length).replaceAll('+', ' ');
  }

  static String? _usbName(dynamic usb) {
    final ids = mapOrNull(usb);
    final vendor = stringOrNull(ids?['vendor_id']);
    final product = stringOrNull(ids?['product_id']);
    return vendor == null || product == null ? null : '$vendor:$product';
  }

  factory TrueNasVirtDevice.fromJson(Map<String, dynamic> json) {
    final type =
        stringOrNull(json['dev_type']) ?? stringOrNull(json['type']) ?? '—';
    final parts = <String>[];
    for (final key in [
      'source',
      'destination',
      'nic_type',
      'bus',
      'product_id',
    ]) {
      final v = stringOrNull(json[key]);
      if (v != null) parts.add(v);
    }
    return TrueNasVirtDevice(
      name: stringOrNull(json['name']) ?? type,
      type: type,
      description: parts.join(dotSeparator),
    );
  }
}

/// A container or a VM, whichever subsystem runs it.
///
/// Decision 36 once kept this to Incus, because a classic VM made every call
/// site choose between two sets of methods. It no longer does: [id] says which
/// subsystem it belongs to, and `TrueNasVirtApi` routes from it.
class TrueNasVirtInstance {
  /// The app's id: see [trueNasVirtId]. Never the number the server uses.
  final String id;
  final String name;
  final String type; // CONTAINER | VM
  final String status; // RUNNING | STOPPED | ...

  /// Every virtual CPU the guest sees.
  final int? cpuCount;

  /// How a classic VM's CPUs are laid out. Null for the others.
  final ({int sockets, int cores, int threads})? cpuLayout;
  final int? memoryBytes;
  final bool autostart;
  final String? image;

  /// What a classic VM or a 27 container carries in its own row. Incus lists
  /// its devices with a call of their own.
  final List<TrueNasVirtDevice> devices;

  const TrueNasVirtInstance({
    required this.id,
    required this.name,
    required this.type,
    required this.status,
    this.cpuCount,
    this.cpuLayout,
    this.memoryBytes,
    this.autostart = false,
    this.image,
    this.devices = const [],
  });

  TrueNasVirtSource get source => trueNasVirtRef(id).source;
  bool get isIncus => source == TrueNasVirtSource.incus;

  bool get isRunning => status.toUpperCase() == 'RUNNING';
  bool get isVm => type.toUpperCase() == 'VM';

  /// Held in place by `vm.suspend` or by libvirt. `start` refuses it.
  bool get isSuspended => status.toUpperCase() == 'SUSPENDED';

  /// TrueNAS could not read the state of a classic VM.
  bool get isUnread => status.toUpperCase() == 'UNKNOWN';

  factory TrueNasVirtInstance.fromJson(Map<String, dynamic> json) {
    final imageJson = mapOrNull(json['image']);
    String? image;
    if (imageJson != null) {
      final os = stringOrNull(imageJson['os']);
      final release = stringOrNull(imageJson['release']);
      image = [os, release].whereType<String>().join(' ');
      if (image.isEmpty) image = null;
    }
    // `cpu` may be a count or a pinned-core string; keep only integer counts.
    return TrueNasVirtInstance(
      id: stringOrNull(json['id']) ?? stringOrNull(json['name']) ?? '',
      name: stringOrNull(json['name']) ?? '',
      type: stringOrNull(json['type']) ?? 'CONTAINER',
      status: stringOrNull(json['status']) ?? 'UNKNOWN',
      cpuCount: intOrNull(json['cpu']),
      memoryBytes: intOrNull(json['memory']),
      autostart: json['autostart'] == true,
      image: image,
    );
  }

  /// A row of `vm.query`. Memory is in MiB, and the guest sees
  /// `vcpus × cores × threads` CPUs.
  factory TrueNasVirtInstance.fromVm(Map<String, dynamic> json) {
    final sockets = intOrNull(json['vcpus']) ?? 1;
    final cores = intOrNull(json['cores']) ?? 1;
    final threads = intOrNull(json['threads']) ?? 1;
    return TrueNasVirtInstance(
      id: trueNasVirtId(TrueNasVirtSource.vm, intOrNull(json['id']) ?? 0),
      name: stringOrNull(json['name']) ?? '',
      type: 'VM',
      status: _libvirtState(json),
      cpuCount: sockets * cores * threads,
      cpuLayout: (sockets: sockets, cores: cores, threads: threads),
      memoryBytes: _mebibytes(json['memory']),
      autostart: json['autostart'] == true,
      devices: jsonObjects(json['devices'], TrueNasVirtDevice.fromAttributes),
    );
  }

  /// A row of `container.query`. Its memory is a limit in MiB, and null is no
  /// limit rather than an unknown one.
  factory TrueNasVirtInstance.fromContainer(Map<String, dynamic> json) =>
      TrueNasVirtInstance(
        id: trueNasVirtId(
          TrueNasVirtSource.container,
          intOrNull(json['id']) ?? 0,
        ),
        name: stringOrNull(json['name']) ?? '',
        type: 'CONTAINER',
        status: _libvirtState(json),
        memoryBytes: _mebibytes(json['memory']),
        autostart: json['autostart'] == true,
        devices: jsonObjects(json['devices'], TrueNasVirtDevice.fromAttributes),
      );

  /// `status.state`. The middleware answers `ERROR` when it could not ask
  /// libvirt, which says nothing about the guest: unknown, not failed.
  static String _libvirtState(Map<String, dynamic> json) {
    final state = stringOrNull(mapOrNull(json['status'])?['state']);
    return state == null || state.toUpperCase() == 'ERROR' ? 'UNKNOWN' : state;
  }

  static int? _mebibytes(dynamic value) {
    final mebibytes = intOrNull(value);
    return mebibytes == null ? null : mebibytes * 1024 * 1024;
  }
}

/// The containers or the VMs of a server, from every subsystem it has.
class TrueNasVirtListing {
  final List<TrueNasVirtInstance> instances;

  /// The subsystems this server has for this kind, whether or not they
  /// answered.
  final Set<TrueNasVirtSource> sources;

  /// The subsystems that are there and did not answer, with the failure. The
  /// rows of the others are still in [instances], so a count of them is a
  /// floor.
  final Map<TrueNasVirtSource, Object> missed;

  const TrueNasVirtListing(
    this.instances, {
    this.sources = const {TrueNasVirtSource.incus},
    this.missed = const {},
  });

  bool get isPartial => missed.isNotEmpty;
}
