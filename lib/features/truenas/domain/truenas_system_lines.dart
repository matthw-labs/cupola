import 'package:cupola/core/status/lexicon.dart';
import 'package:cupola/core/status/media_status.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/percent_format.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/features/truenas/domain/models/credentials.dart';
import 'package:cupola/features/truenas/domain/models/network.dart';
import 'package:cupola/features/truenas/domain/models/service_item.dart';
import 'package:cupola/features/truenas/domain/truenas_update.dart';
import 'package:cupola/features/truenas/domain/truenas_words.dart';

/// One row's value on the System page: the words, and the tone of its dot
/// when the value has one. Null is "no value": the row shows its description.
typedef TrueNasSystemLine = ({String text, StatusTone? tone});

/// Certificates expiring within this many days read as a fault (amber).
const _expiringWithin = Duration(days: 30);

/// The Update row: green when up to date, blue for what waits on the person
/// (an update to install, a download, a restart), amber only when the check
/// itself failed. Null (the row shows its description) when there is no state
/// or the state is one this app does not know.
TrueNasSystemLine? updateLine(TrueNasUpdateState? state) => switch (state) {
  null || TrueNasUpdateOther() => null,
  TrueNasUpToDate() => (text: 'Up to date', tone: StatusTone.success),
  TrueNasUpdateAvailable(:final version) => (
    text: version == null ? 'An update is available' : '$version available',
    tone: StatusTone.info,
  ),
  TrueNasUpdateDownloading(:final version, :final percent) => (
    text: [
      version == null ? 'Downloading an update' : 'Downloading $version',
      if (percent != null) formatPercent(percent),
    ].join(dotSeparator),
    tone: StatusTone.info,
  ),
  TrueNasUpdateRestartNeeded() => (
    text: 'Restart to finish the update',
    tone: StatusTone.info,
  ),
  TrueNasUpdateCheckFailed() => (
    text: 'Could not check for updates',
    tone: StatusTone.warning,
  ),
};

/// The running system services by name, in the order `service.query` lists
/// them, then how many are off.
TrueNasSystemLine? servicesLine(List<TrueNasServiceItem>? services) {
  if (services == null || services.isEmpty) return null;
  final on = [
    for (final service in services)
      if (service.running) serviceNameWord(service.name),
  ];
  final off = services.length - on.length;
  if (on.isEmpty) return (text: 'All ${services.length} off', tone: null);
  final offPart = off > 0 ? '$dotSeparator$off off' : '';
  return (text: '${_joinWithMore(on)} on$offPart', tone: null);
}

/// The time zone and the web UI's HTTPS port (`system.general.config`).
TrueNasSystemLine? generalLine(Map<String, dynamic>? raw) {
  if (raw == null) return null;
  final zone = stringOrNull(raw['timezone']);
  final port = intOrNull(raw['ui_httpsport']);
  final parts = [?zone, if (port != null) 'web UI on port $port'];
  if (parts.isEmpty) return null;
  return (text: parts.join(dotSeparator), tone: null);
}

/// The hostname (with its domain), the interface count and the name servers
/// (`network.configuration.config`, `interface.query`). A part that is not
/// there is left out; an empty interface list counts as not read.
TrueNasSystemLine? networkLine({
  TrueNasNetworkConfig? config,
  List<TrueNasInterface>? interfaces,
}) {
  final host = config?.hostname;
  final domain = config?.domain;
  final name = host == null
      ? null
      : (domain == null || domain.isEmpty ? host : '$host.$domain');
  final interfaceCount = interfaces?.length ?? 0;
  final nameServers = config?.nameservers.length ?? 0;
  final parts = [
    ?name,
    if (interfaceCount > 0)
      interfaceCount == 1 ? '1 interface' : '$interfaceCount interfaces',
    if (nameServers > 0)
      nameServers == 1 ? '1 name server' : '$nameServers name servers',
  ];
  if (parts.isEmpty) return null;
  return (text: parts.join(dotSeparator), tone: null);
}

/// The users and groups an operator made (`builtin: false`). When only one of
/// the two reads answered, the other side is left out, and "Only TrueNAS's
/// own" is never claimed for an answer that did not come.
TrueNasSystemLine? usersAndGroupsLine({
  List<TrueNasUser>? users,
  List<TrueNasGroup>? groups,
}) {
  if (users == null && groups == null) return null;
  final userCount = users?.where((u) => !u.builtin).length;
  final groupCount = groups?.where((g) => !g.builtin).length;
  final parts = [
    if ((userCount ?? 0) > 0) userCount == 1 ? '1 user' : '$userCount users',
    if ((groupCount ?? 0) > 0)
      groupCount == 1 ? '1 group of yours' : '$groupCount groups of yours',
  ];
  if (parts.isEmpty) {
    // Only a fully answered zero is "nothing of yours"; a partial one is no
    // value at all.
    if (userCount != null && groupCount != null) {
      return (text: "Only TrueNAS's own", tone: null);
    }
    return null;
  }
  return (text: parts.join(dotSeparator), tone: null);
}

