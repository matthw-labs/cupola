import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/utils/percent_format.dart';
import 'package:cupola/features/truenas/domain/truenas_version.dart';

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
/// name it. [train] pins the install to the release the page shows (25.10
/// only; 25.04 installs from the train the NAS has selected). [releaseNotesUrl]
/// is null when there is none to open.
final class TrueNasUpdateAvailable extends TrueNasUpdateState {
  const TrueNasUpdateAvailable({
    this.version,
    this.train,
    this.releaseNotesUrl,
  });
  final String? version;
  final String? train;
  final String? releaseNotesUrl;
}

/// The new release is downloading. [percent] (0 to 100) is null when TrueNAS
/// has not reported one yet.
final class TrueNasUpdateDownloading extends TrueNasUpdateState {
  const TrueNasUpdateDownloading({this.version, this.percent});
  final String? version;
  final int? percent;
}

/// The update is applied; a restart finishes it. [version] is the release the
/// last install job put on, when the job record still names it.
final class TrueNasUpdateRestartNeeded extends TrueNasUpdateState {
  const TrueNasUpdateRestartNeeded({this.version});
  final String? version;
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

  // A finished fetch stays in `update_download_progress` at 100 until the
  // install ends (the middleware never clears it), so only a fetch short of
  // 100 is a download. The install itself is the install job's to report.
  final progress = mapOrNull(raw['update_download_progress']);
  final percent = _percentOf(progress?['percent']);
  if (progress != null && (percent == null || percent < 100)) {
    return TrueNasUpdateDownloading(
      version: stringOrNull(progress['version']),
      percent: percent,
    );
  }
  final newVersion = mapOrNull(mapOrNull(raw['status'])?['new_version']);
  if (newVersion != null) {
    return TrueNasUpdateAvailable(
      version: stringOrNull(newVersion['version']),
      train: stringOrNull(mapOrNull(newVersion['manifest'])?['train']),
      releaseNotesUrl: _urlOrNull(newVersion['release_notes_url']),
    );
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
      releaseNotesUrl: _urlOrNull(raw['release_notes_url']),
    ),
    'UNAVAILABLE' => const TrueNasUpToDate(),
    'REBOOT_REQUIRED' => const TrueNasUpdateRestartNeeded(),
    'HA_UNAVAILABLE' => const TrueNasUpdateCheckFailed(),
    _ => TrueNasUpdateOther(sentenceCaseCode(status)),
  };
}

/// A release notes address the page may open: http or https only. Anything
/// else is dropped, so the row is not drawn.
String? _urlOrNull(Object? raw) {
  final text = stringOrNull(raw);
  final uri = text == null ? null : Uri.tryParse(text);
  if (uri == null || !uri.hasScheme) return null;
  return uri.scheme == 'https' || uri.scheme == 'http' ? text : null;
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

/// Which TrueNAS call installs an update. 25.10 and later run `update.run`;
/// 25.04 runs `update.update`, which on 25.10 is the config write and must
/// never be called to install.
enum TrueNasInstallMethod {
  run('update.run'),
  update('update.update');

  const TrueNasInstallMethod(this.jobMethod);

  /// The method name, and the job record's `method`.
  final String jobMethod;
}

/// The install method for a NAS running [version], or null when the version is
/// unknown: the app never tries one method and falls back to the other for a
/// write.
TrueNasInstallMethod? installMethodFor(TrueNasVersion? version) {
  if (version == null) return null;
  return version >= const TrueNasVersion(25, 10)
      ? TrueNasInstallMethod.run
      : TrueNasInstallMethod.update;
}

/// What an install job is doing: fetching the release or putting it on.
enum TrueNasInstallPhase { downloading, installing }

/// The phase of a job's progress [description]. Fetching words (`Retrieving`,
/// `Verifying existing`, `Downloading`) are the download; anything else, the
/// install, and that includes `Update downloaded.`, the moment the fetch ends.
TrueNasInstallPhase installPhaseOf(String? description) {
  final text = (description ?? '').toLowerCase();
  if (text.contains('downloading') ||
      text.contains('retrieving') ||
      text.contains('verifying existing')) {
    return TrueNasInstallPhase.downloading;
  }
  return TrueNasInstallPhase.installing;
}

/// One `core.get_jobs` record of an install. [percent] is null when the job
/// has not reported one; [version] is read from the job's arguments (25.10
/// names the release it installs; 25.04 does not).
final class TrueNasInstallJob {
  const TrueNasInstallJob({
    required this.id,
    required this.state,
    this.percent,
    this.description,
    this.error,
    this.version,
  });

  final int id;
  final String state;
  final int? percent;
  final String? description;
  final String? error;
  final String? version;

  bool get isDone => state == 'SUCCESS';
  bool get isFailed => state == 'FAILED' || state == 'ABORTED';
  TrueNasInstallPhase get phase => installPhaseOf(description);

  /// Null when the record is not a job this app can read.
  static TrueNasInstallJob? fromJson(Object? raw) {
    final map = mapOrNull(raw);
    final id = intOrNull(map?['id']);
    final state = stringOrNull(map?['state'])?.toUpperCase();
    if (map == null || id == null || state == null) return null;
    final progress = mapOrNull(map['progress']);
    final args = map['arguments'];
    final attrs = args is List && args.isNotEmpty
        ? mapOrNull(args.first)
        : null;
    final percent = doubleOrNull(progress?['percent']);
    return TrueNasInstallJob(
      id: id,
      state: state,
      percent: percent == null || !percent.isFinite
          ? null
          : percent.round().clamp(0, 100),
      description: stringOrNull(progress?['description']),
      error: _serverReason({'reason': stringOrNull(map['error'])}),
      version: stringOrNull(attrs?['version']),
    );
  }
}
