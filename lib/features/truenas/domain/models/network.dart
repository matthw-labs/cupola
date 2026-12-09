import 'package:cupola/core/utils/dynamic_map_utils.dart';

/// A network interface from `interface.query`.
class TrueNasInterface {
  final String name;
  final String type;
  final String? linkState;
  final List<String> addresses;

  /// Whether IPv4 comes from DHCP (`ipv4_dhcp`). Null when the server did not
  /// say, so no DHCP or fixed-address word is drawn for it.
  final bool? ipv4Dhcp;

  const TrueNasInterface({
    required this.name,
    required this.type,
    this.linkState,
    this.addresses = const [],
    this.ipv4Dhcp,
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
    return TrueNasInterface(
      name: stringOrNull(json['name']) ?? stringOrNull(json['id']) ?? '—',
      type: stringOrNull(json['type']) ?? 'PHYSICAL',
      linkState: stringOrNull(state?['link_state']),
      addresses: addresses,
      ipv4Dhcp: json['ipv4_dhcp'] is bool ? json['ipv4_dhcp'] as bool : null,
    );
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
