import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/features/truenas/data/truenas_api_base.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/domain/models/alert.dart';
import 'package:cupola/features/truenas/domain/models/service_item.dart';
import 'package:cupola/features/truenas/domain/models/system_info.dart';
import 'package:cupola/features/truenas/domain/truenas_update.dart';
import 'package:cupola/features/truenas/domain/truenas_version.dart';

/// System info, services, alerts, and system-configuration operations.
class TrueNasSystemApi extends TrueNasApiBase {
  const TrueNasSystemApi(super.client);

  Future<TrueNasSystemInfo> getSystemInfo() =>
      fetchObject('system.info', TrueNasSystemInfo.fromJson);

  /// The raw version string from `system.version` (e.g. `TrueNAS-SCALE-25.04.1`).
  Future<String?> getVersion() async {
    final result = await client.call('system.version');
    return stringOrNull(result);
  }

  Future<List<TrueNasServiceItem>> getServices() =>
      queryList('service.query', TrueNasServiceItem.fromJson);

  Future<void> startService(String name) =>
      client.call('service.start', [name]);

  Future<void> stopService(String name) => client.call('service.stop', [name]);

  Future<void> setServiceAutostart(int id, bool enable) =>
      client.call('service.update', [
        id,
        {'enable': enable},
      ]);

  Future<List<TrueNasAlert>> getAlerts() =>
      queryList('alert.list', TrueNasAlert.fromJson);

  Future<void> dismissAlert(String uuid) =>
      client.call('alert.dismiss', [uuid]);

  // ── System configuration ────────────────────────────────────────────────

  Future<Map<String, dynamic>> getGeneralConfig() async =>
      mapOrNull(await client.call('system.general.config')) ?? const {};

  Future<void> updateGeneralConfig(Map<String, dynamic> patch) =>
      client.call('system.general.update', [patch], truenasConfigWriteTimeout);

  /// Restarts the web UI after [delay] seconds (the middleware's default is
  /// 3). Needed on both lines for a certificate or a redirect to take effect.
  Future<void> restartGeneralUi({int delay = 3}) =>
      client.call('system.general.ui_restart', [delay]);

  /// The zone names TrueNAS accepts, each its own label.
  Future<Map<String, String>> getTimezoneChoices() async =>
      _stringMap(await client.call('system.general.timezone_choices'));

  /// The console keyboard layouts TrueNAS accepts.
  Future<Map<String, String>> getKbdmapChoices() async =>
      _stringMap(await client.call('system.general.kbdmap_choices'));

  /// The interface languages. Present on 25.04 only: 25.10 dropped the
  /// `language` setting and this method with it, so the caller must check the
  /// config carries the key before it asks.
  Future<Map<String, String>> getLanguageChoices() async =>
      _stringMap(await client.call('system.general.language_choices'));

  /// The certificates the web UI can present, by id. The middleware keys the
  /// reply by id; JSON makes those keys text, so they are read back as ints.
  Future<Map<int, String>> getUiCertificateChoices() async {
    final raw = _stringMap(
      await client.call('system.general.ui_certificate_choices'),
    );
    return {
      for (final entry in raw.entries)
        if (int.tryParse(entry.key) != null) int.parse(entry.key): entry.value,
    };
  }

  Future<Map<String, dynamic>> getAdvancedConfig() async =>
      mapOrNull(await client.call('system.advanced.config')) ?? const {};

  Future<void> updateAdvancedConfig(Map<String, dynamic> patch) =>
      client.call('system.advanced.update', [patch], truenasConfigWriteTimeout);

  Future<List<Map<String, dynamic>>> getNtpServers() =>
      queryRawList('system.ntpserver.query');

  Future<Map<String, dynamic>> getMailConfig() async =>
      mapOrNull(await client.call('mail.config')) ?? const {};

  Future<void> updateMailConfig(Map<String, dynamic> patch) =>
      client.call('mail.update', [patch], truenasConfigWriteTimeout);

  /// Sends a test email (job). [config] optionally overrides the saved config.
  Future<dynamic> sendTestMail(Map<String, dynamic>? config) =>
      client.callJob('mail.send', [
        {
          'subject': 'Cupola test email',
          'text': 'This is a test email from Cupola.',
        },
        ?config,
      ]);

  Future<List<Map<String, dynamic>>> getCertificates() =>
      queryRawList('certificate.query');

  // ── Updates ──────────────────────────────────────────────────────────────

  /// The update state, read version-proof. TrueNAS 25.10 and later answer
  /// `update.status`; 25.04 has no such method and answers "method not found",
  /// and only that answer sends the read to `update.check_available`. Any other
  /// failure is a failure: it propagates, and the row shows its description.
  Future<TrueNasUpdateState?> getUpdateState() async {
    try {
      final state = updateStateFromStatus(await client.call('update.status'));
      return state is TrueNasUpdateRestartNeeded
          ? await _restartWithVersion(TrueNasInstallMethod.run)
          : state;
    } on TrueNasRpcException catch (e) {
      if (!e.unknownMethod) rethrow;
    }
    final state = updateStateFromCheckAvailable(await checkUpdateAvailable());
    return state is TrueNasUpdateRestartNeeded
        ? await _restartWithVersion(TrueNasInstallMethod.update)
        : state;
  }

