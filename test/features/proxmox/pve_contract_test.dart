import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/domain/pve_access.dart';
import 'package:cupola/features/proxmox/domain/pve_collection.dart';
import 'package:cupola/features/proxmox/domain/pve_form.dart';
import 'package:cupola/features/proxmox/domain/pve_property.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_access_specs.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_administration.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_ceph_specs.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_cluster_specs.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_firewall_specs.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_guest_specs.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_node_specs.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_storage_specs.dart';

/// Every form of Cupola held against what Proxmox VE 9.3 says of its own API:
/// the names, kinds, limits and values of each parameter
/// (`pve_api_9_3.json`, made from the description Proxmox ships with its
/// documentation).
///
/// It works both ways. A field Proxmox does not take fails here, and so does a
/// parameter Proxmox takes that no field asks for and [_leftOut] does not
/// explain: that list is all of what Cupola cannot set, and why.
void main() {
  final api =
      jsonDecode(
            File('test/features/proxmox/pve_api_9_3.json').readAsStringSync(),
          )
          as Map<String, dynamic>;
  final covered = <String, Set<String>>{};

  final wrong = <String>[];
  void need(bool holds, String what) {
    if (!holds) wrong.add(what);
  }

  tearDown(() {
    final found = wrong.toSet().toList();
    wrong.clear();
    expect(found.join('\n'), isEmpty);
  });

  Map<String, dynamic> parametersOf(String route) {
    final found = api[route];
    need(found != null, '$route is not a route of Proxmox');
    return found as Map<String, dynamic>? ?? const {};
  }

  /// `/nodes/{node}/{kind}/{vmid}` as the API writes it: the names in braces
  /// are Cupola's own and need not be the same.
  String route(String verb, String path) {
    String shape(String of) => of
        .replaceAll(RegExp(r'\{kind\}'), 'qemu')
        .replaceAll(RegExp(r'\{[^}]+\}'), '{}');
    final wanted = '$verb ${shape(path)}';
    for (final known in api.keys) {
      if (shape(known) == wanted) return known;
    }
    fail('$verb $path is not a route of Proxmox');
  }

  String numbered(String key, Map<String, dynamic> known) {
    if (known.containsKey(key)) return key;
    final family = key.replaceFirst(RegExp(r'\d+$'), '');
    return known.containsKey('$family[n]') ? '$family[n]' : key;
  }

  void checkField(
    PveField field,
    String on,
    String? type,
    String where, [
    Iterable<PveField> siblings = const [],
  ]) {
    final known = parametersOf(on);
    final key = numbered(field.key == 'disk' ? '${type}0' : field.key, known);
    final reason = '$where: ${field.id} (${field.label}) on $on';
    need(known.containsKey(key), reason);
    if (!known.containsKey(key)) return;
    covered.putIfAbsent(on, () => {}).add(key);
    var spec = known[key] as Map<String, dynamic>;
    final types = spec['ty'] as List<dynamic>?;
    if (types != null && type != null) {
      need(types.contains(type), '$reason is not for $type');
    }
    if (field.part case final part?) {
      final parts = spec['f'] as Map<String, dynamic>?;
      need(parts != null && parts.containsKey(part), '$reason has no $part');
      if (parts == null || !parts.containsKey(part)) return;
      covered[on]!.add('$key.$part');
      final lead = spec['lead'];
      if (lead != null) {
        need(
          kPvePropertyLeads[pveSettingFamily(
                field.key == 'disk' ? '${type}0' : field.key,
              )] ==
              lead,
          '$reason: the part that goes without a name is $lead',
        );
      }
      spec = parts[part] as Map<String, dynamic>;
    }
    final values = (spec['e'] as List<dynamic>?)?.cast<String>();
    if (values != null) {
      if (field is PveChoice) {
        for (final option in field.options) {
          need(
            values.contains(option.value),
            '$reason: ${option.value} is not a value of it',
          );
        }
        if (!field.open && field.source == null) {
          for (final value in values) {
            if (_valuesLeftOut['$key.${field.part ?? ''}']?.contains(value) ??
                false) {
              continue;
            }
            need(
              [field, ...siblings]
                  .whereType<PveChoice>()
                  .where((other) => other.id == field.id)
                  .expand((other) => other.options)
                  .any((option) => option.value == value),
              '$reason does not offer $value',
            );
          }
        }
      }
      if (field is PveFlag) {
        need(values.contains(field.yes) && values.contains(field.no), reason);
      }
    }
    if (field is PveNumber) {
      final min = num.tryParse('${spec['min']}');
      final max = num.tryParse('${spec['max']}');
      if (min != null) {
        need((field.min ?? min - 1) >= min, '$reason from $min');
      }
      if (max != null) {
        need((field.max ?? max + 1) <= max, '$reason up to $max');
      }
    }
  }

  void checkForm(
    PveForm form,
    String where, {
    String? create,
    String? update,
    Set<String> composed = const {},
    Set<String> skip = const {},
  }) {
    for (final type
        in form.types.isEmpty
            ? const [null]
            : form.types.map((type) => type.value)) {
      for (final field in form.fields) {
        if (field.isLocal || skip.contains(field.key)) continue;
        if (field.types.isNotEmpty && !field.types.contains(type)) continue;
        // The other half of a condition on a type nobody chose.
        for (final wanted in field.types) {
          need(
            _types.contains(wanted) ||
                form.types.any((type) => type.value == wanted),
            '$where: ${field.id} is for $wanted, a type the form has not',
          );
        }
        if (create != null && field.on != PveOn.edit) {
          checkField(field, create, type as String?, where, form.fields);
        }
        if (update != null && field.on != PveOn.create) {
          checkField(field, update, type as String?, where, form.fields);
        }
      }
    }
    for (final on in [?create, ?update]) {
      covered.putIfAbsent(on, () => {}).addAll(composed);
      if (form.types.isNotEmpty) covered[on]!.add(form.typeKey);
    }
    final ids = form.fields.map((field) => field.id).toSet();
    for (final field in form.fields) {
      if (field.when case final shown?) {
        need(ids.contains(shown.id), '$where: ${field.id} waits');
      }
    }
  }

  void checkNeed(PveNeed? wanted, String on, String where) {
    // The privileges themselves have to exist.
    for (final privilege in wanted?.anyOf ?? const <String>[]) {
      need(kPvePrivileges.contains(privilege), '$where on $on');
    }
  }

  void checkCommand(
    PveCommand command,
    String where, {
    PveGuestKind kind = PveGuestKind.vm,
    Set<String> composed = const {},
  }) {
    final on = route(
      command.verb,
      command.path.replaceAll('{kind}', kind.wire),
    );
    final known = parametersOf(on);
    covered.putIfAbsent(on, () => {}).addAll(composed);
    for (final key in command.body.keys) {
      if (key.startsWith('{')) continue;
      need(known.containsKey(key), '$where: $key on $on');
      covered[on]!.add(key);
    }
    for (final option in command.options) {
      need(known.containsKey(option.parameter), '$where on $on');
      covered[on]!.add(option.parameter);
    }
    if (command.form case final form?) {
      checkForm(form, where, create: on, composed: composed);
    }
    checkNeed(command.need, on, where);
    need(
      command.care == PveCare.none || command.warning != null,
      '$where asks without saying what happens',
    );
    if (command.verb == 'DELETE') {
      need(command.care != PveCare.none, '$where deletes');
    }
  }

  void checkCollection(PveCollection list, [String? kind]) {
    final where = list.title;
    String at(String path) =>
        kind == null ? path : path.replaceAll('{type}', kind);
    need(api.containsKey(route('GET', list.path)), where);
    final create = list.canCreate
        ? route(list.createVerb, at(list.create ?? list.path))
        : null;
    final update = list.canEdit
        ? route(list.updateVerb, at(list.itemPath))
        : null;
    if (list.form case final form?) {
      final only = kind == null
          ? form
          : PveForm(
              sections: form.sections,
              types: [
                for (final type in form.types)
                  if (type.value == kind) type,
              ],
              sendsType: false,
            );
      checkForm(only, where, create: create, update: update);
    }
    for (final key in list.form?.always ?? const <String>[]) {
      need(parametersOf(update!).containsKey(key), '$where: $key');
    }
    if (list.canDelete) {
      final on = route('DELETE', at(list.itemPath));
      covered.putIfAbsent(on, () => {}).addAll([
        for (final option in list.deleteOptions) option.parameter,
        ...list.deleteBody.keys,
      ]);
      final known = parametersOf(on);
      for (final option in list.deleteOptions) {
        need(known.containsKey(option.parameter), '$where on $on');
      }
      for (final key in list.deleteBody.keys) {
        need(known.containsKey(key), '$where on $on');
      }
    }
    checkNeed(list.need, list.path, where);
    for (final command in [...list.commands, ...list.pageCommands]) {
      checkCommand(command, '$where: ${command.label}');
    }
    if (list.log case final log?) {
      need(api.containsKey(route('GET', log.path)), '$where: ${log.title}');
    }
    for (final child in list.children) {
      checkCollection(child);
    }
  }

  void checkSettings(
    PveSettings settings, {
    PveGuestKind kind = PveGuestKind.vm,
  }) {
    String at(String path) => path.replaceAll('{kind}', kind.wire);
    need(api.containsKey(route('GET', at(settings.path))), settings.title);
    final on = route(settings.verb, at(settings.save ?? settings.path));
    checkForm(settings.form, settings.title, update: on);
    checkNeed(settings.need, on, settings.title);
  }

  void checkEntry(PveEntry entry) {
    switch (entry) {
      case PveCollection():
        if (entry == pveNotificationTargets) {
          for (final kind in pveTargetKinds.keys) {
            checkCollection(entry, kind);
          }
        } else {
          checkCollection(entry);
        }
      case PveSettings() when entry == pveCephFlags:
        // One switch for each, on a route of its own shape.
        final flags = parametersOf('PUT /cluster/ceph/flags');
        covered['PUT /cluster/ceph/flags'] = {
          for (final field in entry.form.fields) field.key,
        };
        for (final field in entry.form.fields) {
          need(flags.containsKey(field.key), 'Ceph flag ${field.key}');
        }
      case PveSettings():
        checkSettings(entry);
      case PveReport():
        final on = route('GET', entry.path);
        for (final key in entry.query.keys) {
          need((api[on] as List).contains(key), '${entry.title}: $key');
        }
      case PveCommand():
        checkCommand(entry, entry.label);
      case PvePageEntry():
        break;
    }
  }

  test('every entry of the administration is Proxmox\'s own', () {
    for (final area in [
      ...pveDatacenter,
      ...pveNodeAreas,
      ...pveGuestAreas(PveGuestKind.vm),
      ...pveGuestAreas(PveGuestKind.container),
    ]) {
      area.entries.forEach(checkEntry);
    }
    covered['POST /cluster/replication']!.add('id');
  });

  test('the storages, their jobs and the rest of the pages', () {
    [
      pveStorages,
      pveBackupJobs,
      pveInterfaces,
      pveVolumeSettings,
      pveSnapshotSettings,
      ...pveFirewallEntries(pveVnetFirewall),
    ].forEach(checkEntry);
  });

  test('the commands', () {
    for (final command in [
      ...pveHaCommands,
      ...pveSubscriptionCommands,
      ...pveNodePower,
      pveNodeWake,
      ...pveNodeMaintenance,
      pveApplyNetwork,
      pveRevertNetwork,
      pveInitDisk,
      ...pveCertificateCommands,
      pveRefreshUpdates,
      pveAddRepository,
      pveDownload,
      pvePullImage,
      pveNewVolume,
      pveBackUpNow,
      pveRollbackCommand,
      pveDeleteSnapshotCommand,
    ]) {
      checkCommand(command, command.label);
    }
  });

  group('guests', () {
    const vmConfig = 'PUT /nodes/{node}/qemu/{vmid}/config';
    const ctConfig = 'PUT /nodes/{node}/lxc/{vmid}/config';

    test('a VM', () {
      checkCommand(
        pveNewVm,
        'Create VM',
        composed: {'boot', 'ide[n]', 'efidisk0', 'tpmstate0'},
      );
      PveForm of(List<PveField> fields) =>
          PveForm(sections: [PveSection('', fields)]);
      checkForm(of(pveCpuFields), 'CPU', update: vmConfig);
      checkForm(of(pveMemoryFields), 'Memory', update: vmConfig);
      checkForm(of(pveSystemFields), 'System', update: vmConfig);
      checkForm(of(pveDisplayFields), 'Display', update: vmConfig);
      checkForm(pveVmOptionsForm, 'Options', update: vmConfig);
      checkForm(pveBootForm(const ['scsi0']), 'Boot', update: vmConfig);
      checkForm(pveCloudInitForm(const [0]), 'Cloud-init', update: vmConfig);
      for (final bus in kPveDiskBuses.keys) {
        final key = '${bus}0';
        for (final field in [
          ...pveDiskFields(key),
          ...pveDiskLimitFields(key),
        ]) {
          if (field.types.isEmpty || field.types.contains(bus)) {
            checkField(field, vmConfig, null, 'Disk on $bus');
          }
        }
        covered[vmConfig]!.addAll({
          for (final part in ['file', 'format', 'import-from', 'media', 'size'])
            '$bus[n].$part',
        });
      }
      checkForm(pveAddDiskForm(const []), 'New disk', update: vmConfig);
      checkForm(of(pveNetFields('net0')), 'Network card', update: vmConfig);
      for (final device in pveVmDevices) {
        final key = device.numbered ? '${device.family}0' : device.family;
        checkForm(
          pveAddDeviceForm(device, key),
          device.label,
          create: vmConfig,
        );
      }
    });

    test('a container', () {
      checkCommand(
        pveNewContainer,
        'Create container',
        composed: {'rootfs.volume', 'rootfs.size'},
      );
      PveForm of(List<PveField> fields) =>
          PveForm(sections: [PveSection('', fields)]);
      checkForm(of(pveContainerResourceFields), 'Resources', update: ctConfig);
      checkForm(of(pveContainerDnsFields), 'DNS', update: ctConfig);
      checkForm(pveContainerOptionsForm, 'Options', update: ctConfig);
      checkForm(of(pveContainerNetFields('net0')), 'Card', update: ctConfig);
      checkForm(of(pveMountFields('rootfs')), 'Root disk', update: ctConfig);
      checkForm(of(pveMountFields('mp0')), 'Mount point', update: ctConfig);
      checkForm(pveAddMountForm('mp0'), 'New mount point', create: ctConfig);
    });

    test('what one does to them', () {
      for (final kind in PveGuestKind.values) {
        for (final command in [
          ...pvePowerCommands(kind),
          pveCloneCommand(kind),
          pveMigrateCommand(kind, running: true),
          pveMigrateCommand(kind, running: false),
          pveTemplateCommand(kind),
          pveDeleteCommand(kind),
          pveMoveDiskCommand(kind, 'scsi0'),
          pveReassignDiskCommand(kind, 'scsi0'),
          pveResizeDiskCommand(kind, 'scsi0'),
          pveDetachDiskCommand(kind, 'scsi0'),
          pveDeleteDiskCommand(kind, 'scsi0'),
          pveRevertCommand('cores'),
          pveSnapshotCommand(kind, running: true),
        ]) {
          checkCommand(command, '${kind.word}: ${command.label}', kind: kind);
        }
        checkCommand(
          pveRemoteMigrateCommand(kind, running: true),
          'Another cluster',
          kind: kind,
          composed: {'target-endpoint'},
        );
        checkSettings(pveGuestNotes, kind: kind);
        for (final over in [true, false]) {
          final restore = pveRestoreCommand(kind, over: over);
          checkCommand(restore, restore.label);
        }
      }
    });
  });

  tearDownAll(() {
    final missing = <String>[];
    bool explained(String on, String key) =>
        _always.contains(key) ||
        _leftOut.containsKey(key) ||
        (_leftOutOf[on]?.containsKey(key) ?? false) ||
        // What a form to create does not ask is set on the page of what it
        // created.
        (_setLater[on] != null &&
            (covered[_setLater[on]]!.contains(key) ||
                (_leftOutOf[_setLater[on]]?.containsKey(key) ?? false)));
    for (final MapEntry(key: on, value: seen) in covered.entries) {
      for (final MapEntry(:key, :value) in parametersOf(on).entries) {
        if (on.contains('{$key}')) continue;
        if (!seen.contains(key)) {
          if (!explained(on, key)) missing.add('$on: $key');
          continue;
        }
        final parts =
            (value as Map<String, dynamic>)['f'] as Map<String, dynamic>?;
        if (parts == null || !seen.any((id) => id.startsWith('$key.'))) {
          continue;
        }
        for (final part in parts.keys) {
          final id = '$key.$part';
          final family = '*.$part';
          if (seen.contains(id) || explained(on, id) || explained(on, family)) {
            continue;
          }
          missing.add('$on: $id');
        }
      }
    }
    for (final on in api.keys) {
      if (on.startsWith('GET ') || covered.containsKey(on)) continue;
      if (_routes.containsKey(on)) continue;
      // Declared once for both kinds of guest, with the kind in the path.
      final twin = on.replaceFirst('/lxc/', '/qemu/');
      if (on.contains('/firewall/') && covered.containsKey(twin)) continue;
      if (on.contains('/snapshot/') && covered.containsKey(twin)) continue;
      missing.add(on);
    }
    expect(
      missing.join('\n'),
      isEmpty,
      reason:
          'Proxmox takes these and no field asks for them. Add a field, or '
          'say why not in the lists below.',
    );
  });
}

