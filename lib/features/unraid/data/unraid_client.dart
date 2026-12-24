import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:cupola/core/capability/permission_refusal.dart';
import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/core/network/redirect_guard.dart';
import 'package:cupola/core/utils/url_utils.dart';
import 'package:cupola/features/unraid/domain/models/unraid_models.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// Error thrown by [UnraidClient]. Carries the [reason] so a caller verifying
/// the connection can tell an unreachable host from a rejected API key.
class UnraidException
    implements
        Exception,
        HasFailureReason,
        HasPermissionRefusal,
        HasFailureCause {
  const UnraidException(
    this.message, {
    this.reason = ServiceFailureReason.unknown,
    this.forbidden = false,
    this.cause,
    this.code,
  });

  /// The GraphQL error's `extensions.code`, when the server gave one.
  ///
  /// For the client's own use, never for words on screen: the one reading
  /// today is [unknownField], which says the server's schema has no such
  /// field, so a caller can withdraw what that field would have drawn.
  final String? code;

  /// The server's schema does not have a field the document asked for
  /// (Apollo's `GRAPHQL_VALIDATION_FAILED`, answered with a 400): an API older
  /// than the field, or one that renamed it. Asking again cannot help.
  bool get unknownField => code == 'GRAPHQL_VALIDATION_FAILED';

  /// The failure this wraps, when it wraps one: what it knew (which gateway
  /// answered, for one) survives the wrapping.
  final Object? cause;

  @override
  Object? get failureCause => cause;

  final String message;
  @override
  final ServiceFailureReason reason;

  /// Unraid answered `FORBIDDEN`: the key is valid and may not do this.
  ///
  /// Its own flag because the message is "Forbidden resource", which the
  /// generic message heuristic folds into *unauthorized*, and a key that
  /// works but may not write is not a key that does not work.
  final bool forbidden;

  @override
  bool get isPermissionRefusal => forbidden;

  @override
  String toString() => 'UnraidException: $message';
}

/// The exception one GraphQL error entry stands for.
///
/// Unraid answers **200** with a GraphQL error for both a bad key and a
/// refused permission, so the status says nothing. The error's
/// `extensions.code` does: `FORBIDDEN` (Nest's `ForbiddenException`, message
/// "Forbidden resource") is a valid key that may not do this, and
/// `UNAUTHENTICATED` is a key that does not work. Anything else (an older
/// server with no code) falls back to reading the message.
@visibleForTesting
UnraidException unraidGraphQlError(Object? error, {Object? cause}) {
  final message = error is Map
      ? (error['message'] ?? error).toString()
      : error.toString();
  final extensions = error is Map ? error['extensions'] : null;
  final code = extensions is Map
      ? extensions['code']?.toString().toUpperCase()
      : null;
  return switch (code) {
    'FORBIDDEN' => UnraidException(
      message,
      forbidden: true,
      cause: cause,
      code: code,
    ),
    'UNAUTHENTICATED' => UnraidException(
      message,
      reason: ServiceFailureReason.unauthorized,
      cause: cause,
      code: code,
    ),
    _ => UnraidException(
      message,
      reason: looksUnauthorizedMessage(message)
          ? ServiceFailureReason.unauthorized
          : ServiceFailureReason.unknown,
      cause: cause,
      code: code,
    ),
  };
}

/// The first GraphQL error a failed HTTP answer carries, or null when its body
/// is not a GraphQL error document.
///
/// Apollo answers a document its schema rejects with a **400** whose body is
/// `{"errors": [{"message": "Cannot query field …", "extensions": {"code":
/// "GRAPHQL_VALIDATION_FAILED"}}]}`. Dio throws on the status before the body
/// is read, so without this the server's own sentence, and its code, were lost
/// behind Dio's generic one.
Object? _graphQlErrorOf(Response<dynamic>? response) {
  final raw = response?.data;
  try {
    final decoded = raw is String ? jsonDecode(raw) : raw;
    final errors = decoded is Map ? decoded['errors'] : null;
    return errors is List && errors.isNotEmpty ? errors.first : null;
  } on FormatException {
    return null;
  }
}

