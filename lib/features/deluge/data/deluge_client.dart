import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart'
    show SynchronousFuture, compute, visibleForTesting;

import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/core/network/redirect_guard.dart';
import 'package:cupola/core/network/write_outcome.dart';
import 'package:cupola/core/utils/url_utils.dart';
import 'package:cupola/features/deluge/domain/models/deluge_models.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// Error thrown by [DelugeClient]. Carries the [reason] so a caller verifying
/// the connection can tell an unreachable host from a rejected password from
/// a wrong address.
///
/// [message] is always either a static sentence written here or the first line
/// of what Deluge itself said ([DelugeClient.sentenceOf]), never an
/// interpolated `DioException`, request URI, cookie or password: it is printed
/// as it stands.
class DelugeException
    implements Exception, HasFailureReason, HasFailureCause, HasServiceRefusal {
  const DelugeException(
    this.message, {
    this.reason = ServiceFailureReason.unknown,
    this.rejectedByDaemon = false,
    this.cause,
  });

  final String message;

  @override
  final ServiceFailureReason reason;

  /// Deluge read the request and answered it with an error of its own: "Unable
  /// to add magnet", "Unknown Label". The request arrived and was refused,
  /// which is a different fact from one that never arrived or whose answer
  /// never came back, and [message] is Deluge's own words.
  final bool rejectedByDaemon;

  @override
  bool get refusedByService => rejectedByDaemon;

  /// The failure this wraps, when it wraps one: what it knew (which gateway
  /// answered, for one) survives the wrapping.
  final Object? cause;

  @override
  Object? get failureCause => cause;

  @override
  String toString() => 'DelugeException: $message';
}

/// The Web UI answered and has no daemon behind it.
///
/// Deluge is two programs: `deluge-web`, which this app talks to, and
/// `deluged`, which holds the torrents. The first keeps answering when the
/// second is gone, and does not look for it again when it comes back. So the
/// server is there and the password is right, and "did not answer" and
/// "rejected" would both be false: a fault, amber, with one thing to do.
///
/// A write that ends here was handed to no daemon, so it changed nothing, and
/// it can be sent again once there is one.
class DelugeDaemonDetached extends DelugeException
    implements HasFailureDetail, ServiceRefusedWrite {
  const DelugeDaemonDetached()
    : super(sentence, reason: ServiceFailureReason.serverError);

  static const sentence =
      "Deluge's Web UI answered, but it has no daemon behind it. Check "
      'that deluged is running, then pick it in the Web UI under Connection '
      'Manager.';

  @override
  String get failureDetail => sentence;
}

/// Client for the Deluge Web UI's JSON-RPC API (`deluge-web`, Deluge 2.x).
///
/// Four properties of this API drive the shape of this class, all measured on
/// a 2.2.0 server.
///
/// **1. Every response is HTTP 200; success lives in the JSON.** A refusal is
/// an `error` object with a code, and a few methods refuse without one:
/// `auth.login` answers `false`, `web.connect` answers `null`, and
/// `core.remove_torrents` answers the list of what it could **not** remove.
///
/// **2. The password buys a cookie that lasts an hour**, renewed by every
/// request, and there is no username. A call made without a live one answers
/// code 1, so [_call] signs in again **once** and repeats it. The cookie is kept
/// here rather than in a cookie jar: it carries an expiry date, and a server
/// whose clock is an hour behind the phone's would have every cookie thrown
/// away on arrival.
///
/// **3. The Web UI and the daemon are two programs** ([DelugeDaemonDetached]).
/// While they are apart some of the daemon's calls answer "Unknown method", some an
/// `AttributeError`, and some never answer at all. So a call meant for the
/// daemon is made only on proof it is there ([_ensureDaemon]), and when it is
/// not, the one step a person would take in Connection Manager is tried first.
///
/// **4. A wrong password is terminal.** Deluge has no lockout, but asking
/// again on a three-second poll fills its log with failed logins and trips
/// whatever watches that log (fail2ban, a proxy's rate limit).
/// [_passwordRejected] makes the first refusal stick until the connection is
/// saved again, which builds a new client.
class DelugeClient {
  /// [certFingerprint], when non-empty, is a self-signed certificate the user
  /// explicitly trusted for this origin. Ignored when [dio] is injected: a
  /// caller supplying its own transport owns its TLS behaviour too.
  DelugeClient({
    required String url,
    this.password,
    Dio? dio,
    String? certFingerprint,
    Map<String, String> accessHeaders = const {},

    /// Away from home with no address away: every request is refused, and
    /// nothing is dialled (`OnlyAtHomeRefusal`).
    ServiceKey? onlyAtHome,
  }) : baseUrl = resolveBaseUrl(url) {
    _dio = guardedDio(
      baseUrl: baseUrl,
      injected: dio,
      certFingerprint: certFingerprint,
      accessHeaders: accessHeaders,
      onlyAtHome: onlyAtHome,
    );
  }

