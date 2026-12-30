import 'dart:convert';

import 'package:dio/dio.dart';

import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/core/network/redirect_guard.dart';
import 'package:cupola/core/network/write_outcome.dart';
import 'package:cupola/core/utils/url_utils.dart';
import 'package:cupola/features/nzbget/domain/models/nzbget_models.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// Error thrown by [NzbgetClient]. Carries the [reason] so a caller verifying
/// the connection can tell an unreachable host from rejected credentials.
class NzbgetException
    implements Exception, HasFailureReason, HasFailureCause, HasServiceRefusal {
  const NzbgetException(
    this.message, {
    this.reason = ServiceFailureReason.unknown,
    this.refusedByService = false,
    this.cause,
  });
  final String message;
  @override
  final ServiceFailureReason reason;

  /// NZBGet read the request and answered it with an `error` of its own. That
  /// is a different fact from an answer that never came back.
  @override
  final bool refusedByService;

  /// The failure this wraps, when it wraps one: what it knew (which gateway
  /// answered, for one) survives the wrapping.
  final Object? cause;

  @override
  Object? get failureCause => cause;
  @override
  String toString() => 'NzbgetException: $message';
}

/// Client for the NZBGet JSON-RPC API.
///
/// NZBGet authenticates with HTTP Basic auth (ControlUsername/ControlPassword)
/// and only accepts positional parameters. Base64 Basic credentials are
/// cleartext-equivalent, so a scheme-less URL defaults to HTTPS (security
/// standard §10.2 #9); the credentials only ever travel in the `Authorization`
/// header, never in the URL.
class NzbgetClient {
  /// [certFingerprint], when non-empty, is a self-signed certificate the user
  /// explicitly trusted for this origin (trust-on-first-use, ADR-6). Ignored
  /// when [dio] is injected: a caller supplying its own transport owns its
  /// TLS behaviour too.
  NzbgetClient({
    required String url,
    this.username,
    this.password,
    Dio? dio,
    String? certFingerprint,
    Map<String, String> accessHeaders = const {},

    /// Away from home with no address away: every request is refused, and
    /// nothing is dialled (`OnlyAtHomeRefusal`).
    ServiceKey? onlyAtHome,
  }) : baseUrl = UrlUtils.normalizeBaseUrl(url) {
    // Redirects are followed by hand so the Basic credential is never replayed
    // to a host the user did not configure. `dart:io` is not enough on its own:
    // it copies `Authorization` when the redirect target is a *parent* of the
    // original host, so `nzbget.homelab.net` → `homelab.net` hands the password
    // over, and on a home network that apex is usually a shared reverse proxy
    // or a wildcard catch-all.
    _dio = guardedDio(
      baseUrl: baseUrl,
      injected: dio,
      certFingerprint: certFingerprint,
      accessHeaders: accessHeaders,
      onlyAtHome: onlyAtHome,
      // It signs in with Basic itself: a Basic 401 is its own refusal.
      nativeBasicAuth: true,
    );
  }

  final String baseUrl;
  final String? username;
  final String? password;
  late final Dio _dio;
  int _requestId = 0;

  Map<String, String> get _authHeaders {
    final user = username?.trim() ?? '';
    if (user.isEmpty) return const {};
    final token = base64Encode(utf8.encode('$user:${password ?? ''}'));
    return {'Authorization': 'Basic $token'};
  }

  /// Performs a JSON-RPC call. NZBGet only supports positional [params].
  Future<dynamic> _call(
    String method, [
    List<dynamic> params = const [],
  ]) async {
    try {
      final response = await _dio.post(
        '/jsonrpc',
        data: {
          'jsonrpc': '2.0',
          'method': method,
          'params': params,
          'id': ++_requestId,
        },
        options: Options(
          headers: {..._authHeaders, 'Content-Type': 'application/json'},
        ),
      );
      final data = response.data;
      final Map<String, dynamic> map;
      if (data is Map) {
        map = data.cast<String, dynamic>();
      } else if (data is String) {
        // A 200 carrying HTML means the URL points at something that is not the
        // JSON-RPC endpoint. Decoding it raw threw a FormatException that
        // escaped the exception contract and could not be classified; naming it
        // `notFound` tells the user the API is not at this address.
        try {
          final decoded = jsonDecode(data);
          if (decoded is! Map) throw const FormatException();
          map = decoded.cast<String, dynamic>();
        } on FormatException {
          throw const NzbgetException(
            'The NZBGet JSON-RPC API did not answer at this address. Check the '
            'URL and port.',
            reason: ServiceFailureReason.notFound,
          );
        }
      } else {
        throw const NzbgetException(
          'The NZBGet JSON-RPC API did not answer at this address. Check the '
          'URL and port.',
          reason: ServiceFailureReason.notFound,
        );
      }
      final error = map['error'];
      if (error != null) {
        final message = error is Map
            ? (error['message'] ?? error).toString()
            : error.toString();
        throw NzbgetException(message, refusedByService: true);
      }
      return map['result'];
    } on DioException catch (e) {
      throw NzbgetException(
        e.message ?? 'NZBGet request failed',
        reason: classifyConnectionFailure(e),
        cause: e,
      );
    }
  }

  /// Server version. Doubles as a lightweight reachability/auth probe.
  Future<String> version() async {
    return (await _call('version')).toString();
  }

  /// Global download status (rate, remaining size, paused).
  Future<NzbgetStatus> status() async {
    final result = await _call('status');
    return NzbgetStatus.fromJson((result as Map).cast<String, dynamic>());
  }

  /// The active download queue.
  Future<List<NzbgetGroup>> listGroups() async {
    final result = await _call('listgroups', [0]);
    return (result as List)
        .whereType<Map>()
        .map((e) => NzbgetGroup.fromJson(e.cast<String, dynamic>()))
        .toList(growable: false);
  }