/// Client for the Unraid GraphQL API.
///
/// Authenticates with the `x-api-key` header (security §10.2 #10). Every
/// dynamic *value* is passed through the GraphQL `variables` map, never
/// string-interpolated into the query (§10.2 #11).
///
/// The one document that is not a compile-time constant is [runVmAction]'s,
/// because the thing that varies there is a **field name** and GraphQL has no
/// variable for that. It is built from `UnraidVmAction.graphQl`, a closed enum
/// whose six values are spelled in this file, so nothing a server or a user
/// says can reach the document. That is the whole of the exception; a field
/// name that came from outside the enum would be an injection.
///
/// The Unraid API is built into Unraid 7.2 and later and comes with the
/// Unraid Connect plugin before that; an API key is created under Settings →
/// Management Access → API Keys. The GraphQL sandbox is only the explorer, not
/// a switch for the API.
///
/// **The floor is Unraid API 4.25.3 (Unraid 7.2.0).** Every document below is
/// checked against that release's schema and against 4.37.11 (Unraid 7.3.5)
/// by `test/features/unraid/contract/unraid_schema_test.dart`, from untouched
/// captures of upstream's `generated-schema.graphql`. A field added after
/// 4.25.3 must not be asked for here: a server rejects the whole document over
/// one field it does not know.
class UnraidClient {
  /// [certFingerprint], when non-empty, is a self-signed certificate the user
  /// explicitly trusted for this origin (trust-on-first-use, ADR-6). Ignored
  /// when [dio] is injected: a caller supplying its own transport owns its
  /// TLS behaviour too.
  UnraidClient({
    required String url,
    required String apiKey,
    Dio? dio,
    String? certFingerprint,
    Map<String, String> accessHeaders = const {},

    /// Away from home with no address away: every request is refused, and
    /// nothing is dialled (`OnlyAtHomeRefusal`).
    ServiceKey? onlyAtHome,
  }) : baseUrl = UrlUtils.normalizeBaseUrl(url),
       _apiKey = apiKey.trim() {
    // Redirects are followed manually so `x-api-key` is never replayed to an
    // unconfigured host (a 303 would also downgrade this POST to GET).
    _dio = guardedDio(
      baseUrl: baseUrl,
      injected: dio,
      certFingerprint: certFingerprint,
      accessHeaders: accessHeaders,
      onlyAtHome: onlyAtHome,
    );
  }

  final String baseUrl;
  final String _apiKey;
  late final Dio _dio;

  /// Decodes a GraphQL response body, or throws an [UnraidException] the caller
  /// can classify.
  ///
  /// A 200 carrying HTML (the URL points at some other web app, or at a reverse
  /// proxy's landing page) used to throw a raw `TypeError`/`FormatException`
  /// that was neither an `UnraidException` nor classifiable, so the UI fell back
  /// to a generic failure. `notFound` says the useful thing: the API is not here.
  static Map<String, dynamic> _decodeGraphQl(dynamic raw) {
    const notGraphQl =
        'The Unraid GraphQL API did not answer at this address. '
        'Check the URL and that the API is enabled.';
    try {
      final decoded = raw is String ? jsonDecode(raw) : raw;
      if (decoded is Map) return decoded.cast<String, dynamic>();
    } on FormatException {
      throw const UnraidException(
        notGraphQl,
        reason: ServiceFailureReason.notFound,
      );
    }
    throw const UnraidException(
      notGraphQl,
      reason: ServiceFailureReason.notFound,
    );
  }

  /// Whether this server's API turned out older than the floor: it refused a
  /// document over one of [_laterFields]. It will not learn them while the
  /// client lives, so nothing asks for them again.
  var _olderApi = false;

  /// The fields a page can do without, which the schema gained after 4.10. An
  /// older API (a Connect plugin nobody updated) refuses a whole document over
  /// one of them, and took the array, every container and a disk's page down
  /// for a line each.
  static const _laterFields = [
    'parityCheckStatus { $_parityFields } ',
    'isUpdateAvailable ',
    ' isSpinning',
  ];

  /// [document] as an API older than the floor can answer it.
  @visibleForTesting
  static String forOlderApi(String document) => _laterFields.fold(
    document,
    (asked, field) => asked.replaceAll(field, ''),
  );

