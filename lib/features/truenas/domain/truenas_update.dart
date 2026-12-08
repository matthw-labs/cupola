import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/utils/percent_format.dart';

/// Where the System page's update stands: one model for both reads, the 25.10
/// `update.status` and the 25.04 `update.check_available`.
sealed class TrueNasUpdateState {
  const TrueNasUpdateState();
}

/// The running release is the newest one on its profile.
final class TrueNasUpToDate extends TrueNasUpdateState {
  const TrueNasUpToDate();
}

/// A newer release can be installed. [version] is null when TrueNAS does not
/// name it.
final class TrueNasUpdateAvailable extends TrueNasUpdateState {
  const TrueNasUpdateAvailable({this.version});
  final String? version;
}

/// The new release is downloading. [percent] (0 to 100) is null when TrueNAS
/// has not reported one yet.
final class TrueNasUpdateDownloading extends TrueNasUpdateState {
  const TrueNasUpdateDownloading({this.version, this.percent});
  final String? version;
  final int? percent;
}

/// The update is applied; a restart finishes it.
final class TrueNasUpdateRestartNeeded extends TrueNasUpdateState {
  const TrueNasUpdateRestartNeeded();
}

/// The check itself failed. [reason] is the server's own sentence, when it
/// sent one.
final class TrueNasUpdateCheckFailed extends TrueNasUpdateState {
  const TrueNasUpdateCheckFailed({this.reason});
  final String? reason;
}

/// A state code this app does not know, read in sentence case ("Mystery
/// state"), never as the raw code.
final class TrueNasUpdateOther extends TrueNasUpdateState {
  const TrueNasUpdateOther(this.text);
  final String text;
}

/// The 25.10 answer of `update.status`. Null when the answer is not an object.
///
/// `code` is `NORMAL` or `ERROR`. An error (`ERROR`, or an `error` object) wins:
/// `EREBOOTREQUIRED` is a restart, anything else a failed check. Then a
/// download in progress, then a new version, else up to date.
TrueNasUpdateState? updateStateFromStatus(Object? answer) {
  final raw = mapOrNull(answer);
  if (raw == null) return null;
  final code = stringOrNull(raw['code'])?.toUpperCase();
  final error = mapOrNull(raw['error']);
  if (code == 'ERROR' || error != null) {
    final errname = stringOrNull(error?['errname'])?.toUpperCase();
    if (errname == 'EREBOOTREQUIRED') return const TrueNasUpdateRestartNeeded();
    return TrueNasUpdateCheckFailed(reason: _serverReason(error));
  }
  if (code == null) return null;
  if (code != 'NORMAL') return TrueNasUpdateOther(sentenceCaseCode(code));

  final progress = mapOrNull(raw['update_download_progress']);
  if (progress != null) {
    return TrueNasUpdateDownloading(
      version: stringOrNull(progress['version']),
      percent: _percentOf(progress['percent']),
    );
  }
  final newVersion = mapOrNull(mapOrNull(raw['status'])?['new_version']);
  if (newVersion != null) {
    return TrueNasUpdateAvailable(version: stringOrNull(newVersion['version']));
  }
  return const TrueNasUpToDate();
}

/// The 25.04 answer of `update.check_available`. Null when there is no status.
/// `HA_UNAVAILABLE` is a failed check: no update can be read while the
/// high-availability pair is degraded.
TrueNasUpdateState? updateStateFromCheckAvailable(Object? answer) {
  final raw = mapOrNull(answer);
  if (raw == null) return null;
  final status = stringOrNull(raw['status'])?.toUpperCase();
  return switch (status) {
    null => null,
    'AVAILABLE' => TrueNasUpdateAvailable(
      version: stringOrNull(raw['version']),
    ),
    'UNAVAILABLE' => const TrueNasUpToDate(),
    'REBOOT_REQUIRED' => const TrueNasUpdateRestartNeeded(),
    'HA_UNAVAILABLE' => const TrueNasUpdateCheckFailed(),
    _ => TrueNasUpdateOther(sentenceCaseCode(status)),
  };
}

/// A download's percent on the shared 0 to 100 rule (`wholePercent`): clamped,
/// never 100 before the download is done. Null when TrueNAS sent no figure.
int? _percentOf(Object? raw) {
  final value = doubleOrNull(raw);
  if (value == null || !value.isFinite) return null;
  return wholePercent(value.clamp(0.0, 100.0));
}

/// `MIXED_CASE_CODE` read as "Mixed case code".
String sentenceCaseCode(String code) {
  final words = code.toLowerCase().replaceAll('_', ' ').trim();
  if (words.isEmpty) return 'Unknown';
  return '${words[0].toUpperCase()}${words.substring(1)}';
}

/// The server's `error.reason`, without the `[ERRNAME] ` prefix the middleware
/// puts in front of it.
String? _serverReason(Map<String, dynamic>? error) {
  final reason = stringOrNull(error?['reason']);
  if (reason == null) return null;
  final text = reason.replaceFirst(RegExp(r'^\[[A-Z_]+\]\s*'), '').trim();
  return text.isEmpty ? null : text;
}