/// The certificates' expiry, from the fields TrueNAS sends: `expired` and the
/// `until` date. A date that does not parse is skipped, never guessed.
TrueNasSystemLine? certificatesLine(
  List<Map<String, dynamic>>? certificates, {
  DateTime? now,
}) {
  if (certificates == null || certificates.isEmpty) return null;
  final at = now ?? DateTime.now();
  final total = certificates.length;
  final expired = certificates.where((c) => c['expired'] == true).length;
  if (expired > 0) {
    return (
      text: '$expired of $total ${expired == 1 ? 'has' : 'have'} expired',
      tone: StatusTone.warning,
    );
  }
  final expiring = <Duration>[];
  for (final certificate in certificates) {
    final until = parseTrueNasCertDate(stringOrNull(certificate['until']));
    if (until == null) continue;
    final left = until.difference(at);
    if (left > Duration.zero && left <= _expiringWithin) expiring.add(left);
  }
  if (expiring.isNotEmpty) {
    expiring.sort();
    // Rounded up: 21 days less a few milliseconds still reads as 21.
    final days = (expiring.first.inHours / 24).ceil();
    final unit = days == 1 ? 'day' : 'days';
    final count = expiring.length;
    final verb = count == 1 ? 'expires' : 'expire';
    return (
      text: '$count of $total $verb in $days $unit',
      tone: StatusTone.warning,
    );
  }
  return (
    text: total == 1
        ? '1 certificate, valid'
        : '$total certificates, all valid',
    tone: null,
  );
}

/// The outgoing mail server (`mail.config`), or that none is set up.
TrueNasSystemLine? emailLine(Map<String, dynamic>? raw) {
  if (raw == null) return null;
  final host = stringOrNull(raw['outgoingserver']);
  if (host == null || host.isEmpty) {
    return (text: StateWord.notSetUp.label, tone: null);
  }
  return (text: 'Sends through $host', tone: null);
}

const _months = {
  'Jan': 1,
  'Feb': 2,
  'Mar': 3,
  'Apr': 4,
  'May': 5,
  'Jun': 6,
  'Jul': 7,
  'Aug': 8,
  'Sep': 9,
  'Oct': 10,
  'Nov': 11,
  'Dec': 12,
};

final _ctime = RegExp(
  r'^(?:Mon|Tue|Wed|Thu|Fri|Sat|Sun) (\w{3}) +(\d{1,2}) '
  r'(\d{2}):(\d{2}):(\d{2}) (\d{4})$',
);

/// A certificate's `until` date as TrueNAS sends it. 25.10 sends ISO 8601;
/// 25.04 sends Python's `ctime()` in the NAS's local time, with a day under
/// ten space-padded (`Sat Nov  4 10:31:29 2026`). Anything else is null: an
/// unreadable date is skipped, never guessed.
DateTime? parseTrueNasCertDate(String? raw) {
  final text = raw?.trim() ?? '';
  if (text.isEmpty) return null;
  final iso = DateTime.tryParse(text);
  if (iso != null) return iso;
  final match = _ctime.firstMatch(text);
  if (match == null) return null;
  final month = _months[match.group(1)];
  if (month == null) return null;
  final day = int.parse(match.group(2)!);
  final parsed = DateTime(
    int.parse(match.group(6)!),
    month,
    day,
    int.parse(match.group(3)!),
    int.parse(match.group(4)!),
    int.parse(match.group(5)!),
  );
  // DateTime rolls an impossible day (31 November) into the next month; that
  // is a date we cannot read, not one to guess at.
  return parsed.day == day && parsed.month == month ? parsed : null;
}

/// The alert services switched on, by name, then how many are off
/// (`alertservice.query`).
TrueNasSystemLine? alertServicesLine(List<Map<String, dynamic>>? services) {
  if (services == null) return null;
  if (services.isEmpty) return (text: 'None set up', tone: null);
  final on = [
    for (final service in services)
      if (service['enabled'] == true) _serviceName(service),
  ];
  final off = services.length - on.length;
  if (on.isEmpty) return (text: 'All ${services.length} off', tone: null);
  final offPart = off > 0 ? '$dotSeparator$off more off' : '';
  return (text: '${_joinWithMore(on)} on$offPart', tone: null);
}

/// The time servers (`system.ntpserver.query`).
TrueNasSystemLine? timeServersLine(List<Map<String, dynamic>>? servers) {
  if (servers == null) return null;
  return switch (servers.length) {
    0 => (text: 'None set up', tone: null),
    1 => (text: '1 server', tone: null),
    final n => (text: '$n servers', tone: null),
  };
}

/// An alert service's name: its `name`, then its `type`, then the `type` in its
/// `attributes`. A service with none of them reads `Unnamed`.
String _serviceName(Map<String, dynamic> service) =>
    stringOrNull(service['name']) ??
    stringOrNull(service['type']) ??
    stringOrNull(mapOrNull(service['attributes'])?['type']) ??
    'Unnamed';

/// Up to three names as "A, B and C"; more than three as "A, B, C and N
/// more". One name is itself.
String _joinWithMore(List<String> names) {
  if (names.length > 3) {
    return '${names.take(3).join(', ')} and ${names.length - 3} more';
  }
  if (names.length <= 1) return names.join();
  return '${names.take(names.length - 1).join(', ')} and ${names.last}';
}

/// The address of TrueNAS's own web UI at [path], built from the address the
/// connection reaches (`ws`/`wss` read as `http`/`https`). Only the origin is
/// kept: the path, the query and any user part of [reachedUrl] are dropped.
/// [path] may carry its own query (`/ui/x?y=z`), which stays a query and is
/// not escaped as part of the path. Null when [reachedUrl] is not an address
/// the browser can open.
Uri? trueNasWebUiUri(String reachedUrl, String path) {
  final reached = Uri.tryParse(reachedUrl);
  if (reached == null || reached.host.isEmpty) return null;
  final scheme = switch (reached.scheme.toLowerCase()) {
    'http' || 'ws' => 'http',
    'https' || 'wss' => 'https',
    _ => null,
  };
  if (scheme == null) return null;
  final target = Uri.parse(path);
  return Uri(
    scheme: scheme,
    host: reached.host,
    port: reached.hasPort ? reached.port : null,
    path: target.path,
    query: target.hasQuery ? target.query : null,
  );
}