  /// The Web UI's address as the endpoint hangs off it: the path is kept (a
  /// reverse proxy's `/deluge`), and a pasted endpoint loses its own `/json`.
  static String resolveBaseUrl(String rawUrl) {
    final normalized = UrlUtils.normalizeBaseUrl(rawUrl);
    return normalized.toLowerCase().endsWith('/json')
        ? normalized.substring(0, normalized.length - '/json'.length)
        : normalized;
  }

  /// The configured address, normalized: the identity of this connection.
  final String baseUrl;

  /// The absolute endpoint every call is posted to.
  String get endpoint => '$baseUrl/json';

  final String? password;
  late final Dio _dio;

  /// The transport, for tests that assert the pinned adapter and redirect guard
  /// are actually installed.
  Dio get dio => _dio;

  static const _sessionCookie = '_session_id';

  /// Deluge's error codes (`deluge/ui/web/json_api.py`).
  static const _codeNotSignedIn = 1;
  static const _codeUnknownMethod = 2;

  /// The session cookie's value, null until the first sign-in.
  String? _session;

  /// Sticky once Deluge has refused the password; see the class doc.
  bool _passwordRejected = false;

  /// One sign-in at a time: a page opening asks for three things at once, and
  /// three sign-ins would be three sessions on the server.
  Future<void>? _signingIn;

  int _id = 0;

  /// The time the daemon's proof and a torrent's dates are measured by; a test
  /// replaces it.
  @visibleForTesting
  DateTime Function() clock = DateTime.now;

  // ── The wire ──────────────────────────────────────────────────────────────

  /// One call, signed in, with its error read. The only path to the server for
  /// everything but the sign-in itself.
  Future<Object?> _call(
    String method, [
    List<Object?> params = const [],
  ]) async {
    if (_passwordRejected) throw _rejected;
    if (_session == null) await _signIn();
    final asked = _session;
    var answer = await _post(method, params);
    if (answer.code == _codeNotSignedIn) {
      // Another call may have signed in again while this one was out, or be
      // doing it now: a poll asks two things at once, and the session is
      // already cleared while the first of them waits for the answer.
      if (_session == asked || _signingIn != null) await _signIn();
      answer = await _post(method, params);
      if (answer.code == _codeNotSignedIn) {
        throw const DelugeException(
          'Deluge accepted the password but did not keep the session. If it is '
          'behind a reverse proxy, make sure the proxy forwards cookies in '
          'both directions.',
          reason: ServiceFailureReason.invalidResponse,
        );
      }
    }
    final code = answer.code;
    if (code == null) return answer.result;
    if (code == _codeUnknownMethod && await _leftByTheDaemon(method)) {
      _daemonSeenAt = null;
      throw const DelugeDaemonDetached();
    }
    throw DelugeException(sentenceOf(answer.message), rejectedByDaemon: true);
  }

  /// Whether [method], unknown to the Web UI, is one its daemon would know: a
  /// Web UI that has just started knows no method of a daemon until it is
  /// connected to one. (One that lost its daemon later knows them still, and
  /// never answers.)
  ///
  /// `core.*` and `daemon.*` are always there. A plugin's, such as `label.*`,
  /// is unknown to a daemon that does not run the plugin too, so for those the
  /// Web UI is asked whether it has a daemon at all.
  Future<bool> _leftByTheDaemon(String method) async {
    if (method.startsWith('core.') || method.startsWith('daemon.')) return true;
    if (method.startsWith('web.') || method.startsWith('auth.')) return false;
    return await _call('web.connected') != true;
  }

  static const _rejected = DelugeException(
    'Deluge rejected the password.',
    reason: ServiceFailureReason.unauthorized,
  );

  Future<void> _signIn() =>
      _signingIn ??= _askToSignIn().whenComplete(() => _signingIn = null);

  Future<void> _askToSignIn() async {
    if (_passwordRejected) throw _rejected;
    _session = null;
    final answer = await _post('auth.login', [password ?? '']);
    if (answer.code == null && answer.result == true) {
      // A server that signed us in and set no cookie is caught by the call
      // that follows; without this the next one would sign in for ever.
      _session ??= '';
      return;
    }
    if (answer.code != null) {
      throw DelugeException(sentenceOf(answer.message), rejectedByDaemon: true);
    }
    _passwordRejected = true;
    throw _rejected;
  }

