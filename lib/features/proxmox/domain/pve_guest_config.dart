/// The settings of a guest: what it runs with now, what it takes the next time
/// it starts, and the devices among them.
library;

import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/utils/string_utils.dart';
import 'package:cupola/core/utils/unit_space.dart';
import 'package:cupola/features/proxmox/domain/pve_collection.dart';
import 'package:cupola/features/proxmox/domain/pve_form.dart';
import 'package:cupola/features/proxmox/domain/pve_property.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_guest_specs.dart';

/// Both sides of a guest's settings, from the one read that has them
/// (`…/pending`).
class PveGuestConfig {
  const PveGuestConfig({
    required this.now,
    required this.next,
    required this.waiting,
  });

  factory PveGuestConfig.fromPending(Object? body) {
    final now = <String, dynamic>{};
    final next = <String, dynamic>{};
    final waiting = <String>{};
    for (final row in mapRows(body)) {
      final key = stringOrNull(row['key']);
      if (key == null) continue;
      if (row['value'] case final value?) now[key] = value;
      if (row['delete'] != null) {
        waiting.add(key);
      } else if (row['pending'] case final pending?) {
        next[key] = pending;
        waiting.add(key);
      } else if (row['value'] case final value?) {
        next[key] = value;
      }
    }
    return PveGuestConfig(now: now, next: next, waiting: waiting);
  }

  /// What it runs with.
  final PveRow now;

  /// What it will start with, which is what a form edits.
  final PveRow next;

  /// The settings that differ until it starts again.
  final Set<String> waiting;

  /// The settings that wait, in a steady order. The digest is Proxmox's own
  /// mark on the file, never something a person changed.
  List<String> get waitingSettings =>
      waiting.where((key) => key != 'digest').toList()..sort();

  /// Every setting on either side: a device about to go still has its place.
  Set<String> get keys => {...now.keys, ...next.keys};

  /// The numbers of its network cards.
  List<int> get cards => [
    for (final key in next.keys)
      if (pveSettingFamily(key) == 'net') ?pveSettingNumber(key),
  ]..sort();

  bool get hasCloudInit =>
      next.entries.any((entry) => pveIsCloudInitDrive(entry.key, entry.value));
}

bool pveIsCloudInitDrive(String key, Object? value) =>
    pveIsDiskKey(key) && '$value'.contains('cloudinit');

bool pveIsDrive(String key, Object? value) =>
    pveIsDiskKey(key) && '$value'.contains('media=cdrom');

/// Which card of the hardware page a setting is on.
enum PveDeviceGroup { disks, network, other }

/// Null for a setting that is no device.
PveDeviceGroup? pveDeviceGroupOf(String key) {
  if (pveIsDiskKey(key)) return PveDeviceGroup.disks;
  final family = pveSettingFamily(key);
  final numbered = pveSettingNumber(key) != null;
  if (key == 'rootfs' ||
      numbered &&
          const {'mp', 'unused', 'efidisk', 'tpmstate'}.contains(family)) {
    return PveDeviceGroup.disks;
  }
  if (numbered && family == 'net') return PveDeviceGroup.network;
  final device = pveDeviceOf(key);
  return device != null ||
          numbered && const {'dev', 'parallel'}.contains(family)
      ? PveDeviceGroup.other
      : null;
}

/// What [key] is among the things that can be added to a VM.
PveDevice? pveDeviceOf(String key) {
  final family = pveSettingFamily(key);
  return pveVmDevices
      .where(
        (device) => device.numbered
            ? device.family == family && pveSettingNumber(key) != null
            : device.family == key,
      )
      .firstOrNull;
}

/// The devices of [group], disks first the one it starts from, then by name
/// and number, the unused ones last.
List<String> pveDevicesIn(PveGuestConfig config, PveDeviceGroup group) {
  int rank(String key) => switch (pveSettingFamily(key)) {
    'rootfs' => 0,
    'unused' => 2,
    _ => 1,
  };
  return [
    for (final key in config.keys)
      if (pveDeviceGroupOf(key) == group) key,
  ]..sort((a, b) {
    final byRank = rank(a).compareTo(rank(b));
    if (byRank != 0) return byRank;
    final byFamily = pveSettingFamily(a).compareTo(pveSettingFamily(b));
    if (byFamily != 0) return byFamily;
    return (pveSettingNumber(a) ?? 0).compareTo(pveSettingNumber(b) ?? 0);
  });
}

