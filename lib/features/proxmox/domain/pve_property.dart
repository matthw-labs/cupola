/// Proxmox's property strings: many settings in one value, such as
/// `virtio=BC:24:11:2E:6F:01,bridge=vmbr0,firewall=1`.
///
/// A form edits a few parts of one and has to give back the rest as it found
/// it, including the parts a newer release added and Cupola has never heard
/// of. So a string is read into its parts, in order, and written back from
/// them.
library;

/// The part a property string may start with and leave unnamed: the `file` of
/// `local-lvm:vm-100-disk-0,size=32G`. By the name of the setting, without its
/// number.
const Map<String, String> kPvePropertyLeads = {
  'acmedomain': 'domain',
  'agent': 'enabled',
  'amd-sev': 'type',
  'boot': 'legacy',
  'cpu': 'cputype',
  'dev': 'path',
  'efidisk': 'file',
  'fleecing': 'enabled',
  'hostpci': 'host',
  'ide': 'file',
  'intel-tdx': 'type',
  'link': 'address',
  'log_ratelimit': 'enable',
  'machine': 'type',
  'migration': 'type',
  'mp': 'volume',
  'net': 'model',
  'replication': 'type',
  'rng': 'source',
  'rootfs': 'volume',
  'sata': 'file',
  'scsi': 'file',
  'startup': 'order',
  'tpmstate': 'file',
  'usb': 'host',
  'vga': 'type',
  'virtio': 'file',
  'virtiofs': 'dirid',
  'wakeonlan': 'mac',
  'watchdog': 'model',
};

/// The name of a numbered setting without its number: `net` for `net0`.
/// `smbios1` has a number that is part of its name.
String pveSettingFamily(String key) =>
    key == 'smbios1' ? key : key.replaceFirst(RegExp(r'\d+$'), '');

/// The number of a numbered setting, or null.
int? pveSettingNumber(String key) =>
    int.tryParse(RegExp(r'\d+$').firstMatch(key)?.group(0) ?? '');

/// The network cards a VM can have, which is also how their part is spelled:
/// `virtio=<address>` stands for a model and an address at once.
const List<String> kPveNetModels = [
  'virtio',
  'e1000',
  'e1000e',
  'vmxnet3',
  'rtl8139',
  'e1000-82540em',
  'e1000-82544gc',
  'e1000-82545em',
  'i82551',
  'i82557b',
  'i82559er',
  'ne2k_isa',
  'ne2k_pci',
  'pcnet',
];

/// The parts of [text], a value of the setting [key], by name.
Map<String, String> pvePropertyParts(String key, String? text) {
  final parts = <String, String>{};
  if (text == null || text.isEmpty) return parts;
  final family = pveSettingFamily(key);
  final lead = kPvePropertyLeads[family];
  for (final (index, piece) in text.split(',').indexed) {
    if (piece.isEmpty) continue;
    final cut = piece.indexOf('=');
    if (cut < 0) {
      // Only the first piece can go without a name.
      if (index == 0 && lead != null) parts[lead] = piece;
      continue;
    }
    final name = piece.substring(0, cut);
    final value = piece.substring(cut + 1);
    if (family == 'net' && kPveNetModels.contains(name)) {
      parts['model'] = name;
      parts['macaddr'] = value;
    } else {
      parts[name] = value;
    }
  }
  return parts;
}

/// [parts] as Proxmox takes them for the setting [key], or null with none.
String? pvePropertyText(String key, Map<String, String> parts) {
  if (parts.isEmpty) return null;
  final family = pveSettingFamily(key);
  final lead = kPvePropertyLeads[family];
  final rest = {...parts};
  final out = <String>[];
  if (family == 'net' && rest.containsKey('model')) {
    final model = rest.remove('model')!;
    final address = rest.remove('macaddr');
    out.add(address == null ? model : '$model=$address');
  } else if (lead != null && rest.containsKey(lead)) {
    out.add(rest.remove(lead)!);
  }
  for (final MapEntry(:key, :value) in rest.entries) {
    out.add('$key=$value');
  }
  return out.join(',');
}