  Future<({Object? result, int? code, String message})> _post(
    String method,
    List<Object?> params,
  ) async {
    final session = _session;
    final Response<dynamic> response;
    try {
      response = await _dio.post<dynamic>(
        endpoint,
        data: {'method': method, 'params': params, 'id': ++_id},
        options: Options(
          contentType: Headers.jsonContentType,
          headers: {
            if (session != null && session.isNotEmpty)
              'Cookie': '$_sessionCookie=$session',
          },
        ),
      );
    } on DioException catch (e) {
      throw _describe(e);
    }
    _keepSession(response);

    var data = response.data;
    if (data is String) {
      // A proxy that relabels the answer as text: Dio leaves it undecoded.
      try {
        data = jsonDecode(data);
      } on FormatException {
        throw _notHere;
      }
    }
    if (data is! Map || !data.containsKey('result')) throw _notHere;
    final error = data['error'];
    if (error is! Map) {
      return (result: data['result'] as Object?, code: null, message: '');
    }
    final code = error['code'];
    return (
      result: null,
      code: code is int ? code : 0,
      message: error['message']?.toString() ?? '',
    );
  }

  /// Takes the session cookie out of [response], when it set one. Deluge sets
  /// it again on every answer, to push the expiry on.
  void _keepSession(Response<dynamic> response) {
    for (final cookie in response.headers['set-cookie'] ?? const <String>[]) {
      final pair = cookie.split(';').first;
      final at = pair.indexOf('=');
      if (at < 0 || pair.substring(0, at).trim() != _sessionCookie) continue;
      final value = pair.substring(at + 1).trim();
      if (value.isNotEmpty) _session = value;
    }
  }

  static const _notHere = DelugeException(
    'The Deluge Web UI did not answer at this address. Check the URL, port and '
    'base path.',
    reason: ServiceFailureReason.notFound,
  );

  /// Maps a transport failure onto a sentence naming what can be changed.
  DelugeException _describe(DioException e) {
    // Something in front of Deluge answered, whatever its status: Deluge never
    // saw the request, so none of its own sentences applies.
    if (e.error is AccessGatewayAnswer) {
      return DelugeException(
        e.message ?? 'Deluge request failed',
        reason: ServiceFailureReason.accessGateway,
        cause: e,
      );
    }
    final status = e.response?.statusCode;
    if (status == 404 || status == 405 || e.error is FormatException) {
      return _notHere;
    }
    // `e.message` is one of Dio's own static sentences and never carries the
    // request; the password travels in a body and the session in a header,
    // and no Dio `toString()` includes either.
    return DelugeException(
      e.message ?? 'Deluge request failed',
      reason: classifyConnectionFailure(e),
      cause: e,
    );
  }

  /// Deluge's own sentence, out of an error message that wraps it in Python.
  ///
  /// A daemon error arrives as a printed Twisted failure: the words `Failure
  /// instance`, the Python class in angle brackets, a colon and the sentence,
  /// then a traceback whose paths are nobody's business. What a
  /// person can read is the rest of that first line. A `KeyError` has nothing
  /// there but the hash it did not find.
  @visibleForTesting
  static String sentenceOf(String message) {
    final wrapped = RegExp(r"<class '[^']*'>:[ \t]*([^\n]*)");
    final line = (wrapped.firstMatch(message)?.group(1) ?? message)
        .split('\n')
        .first
        .trim();
    if (RegExp(r"^'[0-9a-fA-F]{40,64}'$").hasMatch(line)) return _gone;
    return line.isEmpty ? 'Deluge refused the request.' : line;
  }

  static const _gone = 'This torrent is no longer in Deluge.';

  // ── The daemon ────────────────────────────────────────────────────────────

  /// When the daemon was last known to be behind the Web UI.
  DateTime? _daemonSeenAt;

  /// When connecting to it was last tried and came to nothing.
  DateTime? _attachFailedAt;

  /// How long one proof stands. Long enough that the three-second poll of an
  /// open page covers everything else that page asks, short enough that a
  /// daemon that stopped is not asked a question it will never answer.
  static const _proofLasts = Duration(seconds: 10);

  /// How long a failed attempt to connect the two is not repeated. The page
  /// keeps polling, and each attempt is a connection the Web UI opens.
  static const _attachPause = Duration(seconds: 15);