  /// Recent completed/failed downloads.
  Future<List<NzbgetHistoryItem>> history({bool hidden = false}) async {
    final result = await _call('history', [hidden]);
    return (result as List)
        .whereType<Map>()
        .map((e) => NzbgetHistoryItem.fromJson(e.cast<String, dynamic>()))
        .toList(growable: false);
  }

  /// Configured RSS feeds.
  ///
  /// The public RPC API exposes feeds as numbered `config` options; it does not
  /// expose the `listfeeds` / `viewfeed` methods older planning notes assumed.
  ///
  /// `config` is the whole settings document, which includes `ControlPassword`
  /// and every `ServerN.Password`. There is no narrower call: NZBGet has no
  /// per-section read, so the mitigation is downstream instead:
  /// [nzbgetFeedsFromConfig] keeps only `FeedN.*` options and the rest is
  /// dropped on the floor with the response. Nothing here logs the body, and
  /// nothing but the feed records leaves this method.
  Future<List<NzbgetFeed>> feeds() async {
    return (await config()).feeds;
  }

  /// The whole `config` document read once and parsed into its three views,
  /// so a session that shows feeds, categories and servers asks NZBGet for
  /// the document once, not once per surface. The document carries
  /// credentials; only the parsed records leave this method, as [feeds]
  /// states.
  Future<NzbgetConfig> config() async {
    final raw = await _call('config');
    return (
      feeds: nzbgetFeedsFromConfig(raw),
      categories: nzbgetCategoriesFromConfig(raw),
      servers: nzbgetServersFromConfig(raw),
    );
  }

  /// The configured categories, read from the same `config` document feeds
  /// read: NZBGet has no `get_cats` call, so numbered `CategoryN.*` options are
  /// the protocol's own way to enumerate them. Only a category's name leaves
  /// this method; the rest of the document, credentials included, is dropped
  /// with the response, as [feeds] explains.
  Future<List<NzbgetCategory>> categories() async {
    return (await config()).categories;
  }

  /// The configured news servers, read from the same `config` document.
  ///
  /// Only the five non-secret `ServerN.*` fields [NzbgetServer] models are
  /// kept: `Host`, `Port`, `Encryption`, `Connections` and `JoinGroup`. A
  /// server's username and password are never read into a model, stored or
  /// logged.
  Future<List<NzbgetServer>> servers() async {
    return (await config()).servers;
  }

  /// Recent screen-log entries. `log` accepts positional `(IDFrom, count)` and
  /// requires one of the two values to be zero; using a count asks for the most
  /// recent [limit] records without maintaining a client-side cursor.
  Future<List<NzbgetMessage>> messages({int limit = 200}) async {
    final result = await _call('log', [0, limit]);
    if (result is! List) return const [];
    return result
        .whereType<Map>()
        .map((entry) => NzbgetMessage.fromJson(entry.cast<String, dynamic>()))
        .toList(growable: false);
  }

  /// Verifies the configured URL + credentials. Returns true on success.
  Future<bool> testConnection() async {
    await version();
    return true;
  }

  Future<void> pauseDownload() async {
    await _call('pausedownload');
  }

  Future<void> resumeDownload() async {
    await _call('resumedownload');
  }

  /// Queues an NZB from a URL, or from the file itself in base64. NZBGet's
  /// `append` takes positional params; when [content] is a URL, NZBGet fetches
  /// it server-side, and an empty [name] leaves the naming to the answer. The duplicate-handling tail is part of the live API
  /// contract, including on current NZBGet v26 servers.
  Future<int> append(
    String name,
    String content, {
    String category = '',
    int priority = 0,
    bool addToTop = false,
    bool addPaused = false,
    String dupeKey = '',
    int dupeScore = 0,
    String dupeMode = 'SCORE',
  }) async {
    final result = await _call('append', [
      name,
      content,
      category,
      priority,
      addToTop,
      addPaused,
      dupeKey,
      dupeScore,
      dupeMode,
    ]);
    // Returns the new NZBID (>0) on success, 0/false on failure.
    if (result is num) return result.toInt();
    return result == true ? 1 : 0;
  }

  /// Low-level queue edit. NZBGet's `editqueue` is positional:
  /// (Command, Offset, EditText, IDs). Group commands ignore Offset/EditText.
  Future<bool> editQueue(
    String command,
    List<int> ids, {
    int offset = 0,
    String editText = '',
  }) async {
    final result = await _call('editqueue', [command, offset, editText, ids]);
    return result == true;
  }

  /// Pauses every group in [nzbIds]. One call for the whole selection: the
  /// JSON-RPC command takes the ids as one list, so a bulk action is never a
  /// loop of requests whose halfway state nobody can read.
  Future<bool> pauseGroups(List<int> nzbIds) => editQueue('GroupPause', nzbIds);

  /// Resumes every group in [nzbIds], in one call, as [pauseGroups].
  Future<bool> resumeGroups(List<int> nzbIds) =>
      editQueue('GroupResume', nzbIds);

  /// Removes every group in [nzbIds], in one call, as [pauseGroups].
  Future<bool> deleteGroups(List<int> nzbIds) =>
      editQueue('GroupDelete', nzbIds);

  Future<bool> pauseGroup(int nzbId) => pauseGroups([nzbId]);
  Future<bool> resumeGroup(int nzbId) => resumeGroups([nzbId]);
  Future<bool> deleteGroup(int nzbId) => deleteGroups([nzbId]);
  Future<bool> deleteHistory(int nzbId) => editQueue('HistoryDelete', [nzbId]);

  void close({bool force = false}) => _dio.close(force: force);
}