  /// Asks [document], and asks again without [_laterFields] when the server's
  /// schema has not got them. Asking twice is safe for a mutation too: a
  /// document that fails validation is refused before anything runs.
  Future<Map<String, dynamic>> _query(
    String document, {
    Map<String, dynamic>? variables,
  }) async {
    final older = forOlderApi(document);
    if (_olderApi) return _ask(older, variables: variables);
    try {
      return await _ask(document, variables: variables);
    } on UnraidException catch (error) {
      if (!error.unknownField || older == document) rethrow;
      final answer = await _ask(older, variables: variables);
      _olderApi = true;
      return answer;
    }
  }

  Future<Map<String, dynamic>> _ask(
    String document, {
    Map<String, dynamic>? variables,
  }) async {
    try {
      final response = await _dio.post(
        '/graphql',
        data: {'query': document, 'variables': ?variables},
        options: Options(
          headers: {'x-api-key': _apiKey, 'Content-Type': 'application/json'},
        ),
      );
      final map = _decodeGraphQl(response.data);
      final errors = map['errors'];
      if (errors is List && errors.isNotEmpty) {
        throw unraidGraphQlError(errors.first);
      }
      return (map['data'] as Map?)?.cast<String, dynamic>() ?? const {};
    } on DioException catch (e) {
      final graphQl = _graphQlErrorOf(e.response);
      if (graphQl != null) {
        final said = unraidGraphQlError(graphQl, cause: e);
        // The server's verdict on the key wins over the status; anything else
        // keeps the status's classification, with the server's sentence and
        // code instead of Dio's.
        if (said.forbidden ||
            said.reason == ServiceFailureReason.unauthorized) {
          throw said;
        }
        throw UnraidException(
          said.message,
          reason: classifyConnectionFailure(e),
          cause: e,
          code: said.code,
        );
      }
      throw UnraidException(
        e.message ?? 'Unraid request failed',
        reason: classifyConnectionFailure(e),
        cause: e,
      );
    }
  }

  static const _infoQuery = 'query { info { os { distro release uptime } } }';
  // The fields one slot's row and page read. Parity, data and cache slots are
  // the same type, so they ask for the same ones. `id` is the slot's
  // `PrefixedID`, which is what `Query.disk(id)` is asked with; `fsSize`,
  // `fsFree` and `fsUsed` are its filesystem's capacity, absent on a parity
  // slot because parity has no filesystem.
  static const _arrayDiskFields =
      'id name status temp size device numErrors fsSize fsFree fsUsed';
  // Parity and cache slots are their own lists in Unraid's schema, beside
  // `disks`, which holds the data drives only. Asked for disks alone, a
  // disabled parity drive, the fault Unraid users fear most, was invisible.
  //
  // `parityCheckStatus` is the check itself: its state, how far it got, the
  // errors it found, and the last one's date, length and speed. It is a field
  // of `array` at the floor (4.25.3), not a document of its own, so it costs
  // the Array tab nothing to read.
  // The check's fields, in a pattern string: `paused` is Unraid's own field
  // name, read off the wire and never shown (`Paused → Stopped` is a word for
  // copy, and this is not copy).
  static const _parityFields =
      r'status progress errors date duration speed running paused correcting';
  static const _arrayQuery =
      'query { array { state capacity { kilobytes { free used total } } '
      'parityCheckStatus { $_parityFields } '
      'parities { $_arrayDiskFields } disks { $_arrayDiskFields } '
      'caches { $_arrayDiskFields } } }';
  // The fields one container's row reads, in one place: the list and every
  // container mutation ask for the same ones, which is what lets the reply
  // redraw the row instead of the app reading the whole list again. `image`,
  // `ports` and `sizeRootFs` are what its page shows; `mounts` is deliberately
  // not asked for, because the SDL types it `[JSON!]` without a shape and no
  // capture here proves one, so there would be nothing to read out of it.
  static const _containerFields =
      'id names state status autoStart isUpdateAvailable image '
      'ports { ip privatePort publicPort type } sizeRootFs';
  // `docker { containers }` from API 4.0.0 on. The root `dockerContainers`
  // that Unraid's own API guide still shows left the schema before 4.9.0, so
  // every Unraid from 7.2 on rejected the whole document with a 400.
  static const _dockerQuery =
      'query { docker { containers { $_containerFields } } }';
  // CPU and memory only. `metrics` is in the schema from API 4.15.0, and
  // `network` and `temperature` only after 4.25.3 (Unraid 7.2.0): asked for
  // here, they would take CPU and memory down with them on 7.2.
  static const _metricsQuery =
      'query { metrics { cpu { percentTotal } '
      'memory { total available percentTotal } } }';
  static const _capabilitiesQuery =
      'query { me { roles permissions { resource actions } } }';
  static const _vmsQuery = 'query { vms { domains { id name state } } }';
  static const _notificationsQuery =
      r'query Notifications($filter: NotificationFilter!) { '
      r'notifications { overview { unread { info warning alert total } '
      r'archive { info warning alert total } } list(filter: $filter) { '
      'id title subject description importance link type timestamp '
      'formattedTimestamp } } }';
  // Only the fields the committed SDL declares AND `UnraidShare` reads.
  //
  // Every one of these is in `Share` at the floor (4.25.3, `:227-274`):
  // `free`, `include`, `exclude`, `allocator`, `splitLevel` and `floor` were
  // once said to be absent from the SDL, which the capture contradicts. `cow`
  // and `color` are in the SDL too and are still left out: both are plain
  // strings with a one-word doc line, so neither's meaning is established
  // here, and a page that prints a raw token has not shown the user anything.
  static const _sharesQuery =
      'query { shares { id name free used size include exclude cache comment '
      'allocator splitLevel floor luksStatus } }';