  Future<Object?> _daemonCall(
    String method, [
    List<Object?> params = const [],
  ]) async {
    await _ensureDaemon();
    try {
      return await _call(method, params);
    } on DelugeDaemonDetached {
      // The Web UI restarted since the last proof and has nothing behind it
      // yet. The question reached no daemon, so asking it again once there is
      // one repeats nothing, a write included.
      await _attachDaemon();
      _daemonSeenAt = clock();
      return await _call(method, params);
    } on DelugeException catch (e) {
      // How a daemon that went away since the last proof shows itself: the Web
      // UI passes the question on and nothing comes back.
      if (e.reason == ServiceFailureReason.timeout) _daemonSeenAt = null;
      rethrow;
    }
  }

  /// [_daemonCall] for a call that changes something, so that the read after it
  /// does not come from before it, whether the answer arrived or not.
  Future<Object?> _write(String method, List<Object?> params) async {
    try {
      return await _daemonCall(method, params);
    } finally {
      _wroteAt = clock();
    }
  }

  Future<void> _ensureDaemon() async {
    final seen = _daemonSeenAt;
    if (seen != null && clock().difference(seen) < _proofLasts) return;
    _daemonSeenAt = null;
    await _attachDaemon();
    _daemonSeenAt = clock();
  }

  /// One connection at a time: after the Web UI restarts, everything a page
  /// asks at once finds it detached, and a second `web.connect` while the first
  /// is under way comes to nothing and would be taken for a daemon that is off.
  Future<void>? _attaching;

  Future<void> _attachDaemon() =>
      _attaching ??= _connectDaemon().whenComplete(() => _attaching = null);

  /// Connects the Web UI to its daemon unless it already is, the way Connection
  /// Manager does, or throws [DelugeDaemonDetached].
  ///
  /// Only when there is no choice to make: the one daemon on its list, or the
  /// one on its own machine. That is what Sonarr and Radarr do too. With two
  /// remote daemons to pick from, picking is the person's.
  Future<void> _connectDaemon() async {
    if (await _call('web.connected') == true) {
      _attachFailedAt = null;
      return;
    }
    final failed = _attachFailedAt;
    if (failed != null && clock().difference(failed) < _attachPause) {
      throw const DelugeDaemonDetached();
    }
    final hosts = await _call('web.get_hosts');
    final known = [
      for (final host in hosts is List ? hosts : const <Object?>[])
        if (host is List && host.length > 1)
          (id: host[0]?.toString() ?? '', address: host[1]?.toString() ?? ''),
    ];
    final local = known.where((host) => _localHosts.contains(host.address));
    final chosen = known.length == 1 ? known.single : local.singleOrNull;
    if (chosen != null) {
      // `null` is the refusal here, with no error beside it; what counts is
      // whether the two are connected now.
      await _call('web.connect', [chosen.id]);
      if (await _call('web.connected') == true) {
        _attachFailedAt = null;
        return;
      }
    }
    _attachFailedAt = clock();
    throw const DelugeDaemonDetached();
  }

  static const _localHosts = {'127.0.0.1', 'localhost', '::1'};

  // ── Reads ─────────────────────────────────────────────────────────────────

  /// The queue, the daemon's figures and the labels, in one round trip.
  Future<DelugeSnapshot> snapshot() async {
    var ui = await _updateUi();
    if (ui['connected'] != true) {
      _daemonSeenAt = null;
      await _attachDaemon();
      ui = await _updateUi();
      if (ui['connected'] != true) throw const DelugeDaemonDetached();
    }
    final readAt = clock();
    _daemonSeenAt = readAt;
    final seconds = readAt.millisecondsSinceEpoch ~/ 1000;

    // The Web UI answers from a cache of its own, and a torrent just stopped
    // still reads `Seeding` there for a second or two. The read after a write
    // is the one that says what the write did, so it asks the daemon.
    final wroteAt = _wroteAt;
    final listed =
        wroteAt != null && readAt.difference(wroteAt) < _webCacheLasts
        ? await _call('core.get_torrents_status', [
            const <String, Object?>{},
            _listKeys,
          ])
        : ui['torrents'];

    final raw = <String, Map<String, dynamic>>{
      if (listed case final Map<dynamic, dynamic> torrents)
        for (final MapEntry(:key, :value) in torrents.entries)
          if (value is Map) key.toString(): value.cast<String, dynamic>(),
    };
    _noteResumed(raw, seconds);
    final input = (raw: raw, readAt: seconds, resumed: Map.of(_resumedAt));
    // A seedbox's two thousand torrents, every three seconds while the queue
    // is on screen: read off the UI isolate past a library's worth; a handful
    // is not worth the hop.
    final torrents = await (raw.length > _isolateParseThreshold
        ? compute(_parseTorrents, input)
        : SynchronousFuture(_parseTorrents(input)));

    final stats = ui['stats'];
    return DelugeSnapshot(
      torrents: torrents,
      stats: DelugeStats.fromJson(
        stats is Map ? stats.cast<String, dynamic>() : const {},
      ),
      labels: _labelsFrom(ui['filters']),
    );
  }

