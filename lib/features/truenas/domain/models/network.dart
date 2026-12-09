import 'package:cupola/core/utils/dynamic_map_utils.dart';

/// One configured IP address of an interface: the `aliases` a
/// `interface.update` takes, `{type, address, netmask}` with the prefix length
/// as an integer.
class TrueNasAlias {
  final String type;
  final String address;
  final int netmask;

  const TrueNasAlias({
    required this.type,
    required this.address,
    required this.netmask,
  });

  bool get isIpv4 => type.toUpperCase() == 'INET';

  /// The shape `interface.update` takes: exactly these three keys.
  Map<String, Object?> toJson() => {
    'type': type,
    'address': address,
    'netmask': netmask,
  };

  /// Null for an entry missing its address, its type or a whole prefix.
  static TrueNasAlias? fromJson(Object? raw) {
    final map = mapOrNull(raw);
    final type = stringOrNull(map?['type'])?.toUpperCase();
    final address = stringOrNull(map?['address']);
    final netmask = intOrNull(map?['netmask']);
    if (type == null || address == null || netmask == null) return null;
    return TrueNasAlias(type: type, address: address, netmask: netmask);
  }
}

/// A network interface from `interface.query`.
class TrueNasInterface {
  final String name;
  final String type;
  final String? linkState;
  final List<String> addresses;

  /// Whether IPv4 comes from DHCP (`ipv4_dhcp`). Null when the server did not
  /// say, so no DHCP or fixed-address word is drawn for it.
  final bool? ipv4Dhcp;

  /// The addresses TrueNAS holds for the interface (`aliases`, not the live
  /// state). Null when the server did not send them: the page then cannot
  /// write an address, since a write sends the whole list.
  final List<TrueNasAlias>? configuredAliases;

  /// The configured MTU, VLAN tag and parent, bridge members and LAG ports,
  /// read only on the interface page.
  final int? mtu;
  final int? vlanTag;
  final String? vlanParent;
  final List<String> bridgeMembers;
  final List<String> lagPorts;

  const TrueNasInterface({
    required this.name,
    required this.type,
    this.linkState,
    this.addresses = const [],
    this.ipv4Dhcp,
    this.configuredAliases,
    this.mtu,
    this.vlanTag,
    this.vlanParent,
    this.bridgeMembers = const [],
    this.lagPorts = const [],
  });

  bool get isUp => (linkState ?? '').toUpperCase().contains('UP');

  factory TrueNasInterface.fromJson(Map<String, dynamic> json) {
    final state = mapOrNull(json['state']);
    final aliasesJson = state?['aliases'];
    final addresses = <String>[];
    if (aliasesJson is List) {
      for (final alias in aliasesJson) {
        final map = mapOrNull(alias);
        final type = stringOrNull(map?['type'])?.toUpperCase();
        final address = stringOrNull(map?['address']);
        if (address != null && (type == 'INET' || type == 'INET6')) {
          final netmask = intOrNull(map?['netmask']);
          addresses.add(netmask != null ? '$address/$netmask' : address);
        }
      }
    }
    final configured = json['aliases'];
    return TrueNasInterface(
      name: stringOrNull(json['name']) ?? stringOrNull(json['id']) ?? '—',
      type: stringOrNull(json['type']) ?? 'PHYSICAL',
      linkState: stringOrNull(state?['link_state']),
      addresses: addresses,
      ipv4Dhcp: json['ipv4_dhcp'] is bool ? json['ipv4_dhcp'] as bool : null,
      configuredAliases: configured is List
          ? [for (final alias in configured) ?TrueNasAlias.fromJson(alias)]
          : null,
      mtu: intOrNull(json['mtu']),
      vlanTag: intOrNull(json['vlan_tag']),
      vlanParent: stringOrNull(json['vlan_parent_interface']),
      bridgeMembers: _names(json['bridge_members']),
      lagPorts: _names(json['lag_ports']),
    );
  }

  /// The names in a list of strings, or of `{name}` maps, as TrueNAS sends
  /// either for member interfaces.
  static List<String> _names(Object? raw) {
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        ?(item is String ? item : stringOrNull(mapOrNull(item)?['name'])),
    ];
  }
}

/// Global network settings from `network.configuration.config`.
class TrueNasNetworkConfig {
  final String? hostname;
  final String? domain;
  final String? ipv4Gateway;

  /// The IPv6 gateway, or null when TrueNAS holds none (an empty string).
  final String? ipv6Gateway;

  /// The non-empty name servers, in slot order (1 to 3).
  final List<String> nameservers;

  /// The config as TrueNAS sent it: what the settings forms hold, and what a
  /// save reads back into.
  final Map<String, Object?> raw;

  const TrueNasNetworkConfig({
    this.hostname,
    this.domain,
    this.ipv4Gateway,
    this.ipv6Gateway,
    this.nameservers = const [],
    this.raw = const {},
  });

  factory TrueNasNetworkConfig.fromJson(Map<String, dynamic> json) {
    final nameservers = <String>[];
    for (final key in ['nameserver1', 'nameserver2', 'nameserver3']) {
      final v = stringOrNull(json[key]);
      if (v != null) nameservers.add(v);
    }
    return TrueNasNetworkConfig(
      hostname: stringOrNull(json['hostname']),
      domain: stringOrNull(json['domain']),
      ipv4Gateway: stringOrNull(json['ipv4gateway']),
      ipv6Gateway: stringOrNull(json['ipv6gateway']),
      nameservers: nameservers,
      raw: Map.unmodifiable(json),
    );
  }
}
