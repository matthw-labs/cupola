/// The sentences of the Network page and its forms that depend on the host
/// Cupola reaches TrueNAS at. Pure: the page reads the reach and the config
/// and hands them here, so the rules are tested without a widget.
library;

import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/features/truenas/domain/models/network.dart';

/// The host of [url] as a connection reaches it (IPv6 without brackets), or
/// null when the address has none.
String? reachedHost(String url) {
  final host = Uri.tryParse(url)?.host ?? '';
  return host.isEmpty ? null : host;
}

/// Whether [host] is an IP address rather than a name.
bool isIpLiteral(String host) =>
    host.contains(':') || RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(host);

/// The address of [address] without its prefix length (`/24`), lower case.
String _bareAddress(String address) {
  final slash = address.indexOf('/');
  return (slash < 0 ? address : address.substring(0, slash)).toLowerCase();
}

/// The interface that carries [host] as one of its addresses, or null when
/// [host] is a name, or no interface carries it.
TrueNasInterface? interfaceCarrying(
  String host,
  Iterable<TrueNasInterface> interfaces,
) {
  if (!isIpLiteral(host)) return null;
  final wanted = host.toLowerCase();
  for (final iface in interfaces) {
    if (iface.addresses.any((a) => _bareAddress(a) == wanted)) return iface;
  }
  return null;
}

/// `Cupola reaches TrueNAS at 192.168.1.10, through enp3s0.`, or null when
/// the host is not an address one interface carries.
String? reachLine(String host, Iterable<TrueNasInterface> interfaces) {
  final iface = interfaceCarrying(host, interfaces);
  if (iface == null) return null;
  return 'Cupola reaches TrueNAS at $host, through ${iface.name}.';
}

/// Whether [host] is a name the machine answers to: its hostname, its
/// `hostname.domain`, or `hostname.local` (case-insensitive).
bool reachedByMachineName({
  required String host,
  required String? hostname,
  String? domain,
}) {
  if (hostname == null || isIpLiteral(host)) return false;
  final name = host.toLowerCase();
  final short = hostname.toLowerCase();
  final suffix = domain?.trim().toLowerCase() ?? '';
  return name == short ||
      name == '$short.local' ||
      (suffix.isNotEmpty && name == '$short.$suffix');
}

/// The first sentence of every `This machine` review.
const trueNasAppliesAtOnce =
    'TrueNAS applies this at once and keeps no way back.';

/// The second sentence, when Cupola reaches TrueNAS by the name being changed.
const trueNasNameWarning =
    'Cupola reaches TrueNAS by this name, and will not find it under a new one '
    'until you change its address in Settings.';

/// The `This machine` review's warning, with the name sentence only when the
/// host Cupola reaches TrueNAS by is the current name.
String thisMachineWarning({
  required String? host,
  required String? hostname,
  String? domain,
}) {
  final byName =
      host != null &&
      reachedByMachineName(host: host, hostname: hostname, domain: domain);
  return byName
      ? '$trueNasAppliesAtOnce $trueNasNameWarning'
      : trueNasAppliesAtOnce;
}

/// The `The way out` review's warning.
const trueNasWayOutWarning =
    '$trueNasAppliesAtOnce If a value is wrong, the apps lose the internet, '
    'and Cupola may lose TrueNAS away from home until it is fixed from a '
    'computer at home.';

/// A `Name servers` row's value: one server per line, so a pair of addresses
/// never breaks at its separator.
String nameServersText(Iterable<String> servers) => servers.join('\n');

/// An interface's addresses and mode, as its sub line: the addresses, then
/// `DHCP` or `fixed address` when the server said which. An interface with no
/// address holds none, a fact rather than an unknown: a DHCP one reads `DHCP`
/// alone, any other `No address`.
List<String> interfaceDetail(TrueNasInterface iface) {
  if (iface.addresses.isEmpty) {
    return [iface.ipv4Dhcp == true ? 'DHCP' : 'No address'];
  }
  return [
    iface.addresses.join(dotSeparator),
    if (iface.ipv4Dhcp == true) 'DHCP',
    if (iface.ipv4Dhcp == false) 'fixed address',
  ];
}