  /// When this client last changed something.
  DateTime? _wroteAt;

  /// Past the Web UI's own cache: 1.5 seconds per figure, and a state change
  /// it hears of starts that clock again without taking the new state
  /// (`SessionProxy`, `deluge/ui/sessionproxy.py`).
  static const _webCacheLasts = Duration(seconds: 5);

  Future<Map<String, dynamic>> _updateUi() async {
    final result = await _call('web.update_ui', [
      _listKeys,
      const <String, Object?>{},
    ]);
    return result is Map ? result.cast<String, dynamic>() : const {};
  }

  /// The Label plugin's registry, out of the sidebar filters the Web UI sends
  /// with every update: `[[name, count], …]`, with one entry for "all" and one
  /// for "none". No `label` filter means no plugin.
  static List<String>? _labelsFrom(Object? filters) {
    final entries = filters is Map ? filters['label'] : null;
    if (entries is! List) return null;
    return List.unmodifiable([
      for (final entry in entries)
        if (entry is List && entry.isNotEmpty)
          if (entry.first?.toString() ?? '' case final name
              when name.isNotEmpty && name != _allLabels)
            name,
    ]);
  }

  /// The filter entry that is every torrent. Never a label: the plugin lowers
  /// every name it is given.
  static const _allLabels = 'All';

  /// Each torrent's last seen state, and when it was seen to start again.
  final _lastState = <String, String>{};
  final _resumedAt = <String, int>{};

  /// Remembers when a stopped or queued torrent began to download: Deluge
  /// dates the last transfer and the addition, never the start.
  void _noteResumed(Map<String, Map<String, dynamic>> raw, int seconds) {
    _lastState.removeWhere((hash, _) => !raw.containsKey(hash));
    _resumedAt.removeWhere((hash, _) => !raw.containsKey(hash));
    for (final MapEntry(key: hash, value: torrent) in raw.entries) {
      final state = torrent['state']?.toString() ?? '';
      final before = _lastState[hash];
      if (before != null &&
          before != state &&
          state == DelugeState.downloading.wire) {
        _resumedAt[hash] = seconds;
      }
      _lastState[hash] = state;
    }
  }

  static const _listKeys = [
    'name',
    'state',
    'message',
    'progress',
    'total_size',
    'total_wanted',
    'total_done',
    'total_remaining',
    'download_payload_rate',
    'upload_payload_rate',
    'eta',
    'ratio',
    'total_uploaded',
    'all_time_download',
    'download_location',
    'time_added',
    'completed_time',
    'time_since_transfer',
    'active_time',
    'num_peers',
    'num_seeds',
    'total_peers',
    'total_seeds',
    'queue',
    'is_finished',
    'private',
    'max_download_speed',
    'max_upload_speed',
    'tracker_host',
    'tracker_status',
    // The Label plugin's. A daemon without it leaves the key out.
    'label',
  ];

  /// Every torrent the daemon holds.
  Future<List<DelugeTorrent>> torrents() async => (await snapshot()).torrents;

  /// The daemon's version. Doubles as the check that everything is in place:
  /// the address, the password, and a daemon behind the Web UI.
  Future<String> version() async =>
      (await _daemonCall('daemon.get_version'))?.toString() ?? '';

  /// Verifies the configured URL and password.
  Future<bool> testConnection() async {
    await version();
    return true;
  }

  /// The daemon's settings, with its version and the port in use.
  Future<DelugeSession> session() async {
    final config = await _daemonCall('core.get_config_values', [
      DelugeSession.configKeys,
    ]);
    final version = await this.version();
    final port = await _daemonCall('core.get_listen_port');
    return DelugeSession.fromConfig(
      config is Map ? config.cast<String, dynamic>() : const {},
      version: version,
      activePort: port is int && port > 0 ? port : null,
    );
  }

  /// What this run of the daemon has moved.
  Future<DelugeSessionTotals> sessionTotals() async {
    final result = await _daemonCall('core.get_session_status', [
      const ['total_payload_download', 'total_payload_upload'],
    ]);
    return DelugeSessionTotals.fromJson(
      result is Map ? result.cast<String, dynamic>() : const {},
    );
  }