  /// One physical disk, by the `PrefixedID` its array slot carries.
  ///
  /// `Query.disk(id)` is the only read that carries the SMART verdict, the
  /// serial number and the drive's own interface; `ArrayDisk` (the slot) has
  /// neither. Both exist at the floor.
  static const _diskQuery =
      r'query Disk($id: PrefixedID!) { disk(id: $id) { '
      'id device type name vendor size serialNum interfaceType smartStatus '
      'temperature isSpinning } }';

  /// The services Unraid runs, read only: no service mutation exists in either
  /// capture.
  static const _servicesQuery =
      'query { services { id name online uptime { timestamp } version } }';

  /// The box's own settings, read only: the Mutation declares no `vars` arm in
  /// either capture.
  static const _varsQuery =
      'query { vars { id name timeZone useNtp ntpServer1 ntpServer2 '
      'ntpServer3 ntpServer4 port portssl useSsl useSsh portssh useTelnet '
      'porttelnet startArray } }';

  /// The document [runVmAction] sends for [action].
  ///
  /// Public because the field name is the thing that varies and GraphQL has no
  /// variable for a field name, so the contract test has to be able to ask for
  /// every spelling this client can emit rather than trusting that six enum
  /// values match six mutations.
  @visibleForTesting
  static String vmActionDocument(UnraidVmAction action) =>
      r'mutation VmAction($id: PrefixedID!) { vm { '
      '${action.graphQl}(id: \$id) } }';

  /// The document [runContainerAction] sends for [action].
  ///
  /// Built rather than written out for the reason [vmActionDocument] is: the
  /// field name varies and GraphQL has no variable for one. [UnraidDockerAction]
  /// is a closed enum, so only `start` and `stop` can reach the document.
  @visibleForTesting
  static String containerActionDocument(UnraidDockerAction action) =>
      r'mutation ContainerAction($id: PrefixedID!) { docker { '
      '${action.graphQl}(id: \$id) { $_containerFields } } }';

  /// The document [runParityAction] sends for [action].
  ///
  /// `start` is the only one that takes an argument: `correct`, which decides
  /// whether the check writes what it can repair back to parity. The others
  /// take none, and all four answer the schema's `JSON` scalar, so they select
  /// no fields at all.
  @visibleForTesting
  static String parityActionDocument(UnraidParityAction action) =>
      switch (action) {
        UnraidParityAction.start =>
          r'mutation ParityCheckStart($correct: Boolean!) { parityCheck { '
              r'start(correct: $correct) } }',
        UnraidParityAction.pause =>
          'mutation ParityCheckPause { parityCheck { pause } }',
        UnraidParityAction.resume =>
          'mutation ParityCheckResume { parityCheck { resume } }',
        UnraidParityAction.cancel =>
          'mutation ParityCheckCancel { parityCheck { cancel } }',
      };

  static const _archiveNotificationMutation =
      r'mutation ArchiveNotification($id: PrefixedID!) { '
      r'archiveNotification(id: $id) { id title subject description '
      'importance link type timestamp formattedTimestamp } }';