/// The types a condition may name that a form does not list itself: the kinds of
/// a guest, the buses of a disk, and what a firewall or a node's network has
/// under another name.
final _types = {
  ...kPveDiskBuses.keys,
  ...pveTargetKinds.keys,
  'in',
  'out',
  'forward',
  'group',
  'vm',
  'OVSPort',
  'eth',
  'alias',
};

/// Said by every save on its own.
const _always = {'delete', 'digest', 'lock-token', 'revert', 'node'};

const _vmConfig = 'PUT /nodes/{node}/qemu/{vmid}/config';
const _ctConfig = 'PUT /nodes/{node}/lxc/{vmid}/config';

/// The guest's own page asks for what the form to create it did not.
const _setLater = {
  'POST /nodes/{node}/qemu': _vmConfig,
  'POST /nodes/{node}/lxc': _ctConfig,
};

const _root = 'Only root@pam signed in with its password can set it.';
const _old = 'An older name of something else in the form.';
const _inside = 'Between the nodes of a cluster, never for a person.';
const _own = 'Proxmox writes it by itself.';
const _default = 'Not asked by the web interface either: its default holds.';

/// What Proxmox takes and Cupola does not offer, and why. `kPve…RootOnly`
/// gives the command for the ones only root@pam can set.
const _leftOut = <String, String>{
  'skiplock': _root,
  'dumpdir': _root,
  'tmpdir': _root,
  'script': _root,
  'args': _root,
  'affinity': _root,
  'amd-sev': _root,
  'arch': _root,
  'hugepages': _root,
  'intel-tdx': _root,
  'ivshmem': _root,
  'keephugepages': _root,
  'parallel[n]': _root,
  'vmgenid': _root,
  'lock': _root,
  'dev[n]': _root,
  'quiet': _default,
  'stdout': _inside,
  'job-id': _inside,
  'migratedfrom': _inside,
  'migration_network': _inside,
  'migration_type': _inside,
  'nets-host-mtu': _inside,
  'stateuri': _inside,
  'force-cpu': _inside,
  'nocheck': _inside,
  'keepActive': _inside,
  'target-digest': _inside,
  'targetstorage': _inside,
  'with-conntrack-state': _default,
  'sync-time-on-resume': _default,
  'skip-config-check': _default,
  'resource-type': _own,
  'maxworkers': _old,
  'append': 'The form sends the whole list instead.',
  'bootdisk': _old,
  'cdrom': _old,
  'smp': _old,
  'boot.legacy': _old,
  'template': 'Convert to template does it.',
  'release-lock': _default,
  'unused[n]': 'Attached again from the page, through its volume.',
  'allow-identity-mismatch': _default,
  'smbios1.base64': 'The form writes its texts that way by itself.',
  '*.bps': _bytes,
  '*.bps_rd': _bytes,
  '*.bps_wr': _bytes,
  'unprivileged': 'Fixed once the container is there.',
  'mkdir': _old,
};