  /// One torrent's files, asked only when its page's Files tab is read. Empty
  /// for a magnet whose metadata has not arrived.
  Future<List<DelugeTorrentFile>> torrentFiles(String hash) async =>
      delugeFilesFromJson(
        await _torrentStatus(hash, const [
          'files',
          'file_progress',
          'file_priorities',
        ]),
      );

  /// One torrent's trackers, asked only when its page's Trackers tab is read.
  Future<List<DelugeTracker>> torrentTrackers(String hash) async {
    final trackers = (await _torrentStatus(hash, const [
      'trackers',
    ]))['trackers'];
    return [
      if (trackers is List)
        for (final tracker in trackers)
          if (tracker is Map)
            DelugeTracker.fromJson(tracker.cast<String, dynamic>()),
    ];
  }

  Future<Map<String, dynamic>> _torrentStatus(
    String hash,
    List<String> keys,
  ) async {
    // Not `web.get_torrent_status`, for the reason the list's read after a
    // write is not the Web UI's: that one answers from the cache.
    final result = await _daemonCall('core.get_torrent_status', [hash, keys]);
    return result is Map ? result.cast<String, dynamic>() : const {};
  }

  // ── Writes ────────────────────────────────────────────────────────────────

  /// Refuses an empty selection.
  ///
  /// `core.pause_torrents` and `core.resume_torrents` take a **missing** list
  /// as every torrent there is, so nothing here ever sends a list it did not
  /// check. The throw turns a selection bug into a visible error rather than
  /// a stopped library.
  static void _refuseEmpty(List<String> hashes) {
    if (hashes.isEmpty) throw const DelugeException('No torrents selected.');
  }

  /// Runs [method] on every one of [hashes].
  ///
  /// Deluge walks the list and stops at the first hash it does not know, with
  /// the rest untouched: one torrent removed from elsewhere while it was
  /// selected would make the whole selection's command fail for ever. So the
  /// command is sent once more to the ones it still holds. Every method that
  /// comes through here says the same thing twice without harm.
  Future<void> _onEach(String method, List<String> hashes) async {
    _refuseEmpty(hashes);
    try {
      await _write(method, [hashes]);
    } on DelugeException catch (e) {
      if (e.message != _gone || hashes.length == 1) rethrow;
      final held = await _daemonCall('core.get_session_state');
      final left = [
        for (final hash in hashes)
          if (held is List && held.contains(hash)) hash,
      ];
      if (left.isEmpty || left.length == hashes.length) rethrow;
      await _write(method, [left]);
    }
  }

  Future<void> start(List<String> hashes) =>
      _onEach('core.resume_torrents', hashes);

  Future<void> stop(List<String> hashes) =>
      _onEach('core.pause_torrents', hashes);

  /// Re-checks local data. Returns as soon as the daemon accepts the request:
  /// the check itself runs for minutes to hours.
  Future<void> verify(List<String> hashes) =>
      _onEach('core.force_recheck', hashes);

  Future<void> reannounce(List<String> hashes) =>
      _onEach('core.force_reannounce', hashes);

  /// Moves torrents within the queue.
  Future<void> queueMove(List<String> hashes, DelugeQueueMove move) =>
      _onEach(move.method, hashes);

  /// Removes torrents, optionally deleting their downloaded files.
  ///
  /// [deleteLocalData] is the only genuinely destructive call in this client
  /// and it is irreversible: Deluge unlinks the files, nothing goes to a trash.
  /// The UI must confirm it explicitly and separately from removal.
  ///
  /// What Deluge could not remove comes back as a **result**, `[[hash,
  /// reason], …]`, with no error beside it. A torrent that was already gone is
  /// in there too, and that is what was asked for.
  Future<void> removeTorrents(
    List<String> hashes, {
    bool deleteLocalData = false,
  }) async {
    _refuseEmpty(hashes);
    final result = await _write('core.remove_torrents', [
      hashes,
      deleteLocalData,
    ]);
    final refused = [
      for (final entry in result is List ? result : const <Object?>[])
        if (entry is List && entry.length > 1)
          if (entry[1]?.toString() ?? '' case final reason
              when !reason.contains('not in session'))
            sentenceOf(reason),
    ];
    if (refused.isEmpty) return;
    throw DelugeException(
      hashes.length == 1
          ? refused.first
          : '${refused.length} of ${hashes.length} were not removed: '
                '${refused.first}',
      rejectedByDaemon: true,
    );
  }

