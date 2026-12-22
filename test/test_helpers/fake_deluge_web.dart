import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'package:cupola/core/network/redirect_guard.dart';

/// One answer to one call: what Deluge put in `result`, or the error it put
/// beside it. The HTTP status is always 200, as Deluge's is.
class DelugeReply {
  const DelugeReply(this.result) : error = null;

  const DelugeReply.error(String message, {int code = 3})
    : result = null,
      error = (message: message, code: code);

  final Object? result;
  final ({String message, int code})? error;
}

/// One recorded call.
class DelugeCall {
  const DelugeCall(this.method, this.params, this.uri, this.headers);

  final String method;
  final List<Object?> params;
  final Uri uri;
  final Map<String, dynamic> headers;

  @override
  String toString() => '$method $params';
}

/// Deluge's Web UI behind a Dio, offline: it signs in, keeps a session and
/// answers by **method**, because a client that signs in, proves the daemon is
/// there and only then asks its question makes a queue of canned replies a test
/// of the order instead of the outcome.
///
/// Everything a call needs before the one under test is answered as a healthy
/// 2.2.0 does; [on] answers the rest.
class FakeDelugeWeb implements HttpClientAdapter {
  FakeDelugeWeb({this.password = 'hunter2'});

  /// The password it accepts.
  String password;

  /// Whether the Web UI has a daemon behind it. While it has none, a `core.*`
  /// call answers "Unknown method", as the real one does.
  bool connected = true;

  /// The daemons on the Web UI's list.
  List<List<Object?>> hosts = [
    ['host-1', '127.0.0.1', 58846, 'localclient'],
  ];

  /// Whether `web.connect` works.
  bool connects = true;

  /// Whether the server remembers a session. `false` is a proxy that eats the
  /// cookies.
  bool keepsSessions = true;

  final _sessions = <String>{};
  int _minted = 0;

  final _answers = <String, List<Object? Function(DelugeCall call)>>{};

  /// Every call, in order, the sign-ins included.
  final calls = <DelugeCall>[];

  List<String> get methods => [for (final call in calls) call.method];

  /// The calls made to [method].
  List<DelugeCall> to(String method) => [
    for (final call in calls)
      if (call.method == method) call,
  ];

  /// Answers [method] with [answer]: a [DelugeReply], or the bare result.
  /// Several answers to one method are given in turn, the last one for good.
  void on(String method, Object? answer) => reply(method, (_) => answer);

  /// Answers [method] with whatever [answer] makes of the call.
  void reply(String method, Object? Function(DelugeCall call) answer) =>
      _answers.putIfAbsent(method, () => []).add(answer);

  /// Answers [method] with [answer] from now on, whatever it was given before.
  void replace(String method, Object? answer) {
    _answers.remove(method);
    on(method, answer);
  }

  /// Forgets every session, as a restart of `deluge-web` does.
  void restart() => _sessions.clear();

  /// A Dio shaped like the one the client builds for itself, over this server.
  Dio dio({String base = 'https://nas.local:8112'}) => Dio(
    BaseOptions(
      baseUrl: base,
      followRedirects: false,
      validateStatus: allowRedirectStatus,
    ),
  )..httpClientAdapter = this;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final chunks = await requestStream?.toList() ?? const [];
    final body =
        jsonDecode(utf8.decode([for (final chunk in chunks) ...chunk]))
            as Map<String, dynamic>;
    final call = DelugeCall(
      '${body['method']}',
      (body['params'] as List).cast<Object?>(),
      options.uri,
      Map.of(options.headers),
    );
    calls.add(call);

    final cookies = <String>[];
    final reply = _answer(call, cookies);
    return ResponseBody.fromString(
      jsonEncode({
        'result': reply.result,
        'error': switch (reply.error) {
          (:final message, :final code) => {'message': message, 'code': code},
          null => null,
        },
        'id': body['id'],
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
        if (cookies.isNotEmpty) 'set-cookie': cookies,
      },
    );
  }

  DelugeReply _answer(DelugeCall call, List<String> cookies) {
    if (_answers[call.method] case final scripted?) {
      final make = scripted.length > 1 ? scripted.removeAt(0) : scripted.single;
      final answer = make(call);
      return answer is DelugeReply ? answer : DelugeReply(answer);
    }
    if (call.method == 'auth.login') {
      if (call.params.single != password) return const DelugeReply(false);
      final session = 'session-${++_minted}';
      if (keepsSessions) _sessions.add(session);
      cookies.add(
        '_session_id=$session; Expires=Thu, 01 Jan 1970 00:00:00 GMT; Path=/',
      );
      return const DelugeReply(true);
    }
    final cookie = '${call.headers['Cookie'] ?? ''}';
    if (!_sessions.contains(cookie.replaceFirst('_session_id=', ''))) {
      return const DelugeReply.error('Not authenticated', code: 1);
    }
    switch (call.method) {
      case 'web.connected':
        return DelugeReply(connected);
      case 'web.get_hosts':
        return DelugeReply(hosts);
      case 'web.connect':
        connected = connects;
        return DelugeReply(connects ? const <Object?>[] : null);
      case 'daemon.get_version':
        return const DelugeReply('2.2.0');
      case 'web.update_ui':
        return DelugeReply({
          'connected': connected,
          'torrents': connected ? const <String, Object?>{} : null,
          'filters': null,
          'stats': const <String, Object?>{},
        });
    }
    if (!connected && call.method.startsWith('core.')) {
      return const DelugeReply.error('Unknown method', code: 2);
    }
    return const DelugeReply(null);
  }
}

/// A recorded answer of a Deluge 2.2.0, under `test/fixtures/deluge/`.
Object? delugeFixture(String name) =>
    (jsonDecode(File('test/fixtures/deluge/$name.json').readAsStringSync())
        as Map<String, dynamic>)['result'];