/// The line under a device's name: the two or three parts of its value that
/// tell it from the others.
String pveDeviceDetail(String key, Object? value) {
  final text = pveSettingText(value) ?? '';
  final parts = pvePropertyParts(key, text);
  final family = pveSettingFamily(key);
  if (family == 'unused') return text;
  if (pveIsDrive(key, value)) {
    final file = parts['file'] ?? '';
    return switch (file) {
      'none' => 'Empty',
      'cdrom' => 'The drive of the node',
      _ when file.contains('cloudinit') => file.split(':').first,
      _ => file.split('/').last,
    };
  }
  final volume = parts['file'] ?? parts['volume'];
  if (volume != null) {
    return [
      volume.split(':').first,
      if (parts['size'] case final size?) pveSizeWords(size),
      if (family == 'mp') ?parts['mp'],
    ].join(dotSeparator);
  }
  if (family == 'net') {
    return [
      // A container's card has a name, a VM's a model.
      ?parts['name'] ?? parts['model'],
      ?parts['bridge'],
      if (parts['tag'] case final tag?) 'VLAN $tag',
      ?parts['ip'],
      if (parts['link_down'] == '1') 'unplugged',
    ].join(dotSeparator);
  }
  return text.replaceAll(',', dotSeparator);
}

/// A size as Proxmox writes it, `32G`, the way the rest of the app does:
/// `32 GB`. Anything else is left as it stands.
String pveSizeWords(String size) {
  final match = RegExp(r'^(\d+(?:\.\d+)?)([KMGT])$').firstMatch(size);
  return match == null ? size : withUnit(match[1]!, '${match[2]}B');
}

/// Where a disk is and how big, which no form edits: a disk moves and grows
/// through commands of its own.
Map<String, String> pveDiskFacts(String key, Object? value) {
  final family = pveSettingFamily(key);
  if (pveIsDrive(key, value) ||
      !(pveIsDiskKey(key) || family == 'rootfs' || family == 'mp')) {
    return const {};
  }
  final parts = pvePropertyParts(key, pveSettingText(value) ?? '');
  final volume = parts['file'] ?? parts['volume'] ?? '';
  final cut = volume.indexOf(':');
  return {
    if (cut > 0) 'Storage': volume.substring(0, cut),
    if (parts['size'] case final size?) 'Size': pveSizeWords(size),
  };
}

/// `2 cores in 1 socket · host`.
String pveProcessorWords(PveRow config) {
  final cores = intOrNull(config['cores']) ?? 1;
  final sockets = intOrNull(config['sockets']) ?? 1;
  final model = pvePropertyParts(
    'cpu',
    pveSettingText(config['cpu']),
  )['cputype'];
  return [
    if (sockets == 1)
      countLabel(cores, 'core')
    else
      '${countLabel(cores, 'core')} in each of $sockets sockets',
    ?model,
  ].join(dotSeparator);
}

/// The addresses a guest told somebody it has: a VM through its agent, a
/// container because the node looks. The loopback and the ones a card gives
/// itself are left out.
List<String> pveAddressesIn(Object? body) {
  final rows = mapRows(mapOrNull(body)?['result'] ?? body);
  final four = <String>[];
  final six = <String>[];
  for (final row in rows) {
    if (row['name'] == 'lo') continue;
    for (final entry in mapRows(row['ip-addresses'])) {
      final address = stringOrNull(entry['ip-address']);
      if (address == null ||
          address.startsWith('127.') ||
          address == '::1' ||
          address.toLowerCase().startsWith('fe80')) {
        continue;
      }
      (address.contains(':') ? six : four).add(address);
    }
  }
  return [...four, ...six];
}