  /// Adds a torrent from a magnet link or a `.torrent` address, which the
  /// daemon fetches itself.
  Future<DelugeAddOutcome> addTorrent(
    String link, {
    String? downloadLocation,
    bool? paused,
    String? label,
  }) {
    final source = link.trim();
    final isMagnet = source.toLowerCase().startsWith('magnet:');
    return _add(
      isMagnet ? 'core.add_torrent_magnet' : 'core.add_torrent_url',
      [source],
      downloadLocation: downloadLocation,
      paused: paused,
      label: label,
    );
  }

  /// Adds a torrent from a `.torrent` file's bytes: for a file on this device,
  /// which the daemon cannot fetch. [name] is what Deluge calls it in its log.
  Future<DelugeAddOutcome> addTorrentFile(
    Uint8List bytes, {
    String name = 'cupola.torrent',
    String? downloadLocation,
    bool? paused,
    String? label,
  }) => _add(
    'core.add_torrent_file',
    [name, base64Encode(bytes)],
    downloadLocation: downloadLocation,
    paused: paused,
    label: label,
  );

  Future<DelugeAddOutcome> _add(
    String method,
    List<Object?> source, {
    String? downloadLocation,
    bool? paused,
    String? label,
  }) async {
    final Object? result;
    try {
      result = await _write(method, [
        ...source,
        {
          // Left out rather than defaulted: a missing option is the daemon's
          // own setting, and `false` would overrule its "add stopped".
          'add_paused': ?paused,
          if (downloadLocation != null && downloadLocation.trim().isNotEmpty)
            'download_location': downloadLocation.trim(),
        },
      ]);
    } on DelugeException catch (e) {
      final duplicate = _duplicate.firstMatch(e.message);
      if (!e.rejectedByDaemon || duplicate == null) rethrow;
      return DelugeAddOutcome(hash: duplicate.group(1), isDuplicate: true);
    }
    final hash = result?.toString() ?? '';
    if (hash.isEmpty) {
      throw const DelugeException(
        'Deluge did not add the torrent and gave no reason.',
        rejectedByDaemon: true,
      );
    }
    if (label == null || label.trim().isEmpty) {
      return DelugeAddOutcome(hash: hash);
    }
    // A label is a second request: the torrent is in by now, whatever comes of
    // it, and "could not add" would send the person to add it twice.
    try {
      await setLabel(hash, label);
      return DelugeAddOutcome(hash: hash);
    } on DelugeException catch (e) {
      return DelugeAddOutcome(hash: hash, labelFailure: e.message);
    }
  }

  static final _duplicate = RegExp(
    r'already in session \(([0-9a-fA-F]+)\)',
    caseSensitive: false,
  );

  /// This torrent's own speed limits, in **KiB per second**, 0 for none. Null
  /// leaves a limit untouched.
  ///
  /// Deluge writes "none" as `-1`; its `0` is a limit of nothing, which stops
  /// the torrent without saying so.
  Future<void> setSpeedLimits(
    List<String> hashes, {
    int? downloadKbPerSec,
    int? uploadKbPerSec,
  }) async {
    _refuseEmpty(hashes);
    await _write('core.set_torrent_options', [
      hashes,
      {
        'max_download_speed': ?_limitOnWire(downloadKbPerSec),
        'max_upload_speed': ?_limitOnWire(uploadKbPerSec),
      },
    ]);
  }

  static int? _limitOnWire(int? kbPerSec) =>
      kbPerSec == null || kbPerSec > 0 ? kbPerSec : -1;

  /// Sets the priority of files of one torrent, by file **index**.
  ///
  /// Deluge takes the whole list or nothing: one that is short by a single
  /// entry is dropped without a word. So the list in force is read first and
  /// written back with these entries changed.
  Future<void> setFilePriority(
    String hash,
    List<int> indexes,
    DelugeFilePriority priority,
  ) async {
    if (indexes.isEmpty) throw const DelugeException('No files selected.');
    final held = (await _torrentStatus(hash, const [
      'file_priorities',
    ]))['file_priorities'];
    final priorities = held is List ? [...held] : <Object?>[];
    if (indexes.any((index) => index < 0 || index >= priorities.length)) {
      throw const DelugeException(
        'The files of this torrent have changed. Read them again and retry.',
        rejectedByDaemon: true,
      );
    }
    for (final index in indexes) {
      priorities[index] = priority.code;
    }
    await _write('core.set_torrent_options', [
      [hash],
      {'file_priorities': priorities},
    ]);
  }

  /// The name the Label plugin will keep [label] under: it lowers every name.
  static String normaliseLabel(String label) => label.trim().toLowerCase();