const _bytes = 'The same limit as mbps, which the form asks for, in bytes.';
const _composed = 'The form puts it together from its own questions.';

const _leftOutOf = <String, Map<String, String>>{
  _vmConfig: {
    'efidisk0.file': _composed,
    'efidisk0.size': _own,
    'efidisk0.import-from': _default,
    'efidisk0.ms-cert': _own,
    'tpmstate0.file': _composed,
    'tpmstate0.size': _own,
    'tpmstate0.import-from': _default,
    'hostpci[n].host': _root,
    'usb[n].host': _root,
    'force': 'Unlinking a disk has a route of its own, which the page uses.',
  },
  'PUT /cluster/sdn/vnets/{vnet}/ips': {
    'vmid': 'Sent back as it is.',
    'zone': 'Sent back as it is.',
  },
  'DELETE /nodes/{node}/san/nvmeof/controller/{controller}': {
    'portal': _default,
    'subsysnqn': _default,
  },
  'POST /nodes/{node}/lxc/{vmid}/migrate': {'online': _experiment},
  'POST /nodes/{node}/lxc/{vmid}/remote_migrate': {
    'online': _experiment,
    'timeout': _default,
    'allow-new-uid': _default,
  },
  'DELETE /nodes/{node}/lxc/{vmid}': {
    'force': 'It destroys one that runs. Cupola asks to stop it first.',
  },
  _ctConfig: {
    'hookscript': _root,
    'features.force_rw_sys': _root,
    'features.fuse': _root,
    'features.keyctl': _root,
    'features.mknod': _root,
    'features.mount': _root,
    'net[n].type': 'There is one, veth, and it is the default.',
    'mp[n].volume': _composed,
    'mp[n].size': 'Resize does it.',
    'rootfs.volume': _composed,
    'rootfs.size': 'Resize does it.',
  },
  'POST /nodes/{node}/qemu': {
    'import-working-storage': _default,
    'reboot': _inside,
  },
  'PUT /cluster/options': {
    'migration_unsecure': _old,
    'notify.target-fencing': _old,
    'notify.target-package-updates': _old,
    'notify.target-replication': _old,
  },
  'POST /access/domains': {
    'sync-defaults-options.full': _old,
    'sync-defaults-options.purge': _old,
  },
  'PUT /access/domains/{realm}': {
    'sync-defaults-options.full': _old,
    'sync-defaults-options.purge': _old,
  },
  'POST /access/domains/{realm}/sync': {'full': _old, 'purge': _old},
  'PUT /pools': {'comment': 'The form of the pool sets it.'},
  'PUT /pools/{poolid}': {
    'allow-move': _members,
    'network': _members,
    'storage': _members,
    'vms': _members,
  },
  'POST /cluster/sdn/vnets': {'type': 'There is one, and it is the default.'},
  'POST /cluster/sdn/dns': {
    'reversev6mask': 'A slip in its schema: Proxmox 9.3 refuses it.',
  },
  'POST /cluster/ha/resources': {'type': _own},
  'POST /cluster/ha/groups': {'type': _own},
  'PUT /storage/{storage}': {
    'format': _fixed,
    'pool': _fixed,
    'snapshot-as-volume-chain': _fixed,
  },
  'POST /cluster/backup': _backupJob,
  'PUT /cluster/backup/{id}': _backupJob,
  'POST /nodes/{node}/vzdump': {
    'all': 'One guest at a time. A job runs with its own settings.',
    'exclude': 'One guest at a time. A job runs with its own settings.',
    'pool': 'One guest at a time. A job runs with its own settings.',
    'stop': _inside,
  },
  'POST /nodes/{node}/network': _address,
  'PUT /nodes/{node}/network/{iface}': _address,
  'POST /cluster/replication': {'remove_job': _own, 'source': _own},
  'PUT /cluster/replication/{id}': {'remove_job': _own, 'source': _own},
  'POST /cluster/firewall/rules': _position,
  'POST /cluster/firewall/groups/{group}': _position,
  'POST /nodes/{node}/firewall/rules': _position,
  'POST /nodes/{node}/qemu/{vmid}/firewall/rules': _position,
  'POST /cluster/sdn/vnets/{vnet}/firewall/rules': _position,
  'PUT /cluster/firewall/rules/{pos}': _position,
  'PUT /cluster/firewall/groups/{group}/{pos}': _position,
  'PUT /nodes/{node}/firewall/rules/{pos}': _position,
  'PUT /nodes/{node}/qemu/{vmid}/firewall/rules/{pos}': _position,
  'PUT /cluster/sdn/vnets/{vnet}/firewall/rules/{pos}': _position,
  'PUT /nodes/{node}/network': {'regenerate-frr': _default},
  'POST /nodes/{node}/disks/initgpt': {'uuid': _default},
  'POST /nodes/{node}/apt/update': {'notify': _default},
  'POST /nodes/{node}/qemu/{vmid}/agent/set-user-password': {
    'crypted': _default,
  },
  'POST /nodes/{node}/qemu/{vmid}/agent/file-write': {'encode': _own},
  'POST /nodes/{node}/qemu/{vmid}/status/start': {
    'machine': _inside,
    'timeout': _default,
  },
  'POST /nodes/{node}/qemu/{vmid}/status/shutdown': {
    'timeout': 'Set in the options of the guest.',
  },
  'POST /nodes/{node}/lxc/{vmid}/status/shutdown': {
    'timeout': 'Set in the options of the guest.',
  },
  'POST /nodes/{node}/qemu/{vmid}/status/reboot': {
    'timeout': 'Set in the options of the guest.',
  },
  'POST /nodes/{node}/lxc/{vmid}/status/reboot': {
    'timeout': 'Set in the options of the guest.',
  },
  'POST /nodes/{node}/qemu/{vmid}/status/stop': {'timeout': _default},
  'POST /nodes/{node}/qemu/{vmid}/status/suspend': {
    'statestorage': 'Set in the options of the guest.',
  },
  'POST /nodes/{node}/lxc/{vmid}/status/start': {'debug': _default},
  'POST /nodes/{node}/qemu/{vmid}/migrate': {'force': _root},
  'POST /nodes/{node}/qemu/{vmid}/template': {'disk': _default},
  'PUT /nodes/{node}/qemu/{vmid}/resize': {'size': _composed},
  'PUT /nodes/{node}/lxc/{vmid}/resize': {'size': _composed},
  'POST /nodes/{node}/qemu/{vmid}/remote_migrate': {'allow-new-uid': _default},
};