  /// Archives every notification, of every importance.
  ///
  /// `archiveAll(importance: NotificationImportance)` takes one argument at the
  /// floor, and it is optional: left out, Unraid archives the lot, which is the
  /// promise the button makes. The reply is the new overview, which the caller
  /// does not read: the list is read again, because archiving one notification
  /// changes the unread and the archived lists at once.
  static const _archiveAllMutation =
      'mutation ArchiveAll { archiveAll { '
      'unread { info warning alert total } archive { info warning alert total } '
      '} }';

  /// Every document this client can send, keyed by the call that sends it.
  ///
  /// The contract test walks these and asserts each selected field against the
  /// committed SDL. A hand-maintained list of needles cannot do that: it only
  /// proves the fields somebody remembered to list are still there, which is
  /// how a `shares` selection of five fields nobody had written down shipped
  /// past a green test and would have taken the whole tab down on the first
  /// real instance.
  @visibleForTesting
  static Map<String, String> get graphQlDocuments => {
    'getInfo': _infoQuery,
    'getArray': _arrayQuery,
    'getDisk': _diskQuery,
    'getDockerContainers': _dockerQuery,
    'getMetrics': _metricsQuery,
    'getCapabilities': _capabilitiesQuery,
    'getVms': _vmsQuery,
    'getNotifications': _notificationsQuery,
    'getShares': _sharesQuery,
    'getServices': _servicesQuery,
    'getVars': _varsQuery,
    'archiveNotification': _archiveNotificationMutation,
    'archiveAll': _archiveAllMutation,
    for (final action in UnraidVmAction.values)
      'runVmAction(${action.name})': vmActionDocument(action),
    for (final action in UnraidDockerAction.values)
      'runContainerAction(${action.name})': containerActionDocument(action),
    for (final action in UnraidParityAction.values)
      'runParityAction(${action.name})': parityActionDocument(action),
  };

  Future<UnraidInfo> getInfo() async {
    final data = await _query(_infoQuery);
    return UnraidInfo.fromJson(
      (data['info'] as Map?)?.cast<String, dynamic>() ?? const {},
    );
  }

  Future<UnraidArray> getArray() async {
    final data = await _query(_arrayQuery);
    return UnraidArray.fromJson(
      (data['array'] as Map?)?.cast<String, dynamic>() ?? const {},
    );
  }

  /// Every container. Throws rather than answering an empty list when the
  /// server answered without them: `[]` is "no containers", and the readout
  /// would print `0/0` for a list nobody received.
  Future<List<UnraidDockerContainer>> getDockerContainers() async {
    final data = await _query(_dockerQuery);
    final list = (data['docker'] as Map?)?['containers'];
    if (list is! List) {
      throw const UnraidException(
        'Unraid answered without its containers',
        reason: ServiceFailureReason.invalidResponse,
      );
    }
    return list
        .whereType<Map>()
        .map((e) => UnraidDockerContainer.fromJson(e.cast<String, dynamic>()))
        .toList(growable: false);
  }

  /// CPU load and memory use, as the server reads them now.
  Future<UnraidMetrics> getMetrics() async {
    final data = await _query(_metricsQuery);
    return UnraidMetrics.fromJson(
      (data['metrics'] as Map?)?.cast<String, dynamic>() ?? const {},
    );
  }

  Future<UnraidCapabilities> getCapabilities() async {
    final data = await _query(_capabilitiesQuery);
    return UnraidCapabilities.fromJson(
      (data['me'] as Map?)?.cast<String, dynamic>() ?? const {},
    );
  }

  Future<List<UnraidVm>> getVms() async {
    final data = await _query(_vmsQuery);
    final vms = (data['vms'] as Map?)?.cast<String, dynamic>();
    final list = (vms?['domains'] as List?) ?? const [];
    return list
        .whereType<Map>()
        .map((e) => UnraidVm.fromJson(e.cast<String, dynamic>()))
        .toList(growable: false);
  }

  Future<UnraidNotifications> getNotifications({
    UnraidNotificationType type = UnraidNotificationType.unread,
    int offset = 0,
    int limit = unraidNotificationsLimit,
  }) async {
    final data = await _query(
      _notificationsQuery,
      variables: {
        'filter': {'type': type.graphQl, 'offset': offset, 'limit': limit},
      },
    );
    return UnraidNotifications.fromJson(
      (data['notifications'] as Map?)?.cast<String, dynamic>() ?? const {},
    );
  }