  /// Whether the Label plugin takes this name: letters without accents,
  /// digits, `_`, `-` and `.`.
  static bool isValidLabel(String label) =>
      RegExp(r'^[a-z0-9_\-.]+$').hasMatch(normaliseLabel(label));

  /// Files [hash] under [label], creating the label when the plugin does not
  /// hold it yet, or takes its label away when [label] is empty.
  Future<void> setLabel(String hash, String label) async {
    final name = normaliseLabel(label);
    if (name.isNotEmpty) {
      final known = await _daemonCall('label.get_labels');
      if (known is! List || !known.contains(name)) {
        await _write('label.add', [name]);
      }
    }
    await _write('label.set_torrent', [hash, name]);
  }

  /// Switches the Label plugin on. It ships with Deluge, disabled.
  Future<void> enableLabels() async {
    await _write('core.enable_plugin', ['Label']);
    // `core.enable_plugin` answers the same whether the plugin came up or was
    // never installed; the list of what is running is the answer.
    final enabled = await _daemonCall('core.get_enabled_plugins');
    if (enabled is List && enabled.contains('Label')) return;
    throw const DelugeException(
      'The Label plugin did not start. Check that it is installed on the '
      'Deluge host.',
      rejectedByDaemon: true,
    );
  }

  /// Writes the settings Cupola's Session tab exposes. Null means leave the
  /// daemon's setting untouched; the two speed limits take 0 for none.
  Future<void> setSessionPreferences({
    int? downloadLimitKb,
    int? uploadLimitKb,
    int? listenPort,
    bool? randomPort,
    bool? upnp,
    bool? natPmp,
    bool? dht,
    bool? peerExchange,
    bool? localDiscovery,
    DelugeEncryption? encryption,
    int? maxConnections,
    int? maxConnectionsPerTorrent,
    int? maxActiveDownloading,
    int? maxActiveSeeding,
    int? maxActive,
    bool? ignoreSlowTorrents,
    bool? queueNewToTop,
    bool? stopSeedAtRatio,
    double? stopSeedRatio,
    bool? removeSeedAtRatio,
    bool? addPaused,
    bool? preAllocate,
  }) async {
    final values = <String, Object?>{
      'max_download_speed': ?_limitOnWire(downloadLimitKb),
      'max_upload_speed': ?_limitOnWire(uploadLimitKb),
      if (listenPort != null) 'listen_ports': [listenPort, listenPort],
      'random_port': ?randomPort,
      'upnp': ?upnp,
      'natpmp': ?natPmp,
      'dht': ?dht,
      'utpex': ?peerExchange,
      'lsd': ?localDiscovery,
      'enc_in_policy': ?encryption?.code,
      'enc_out_policy': ?encryption?.code,
      'max_connections_global': ?maxConnections,
      'max_connections_per_torrent': ?maxConnectionsPerTorrent,
      'max_active_downloading': ?maxActiveDownloading,
      'max_active_seeding': ?maxActiveSeeding,
      'max_active_limit': ?maxActive,
      'dont_count_slow_torrents': ?ignoreSlowTorrents,
      'queue_new_to_top': ?queueNewToTop,
      'stop_seed_at_ratio': ?stopSeedAtRatio,
      'stop_seed_ratio': ?stopSeedRatio,
      'remove_seed_at_ratio': ?removeSeedAtRatio,
      'add_paused': ?addPaused,
      'pre_allocate_storage': ?preAllocate,
    };
    if (values.isEmpty) return;
    await _write('core.set_config', [values]);
  }

  void close({bool force = false}) => _dio.close(force: force);
}

/// What an add came to.
class DelugeAddOutcome {
  const DelugeAddOutcome({
    required this.hash,
    this.isDuplicate = false,
    this.labelFailure,
  });

  final String? hash;

  /// Deluge already had it: nothing was added and nothing was changed.
  final bool isDuplicate;

  /// Why the torrent went in without its label, in Deluge's words, or null
  /// when there was nothing to say.
  final String? labelFailure;
}

/// How many torrents make reading them worth an isolate: the threshold the
/// other torrent clients use.
const int _isolateParseThreshold = 200;

List<DelugeTorrent> _parseTorrents(
  ({
    Map<String, Map<String, dynamic>> raw,
    int readAt,
    Map<String, int> resumed,
  })
  input,
) => [
  for (final MapEntry(key: hash, value: torrent) in input.raw.entries)
    DelugeTorrent.fromJson(
      hash,
      torrent,
      readAt: input.readAt,
      resumedDate: input.resumed[hash] ?? 0,
    ),
];
