/// The rules of one interface's page: the address a write takes, where Cupola
/// reconnects after a trial, and the sentences of the trial. Pure, so the
/// rules are tested without a widget or a socket.
library;

import 'package:cupola/core/utils/url_utils.dart';
import 'package:cupola/features/truenas/domain/models/network.dart';
import 'package:cupola/features/truenas/domain/truenas_network.dart';

/// How long TrueNAS keeps an interface change before it goes back on its own.
const trueNasTrialSeconds = 60;

/// An IPv4 address with its prefix length, as `192.168.1.20/24`.
class Ipv4Cidr {
  final String address;
  final int prefix;

  const Ipv4Cidr(this.address, this.prefix);

  @override
  String toString() => '$address/$prefix';
}

final _ipv4Pattern = RegExp(r'^\d{1,3}(\.\d{1,3}){3}$');

bool _isIpv4(String text) =>
    _ipv4Pattern.hasMatch(text) &&
    text.split('.').every((octet) => int.parse(octet) <= 255);

/// The sentence that says why [text] is not an interface address, or null
/// when it is one: an IPv4 address and a prefix from 1 to 32, separated by a
/// slash.
String? interfaceAddressError(String text) {
  final value = text.trim();
  if (value.isEmpty) return 'Enter an address, such as 192.168.1.20/24.';
  final slash = value.indexOf('/');
  if (slash < 0) return 'Add the prefix length after a slash, such as /24.';
  if (!_isIpv4(value.substring(0, slash))) {
    return 'That is not an IPv4 address.';
  }
  final prefix = int.tryParse(value.substring(slash + 1));
  if (prefix == null || prefix < 1 || prefix > 32) {
    return 'The prefix must be a number from 1 to 32.';
  }
  return null;
}

/// [text] as an [Ipv4Cidr], or null when [interfaceAddressError] refuses it.
Ipv4Cidr? parseInterfaceAddress(String text) {
  if (interfaceAddressError(text) != null) return null;
  final value = text.trim();
  final slash = value.indexOf('/');
  return Ipv4Cidr(
    value.substring(0, slash),
    int.parse(value.substring(slash + 1)),
  );
}

/// The configured aliases with the first IPv4 alias replaced by [next]. IPv6
/// and every other alias stay as they were, in their order. An interface with
/// no IPv4 alias gets [next] at the end.
List<TrueNasAlias> aliasesWithFirstIpv4(
  List<TrueNasAlias> configured,
  TrueNasAlias next,
) {
  final out = List<TrueNasAlias>.of(configured);
  final index = out.indexWhere((alias) => alias.isIpv4);
  if (index < 0) {
    out.add(next);
  } else {
    out[index] = next;
  }
  return out;
}

/// The first IPv4 alias of [configured], or null.
TrueNasAlias? firstIpv4Alias(List<TrueNasAlias> configured) {
  for (final alias in configured) {
    if (alias.isIpv4) return alias;
  }
  return null;
}

/// What a trial does to the address Cupola reaches TrueNAS at.
enum TrialPath {
  /// The change does not move the address Cupola reaches TrueNAS at: another
  /// interface, a name, the address away from home, or a fixed change with no
  /// new address to move to. The host stays, and the change does not touch
  /// Cupola's way in.
  untouched,

  /// The interface carries that address and goes to DHCP. The new address is
  /// not known, so Cupola tries the old host, where DHCP may put the machine
  /// again.
  dhcp,

  /// The interface carries that address and takes a new fixed address. Cupola
  /// reconnects at the new address, which is known.
  moved,
}

/// The host Cupola reconnects at after the trial, and what the trial does to
/// it (see [TrialPath]).
///
/// The classification comes first: when Cupola reaches TrueNAS at home through
/// an address this interface carries now, the change is DHCP or a move; in any
/// other case the host stays and the path is [TrialPath.untouched].
({String host, TrialPath path}) trialHostFor({
  required String oldHost,
  required bool dhcpAfter,
  required bool onHome,
  required TrueNasInterface iface,
  required String? newAddress,
}) {
  final carried = onHome && interfaceCarrying(oldHost, [iface]) != null;
  if (!carried) return (host: oldHost, path: TrialPath.untouched);
  if (dhcpAfter) return (host: oldHost, path: TrialPath.dhcp);
  if (newAddress == null) return (host: oldHost, path: TrialPath.untouched);
  return (host: newAddress, path: TrialPath.moved);
}

/// [url] with its host replaced by [host], keeping the scheme and the port,
/// and normalised as the connection editor normalises a typed address.
String movedUrl(String url, String host) {
  final uri = Uri.tryParse(UrlUtils.normalizeBaseUrl(url));
  if (uri == null || host.isEmpty) return url;
  return UrlUtils.normalizeBaseUrl(uri.replace(host: host).toString());
}

/// The sentence that says what the 25.10 gateway and name servers step keeps,
/// or null when TrueNAS names none of them.
String? keptNetworkSentence({
  required List<String> toBeRemoved,
  required String? gateway,
  required List<String> nameservers,
}) {
  final keepsGateway = toBeRemoved.contains('ipv4gateway') && gateway != null;
  final keepsServers = nameservers.isNotEmpty;
  if (keepsGateway && keepsServers) {
    return 'TrueNAS keeps the gateway $gateway and the name servers it has now.';
  }
  if (keepsGateway) return 'TrueNAS keeps the gateway $gateway it has now.';
  if (keepsServers) return 'TrueNAS keeps the name servers it has now.';
  return null;
}

/// The blue line under the trial's review: what TrueNAS does, and where Cupola
/// goes. [newHost] is the host the trial reaches (see [trialHostFor]); [oldHost]
/// is the host it reached before, which DHCP may give back on [TrialPath.dhcp].
String trialInfoLine({
  required String newHost,
  required String oldHost,
  required TrialPath path,
}) {
  const tail =
      'if it reaches TrueNAS there, you choose to keep them. If not, TrueNAS '
      'goes back to the old settings by itself.';
  return switch (path) {
    TrialPath.untouched =>
      'TrueNAS tries them for $trueNasTrialSeconds seconds. Cupola reaches it '
          'at $newHost, which this change does not touch; if it still reaches '
          'TrueNAS, you choose to keep them. If not, TrueNAS goes back to the '
          'old settings by itself.',
    TrialPath.dhcp =>
      'TrueNAS tries them for $trueNasTrialSeconds seconds. Cupola tries '
          '$oldHost, where DHCP may put it again; $tail',
    TrialPath.moved =>
      'TrueNAS tries them for $trueNasTrialSeconds seconds. Cupola reconnects '
          'at $newHost; $tail',
  };
}

/// The first IPv4 alias as `address/prefix`, or null when there is none or the
/// configured list is unknown.
String? firstIpv4Text(List<TrueNasAlias>? configured) {
  final alias = configured == null ? null : firstIpv4Alias(configured);
  return alias == null ? null : '${alias.address}/${alias.netmask}';
}