const _members = 'Add and Remove members do it, on the newer route.';
const _fixed = 'Fixed once the storage is there: its web page dims it too.';
const _address = {
  'address': _old,
  'address6': _old,
  'netmask': _old,
  'netmask6': _old,
};
const _position = {
  'pos': 'A new rule goes first, and moves from there.',
  'moveto': 'The list moves it.',
};
const _backupJob = {
  'all': _composed,
  'dow': _old,
  'id': _own,
  'remove': _old,
  'starttime': _old,
  'stop': _inside,
};

/// Writes of Proxmox that no declaration makes. The ones a page makes by hand
/// say `_page`, and the rest say why Cupola never does.
const _routes = <String, String>{
  'DELETE /nodes/{node}/storage/{storage}/content/{volume}': _page,
  'DELETE /nodes/{node}/storage/{storage}/prunebackups': _page,
  'DELETE /nodes/{node}/tasks/{upid}': _page,
  'POST /nodes/{node}/aplinfo': _page,
  'POST /nodes/{node}/apt/repositories': _page,
  'POST /nodes/{node}/qemu/{vmid}/agent/exec': _page,
  'POST /nodes/{node}/qemu/{vmid}/config': _page,
  'POST /nodes/{node}/qemu/{vmid}/monitor': _page,
  'POST /nodes/{node}/storage/{storage}/upload': _page,
  'PUT /nodes/{node}/qemu/{vmid}/sendkey': _page,
  'POST /nodes/{node}/termproxy': _page,
  'POST /nodes/{node}/lxc/{vmid}/termproxy': _page,
  'POST /nodes/{node}/lxc/{vmid}/vncproxy':
      'The text console shows the same thing, and reads better on a phone.',
  'POST /nodes/{node}/qemu/{vmid}/termproxy': _page,
  'POST /nodes/{node}/qemu/{vmid}/vncproxy': _page,
  'POST /nodes/{node}/lxc/{vmid}/spiceproxy': _spice,
  'POST /nodes/{node}/qemu/{vmid}/spiceproxy': _spice,
  'POST /access/tfa/{userid}': _password,
  'PUT /access/tfa/{userid}/{id}': _password,
  'DELETE /access/tfa/{userid}/{id}': _password,
  'PUT /access/password': _password,
  'POST /access/ticket': _token,
  'POST /access/vncticket': _token,
  'POST /access/openid/auth-url': _token,
  'POST /access/openid/login': _token,
  'POST /cluster/acme/account': _root,
  'PUT /cluster/acme/account/{name}': _root,
  'DELETE /cluster/acme/account/{name}': _root,
  'POST /cluster/config': _root,
  'POST /cluster/config/join': _root,
  'POST /cluster/config/nodes/{node}': _root,
  'DELETE /cluster/config/nodes/{node}': _root,
  'POST /nodes/{node}/ceph/osd': _root,
  'DELETE /nodes/{node}/ceph/osd/{osdid}': _root,
  'PUT /nodes/{node}/disks/wipedisk': _root,
  'POST /nodes/{node}/execute': _root,
  'POST /nodes/{node}/storage/{storage}/content/{volume}': _root,
  'POST /nodes/{node}/lxc/{vmid}/mtunnel': _inside,
  'POST /nodes/{node}/qemu/{vmid}/mtunnel': _inside,
  'POST /nodes/{node}/qemu/{vmid}/dbus-vmstate': _inside,
  'POST /nodes/{node}/lxc/{vmid}/status/resume': _experiment,
  'POST /nodes/{node}/lxc/{vmid}/status/suspend': _experiment,
  'POST /nodes/{node}/qemu/{vmid}/agent': _twin,
  'POST /nodes/{node}/qemu/{vmid}/agent/shutdown': _twin,
  'POST /nodes/{node}/qemu/{vmid}/agent/suspend-hybrid': _twin,
  'POST /nodes/{node}/qemu/{vmid}/agent/ping': _twin,
  'POST /nodes/{node}/qemu/{vmid}/agent/fsfreeze-status': _twin,
  'POST /nodes/{node}/ceph/restart-bulk': _twin,
  'PUT /cluster/ceph/flags/{flag}': _twin,
  'PUT /cluster/sdn/prefix-lists/{id}': _twin,
  'DELETE /pools': _twin,
  'POST /nodes/{node}/vncshell': 'The text shell, which works with a token.',
  'POST /nodes/{node}/spiceshell': 'It opens another program.',
};

const _page = 'A page makes it.';

const _spice =
    'SPICE needs a viewer of its own, and VNC shows the same screen.';
const _password = 'Proxmox wants the password of whoever asks, never a token.';
const _token = 'Cupola signs in with a token and never with a password.';
const _experiment = 'Experimental, and gone from the web interface.';
const _twin = 'Another command of the app does the same.';

/// Values of a choice that are not offered.
const _valuesLeftOut = <String, Set<String>>{
  // Another word for `started`.
  'state.': {'enabled'},
  // Another word for `lzo`.
  'compress.': {'1'},
  // Formats QEMU reads and Proxmox makes no disk in.
  'efidisk0.format': {'qcow', 'qed', 'cloop'},
};