  Future<List<UnraidShare>> getShares() async {
    final data = await _query(_sharesQuery);
    final list = (data['shares'] as List?) ?? const [];
    return list
        .whereType<Map>()
        .map((e) => UnraidShare.fromJson(e.cast<String, dynamic>()))
        .toList(growable: false);
  }

  /// One physical disk, by the id its array slot carries.
  ///
  /// A reply without a `disk` object is [ServiceFailureReason.invalidResponse]:
  /// an empty drive would read as a slot with nothing behind it, which the
  /// server did not say.
  Future<UnraidPhysicalDisk> getDisk(String id) async {
    final data = await _query(_diskQuery, variables: {'id': id});
    final disk = (data['disk'] as Map?)?.cast<String, dynamic>();
    if (disk == null) {
      throw const UnraidException(
        'Unraid answered without the disk',
        reason: ServiceFailureReason.invalidResponse,
      );
    }
    return UnraidPhysicalDisk.fromJson(disk);
  }

  /// The services Unraid runs. Empty when it answered with none; `[]` here is
  /// a real census, unlike the container list, because a server with no
  /// services is a server saying it has none.
  Future<List<UnraidService>> getServices() async {
    final data = await _query(_servicesQuery);
    final list = (data['services'] as List?) ?? const [];
    return list
        .whereType<Map>()
        .map((e) => UnraidService.fromJson(e.cast<String, dynamic>()))
        .toList(growable: false);
  }

  /// The box's own settings (`vars`).
  Future<UnraidVars> getVars() async {
    final data = await _query(_varsQuery);
    return UnraidVars.fromJson(
      (data['vars'] as Map?)?.cast<String, dynamic>() ?? const {},
    );
  }

  /// Runs [action] on one VM. **False means the daemon ran the mutation and
  /// refused it**: already stopping, libvirt busy, a privilege the coarse
  /// capability check cannot see. Callers must report that; it never throws.
  Future<bool> runVmAction(String id, UnraidVmAction action) async {
    final data = await _query(vmActionDocument(action), variables: {'id': id});
    final vm = (data['vm'] as Map?)?.cast<String, dynamic>();
    return vm?[action.graphQl] == true;
  }

  Future<UnraidNotification> archiveNotification(String id) async {
    final data = await _query(
      _archiveNotificationMutation,
      variables: {'id': id},
    );
    return UnraidNotification.fromJson(
      (data['archiveNotification'] as Map?)?.cast<String, dynamic>() ??
          const {},
    );
  }

  /// Archives every notification there is, unread ones included.
  Future<void> archiveAllNotifications() async {
    await _query(_archiveAllMutation);
  }

  /// Starts or stops one container, and answers the row the server sent back.
  ///
  /// The mutation returns the container, so the caller redraws one row from
  /// this answer rather than reading the whole list again. A reply without the
  /// container is [ServiceFailureReason.invalidResponse]: the write may have
  /// landed, and an empty row would say it did not.
  Future<UnraidDockerContainer> runContainerAction(
    String id,
    UnraidDockerAction action,
  ) async {
    final data = await _query(
      containerActionDocument(action),
      variables: {'id': id},
    );
    final answer = (data['docker'] as Map?)?[action.graphQl];
    if (answer is! Map) {
      throw const UnraidException(
        'Unraid answered without the container',
        reason: ServiceFailureReason.invalidResponse,
      );
    }
    return UnraidDockerContainer.fromJson(answer.cast<String, dynamic>());
  }

  /// Runs one parity check mutation. [correct] applies to
  /// [UnraidParityAction.start] only: whether a block the check can rebuild is
  /// written back to parity. The answers are the schema's `JSON` scalar, which
  /// this client does not read: the check's state is read from `array` again.
  Future<void> runParityAction(
    UnraidParityAction action, {
    bool correct = false,
  }) async {
    await _query(
      parityActionDocument(action),
      variables: action == UnraidParityAction.start
          ? {'correct': correct}
          : null,
    );
  }

  /// Unraid release string.
  Future<String> version() async => (await getInfo()).version;

  /// Verifies the URL + key by fetching system info. Returns true on success.
  Future<bool> testConnection() async {
    await getInfo();
    return true;
  }

  void close({bool force = false}) => _dio.close(force: force);
}
