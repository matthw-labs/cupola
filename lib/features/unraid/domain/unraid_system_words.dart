/// The words Unraid's System tab is drawn with.
///
/// Pure functions, so the sentences are tested without a widget, and so the
/// read-only facts the API answers are turned into a line in one place. `—` is
/// an unknown figure, never a zero, and a value the server did not send is
/// absent rather than invented.
library;

import 'package:cupola/core/status/lexicon.dart';
import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/features/unraid/domain/models/unraid_models.dart';

/// Whether a service is running, in the app's words. `state not reported` is
/// the third arm on purpose: a boolean nobody sent is not a service that is
/// down.
String unraidServiceStateWord(bool? online) => switch (online) {
  true => 'running',
  false => 'stopped',
  null => 'state not reported',
};

/// `since 5 Dec`, or null when the service reported no start or one this app
/// cannot read. The server sends `uptime { timestamp }`, a date, not a span,
/// so the page says when it started rather than how long it has run.
String? unraidServiceStartedWord(UnraidService service) {
  final started = service.startedAt;
  if (started == null) return null;
  return 'since ${formatShortDate(started.toLocal().toIso8601String())}';
}

/// A service's line: `running · 4.25.3 · since 5 Dec`. The version and the
/// start are dropped when the server did not send them, so the line never
/// carries a `—` between two facts it does have.
String unraidServiceLine(UnraidService service) => [
  unraidServiceStateWord(service.online),
  if (service.version.isNotEmpty) service.version,
  ?unraidServiceStartedWord(service),
].join(dotSeparator);

/// The NTP servers Unraid has configured, as `pool.ntp.org, time.cloudflare.com`.
///
/// `Off` when the server said it does not use NTP, and null when it said
/// neither yes nor no and named no server: a switch nobody sent is not off.
String? unraidNtpWord(UnraidVars vars) {
  if (vars.useNtp == false) return 'Off';
  if (vars.ntpServers.isEmpty) {
    return vars.useNtp == true ? Lexicon.noFigure : null;
  }
  return vars.ntpServers.join(', ');
}

/// A port as the row prints it, or null when Unraid sent none.
String? unraidPortWord(int? port) => port == null ? null : '$port';

/// A switch and its port: `On · port 22`, `Off`, or null when the server said
/// nothing about it.
String? unraidSwitchWord(bool? on, {int? port}) {
  if (on == null) return null;
  if (!on) return 'Off';
  return port == null ? 'On' : 'On${dotSeparator}port $port';
}

/// Whether the array starts with the server, in words.
String? unraidStartArrayWord(bool? startArray) => switch (startArray) {
  true => 'On boot',
  false => 'Not on boot',
  null => null,
};