  /// The restart state, with the release the last install put on when its
  /// job record names one. The version is decoration on a state already
  /// known, so a failed job read returns the state without it rather than
  /// failing the whole update read.
  Future<TrueNasUpdateState> _restartWithVersion(
    TrueNasInstallMethod method,
  ) async {
    try {
      final job = await lastInstallJob(method);
      return TrueNasUpdateRestartNeeded(version: job?.version);
    } on Object {
      return const TrueNasUpdateRestartNeeded();
    }
  }

  // ── Install jobs ───────────────────────────────────────────────────────────
  //
  // The install is a job: `update.run` (25.10) or `update.update` (25.04)
  // answers the job id at once, and `core.get_jobs` reports it until it ends.
  // The app polls by id while the page is open, and finds a running install
  // again by its method after the app was closed.

  /// Starts the install of [offer] with reboot off. The method follows the
  /// version the NAS runs now; an unknown version is a refusal, not a guess.
  /// On 25.10 the release is pinned to the one the page showed, when both its
  /// train and version are known.
  Future<int> startUpdateInstall(TrueNasUpdateAvailable offer) async {
    final method = installMethodFor(TrueNasVersion.parse(await getVersion()));
    if (method == null) {
      throw TrueNasException('Could not tell which version TrueNAS runs.');
    }
    final pin =
        method == TrueNasInstallMethod.run &&
        offer.train != null &&
        offer.version != null;
    final attrs = <String, Object?>{
      'resume': false,
      'reboot': false,
      if (pin) 'train': offer.train,
      if (pin) 'version': offer.version,
    };
    final id = intOrNull(await client.call(method.jobMethod, [attrs]));
    if (id == null) {
      throw TrueNasException('TrueNAS did not start the install.');
    }
    return id;
  }

  /// One install job by id, or null when `core.get_jobs` does not know it.
  Future<TrueNasInstallJob?> getInstallJob(int id) async {
    final jobs = await client.call('core.get_jobs', [
      [
        ['id', '=', id],
      ],
    ]);
    return _firstJob(jobs, state: null);
  }

  /// The install job still running, if one is, under either method.
  Future<TrueNasInstallJob?> findRunningInstall() async {
    final jobs = await client.call('core.get_jobs', [
      [
        [
          'method',
          'in',
          [
            TrueNasInstallMethod.run.jobMethod,
            TrueNasInstallMethod.update.jobMethod,
          ],
        ],
        ['state', '=', 'RUNNING'],
      ],
    ]);
    return _firstJob(jobs, state: 'RUNNING');
  }

  /// The newest install of [method] that ended in success: its record names
  /// the release it put on, where the method takes one.
  Future<TrueNasInstallJob?> lastInstallJob(TrueNasInstallMethod method) async {
    final jobs = await client.call('core.get_jobs', [
      [
        ['method', '=', method.jobMethod],
        ['state', '=', 'SUCCESS'],
      ],
      {
        'order_by': ['-id'],
        'limit': 1,
      },
    ]);
    return _firstJob(jobs, state: 'SUCCESS');
  }

  /// The first record, in [state] when one is named. The filter is asked of
  /// the server too; the check here keeps a reply the filter did not narrow
  /// from naming the wrong job.
  static TrueNasInstallJob? _firstJob(Object? jobs, {required String? state}) {
    if (jobs is! List) return null;
    for (final raw in jobs) {
      final job = TrueNasInstallJob.fromJson(raw);
      if (job != null && (state == null || job.state == state)) return job;
    }
    return null;
  }

  /// The release the NAS runs now, as `25.10.6`; null when it cannot be read.
  Future<String?> getRunningVersion() async =>
      TrueNasVersion.parse(await getVersion())?.toString();

  /// `update.check_available`, the 25.04 read. Kept for the builds that lack
  /// `update.status`; [getUpdateState] is the one read the app makes.
  Future<Map<String, dynamic>> checkUpdateAvailable() async =>
      mapOrNull(await client.call('update.check_available')) ?? const {};

  Future<List<Map<String, dynamic>>> getAlertServices() =>
      queryRawList('alertservice.query');

  // ── Power ────────────────────────────────────────────────────────────────
  //
  // These two are the only calls in the app whose success is unobservable. The
  // host executes them by killing the middleware, so the WebSocket carrying the
  // request dies before any reply can come back: the future either hangs until
  // the socket's own error closes it or completes with a connection error, and
  // in both cases the outcome is indistinguishable from the call never landing.
  // Callers must not await them; see `runTrueNasDetachedAction`, and must not
  // report "done", only "shutting down".
  //
  // `reason` is required from SCALE 25.04 (this client's floor); it is what
  // lands in the host's own shutdown log, so it says which app asked rather
  // than leaving an unexplained reboot in the audit trail.

  Future<void> shutdown({String reason = 'Requested from Cupola'}) =>
      client.call('system.shutdown', [
        reason,
        {'delay': 0},
      ]);

  Future<void> reboot({String reason = 'Requested from Cupola'}) =>
      client.call('system.reboot', [
        reason,
        {'delay': 0},
      ]);
}

/// A choices reply as text-keyed text labels. An empty or unreadable reply is
/// empty: the form then offers nothing to pick rather than inventing a list.
Map<String, String> _stringMap(Object? raw) {
  final map = mapOrNull(raw) ?? const <String, dynamic>{};
  return {
    for (final entry in map.entries)
      entry.key.toString(): entry.value?.toString() ?? '',
  };
}
