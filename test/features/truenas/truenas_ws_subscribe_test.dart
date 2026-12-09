import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/capability/permission_refusal.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';

import '../../test_helpers/real_network.dart';

/// A loopback middleware for the event subscriptions: it answers the calls the
/// client makes, hands out a uuid per `core.subscribe`, and pushes whatever
/// frames a test asks for. It never leaves the machine.
///
/// Plain `ws://` on 127.0.0.1, dialled through [_LoopbackClient], as in
/// `truenas_ws_client_test.dart`.
class _Middleware {
  _Middleware._(this._server);

  final HttpServer _server;
  final List<WebSocket> _sockets = [];
  final List<Map<String, dynamic>> calls = [];
  int upgrades = 0;
  int _uuids = 0;

  /// When set, every request is refused with 503, so a reconnect cannot
  /// upgrade.
  bool refuseUpgrades = false;

  /// Errors answered for a method, instead of a result.
  final Map<String, Object?> errorMethods = {};

  int get port => _server.port;
  String get url => 'https://127.0.0.1:$port';

  static Future<_Middleware> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final middleware = _Middleware._(server);
    unawaited(middleware._serve());
    return middleware;
  }

  Future<void> _serve() async {
    await for (final request in _server) {
      if (refuseUpgrades) {
        request.response.statusCode = HttpStatus.serviceUnavailable;
        await request.response.close();
        continue;
      }
      final socket = await WebSocketTransformer.upgrade(request);
      upgrades++;
      _sockets.add(socket);
      socket.listen(
        (dynamic frame) => _onFrame(socket, frame),
        onError: (Object _) {},
        cancelOnError: false,
      );
    }
  }

  void _onFrame(WebSocket socket, dynamic frame) {
    if (frame is! String) return;
    final message = jsonDecode(frame) as Map<String, dynamic>;
    calls.add(message);
    final method = message['method'] as String;
    final id = message['id'];
    if (errorMethods.containsKey(method)) {
      _reply(socket, {
        'jsonrpc': '2.0',
        'id': id,
        'error': errorMethods[method],
      });
      return;
    }
    final Object? result;
    if (method == 'auth.login_with_api_key') {
      result = true;
    } else if (method == 'core.subscribe') {
      result = 'uuid-${++_uuids}';
    } else {
      result = 'ok';
    }
    _reply(socket, {'jsonrpc': '2.0', 'id': id, 'result': result});
  }

  /// A reply to a socket the client may already have closed: a late one is
  /// dropped, as a real server's write to a gone peer is.
  void _reply(WebSocket socket, Map<String, Object?> frame) {
    if (socket.readyState != WebSocket.open) return;
    try {
      socket.add(jsonEncode(frame));
    } on StateError {
      // The peer closed between the check and the write.
    }
  }

  /// Every call of [method], in order.
  List<Map<String, dynamic>> callsTo(String method) =>
      calls.where((call) => call['method'] == method).toList();

  /// Sends [frame] to every open socket.
  void push(Map<String, Object?> frame) {
    for (final socket in _sockets) {
      _reply(socket, frame);
    }
  }

  void collectionUpdate(String collection, Map<String, Object?> fields) =>
      push({
        'jsonrpc': '2.0',
        'method': 'collection_update',
        'params': {'msg': 'added', 'collection': collection, 'fields': fields},
      });

  /// Closes every socket the server holds, as a restart or a dropped network
  /// does.
  Future<void> dropSockets() async {
    for (final socket in _sockets) {
      await socket.close().catchError((Object _) => null);
    }
    _sockets.clear();
  }

  Future<void> stop() async {
    await dropSockets();
    await _server.close(force: true);
  }
}

/// The real client over the loopback fixture: only the scheme is lowered.
class _LoopbackClient extends TrueNasWsClient {
  _LoopbackClient({
    required super.baseUrl,
    super.idleTimeout,
    super.subscriptionPingInterval,
  }) : super(apiKey: 'key');

  @override
  Future<WebSocket> dial(Uri endpoint, HttpClient client) {
    return super.dial(endpoint.replace(scheme: 'ws'), client);
  }
}

/// Waits, in small steps, until [condition] holds or the deadline passes.
Future<void> until(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 3));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('condition not met in time');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  useRealNetwork();

  late _Middleware server;

  setUp(() async => server = await _Middleware.start());
  tearDown(() async => server.stop());

  test('subscribe sends core.subscribe and routes its frames', () async {
    final client = _LoopbackClient(baseUrl: server.url);
    addTearDown(client.close);

    final frames = <Map<String, dynamic>>[];
    final sub = client.subscribe('zfs.pool.scan').listen(frames.add);
    addTearDown(sub.cancel);

    await until(() => server.callsTo('core.subscribe').isNotEmpty);
    expect(server.callsTo('core.subscribe').single['params'], [
      'zfs.pool.scan',
    ]);

    server.collectionUpdate('zfs.pool.scan', {'name': 'tank'});
    server.collectionUpdate('other.event', {'name': 'elsewhere'});
    await until(() => frames.isNotEmpty);
    expect(frames.single['msg'], 'added');
    expect(frames.single['collection'], 'zfs.pool.scan');
    expect(frames.single['fields'], {'name': 'tank'});
  });

  test(
    'an argument is sent as event:<json>, the string the server echoes',
    () async {
      final client = _LoopbackClient(baseUrl: server.url);
      addTearDown(client.close);

      final sub = client.subscribe('app.stats', {'interval': 5}).listen((_) {});
      addTearDown(sub.cancel);

      await until(() => server.callsTo('core.subscribe').isNotEmpty);
      expect(server.callsTo('core.subscribe').single['params'], [
        'app.stats:{"interval":5}',
      ]);
    },
  );

  test('two listeners of one string share one server subscription', () async {
    final client = _LoopbackClient(baseUrl: server.url);
    addTearDown(client.close);

    final first = <Map<String, dynamic>>[];
    final second = <Map<String, dynamic>>[];
    final a = client.subscribe('core.get_jobs').listen(first.add);
    final b = client.subscribe('core.get_jobs').listen(second.add);
    addTearDown(a.cancel);
    addTearDown(b.cancel);

    await until(() => server.callsTo('core.subscribe').isNotEmpty);
    server.collectionUpdate('core.get_jobs', {'id': 1});
    await until(() => first.isNotEmpty && second.isNotEmpty);
    expect(server.callsTo('core.subscribe'), hasLength(1));
  });

  test('cancelling the last listener unsubscribes its uuid', () async {
    final client = _LoopbackClient(baseUrl: server.url);
    addTearDown(client.close);

    final first = client.subscribe('zfs.pool.scan').listen((_) {});
    final second = client.subscribe('zfs.pool.scan').listen((_) {});
    await until(() => server.callsTo('core.subscribe').isNotEmpty);

    await first.cancel();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(
      server.callsTo('core.unsubscribe'),
      isEmpty,
      reason: 'a listener is still attached',
    );

    await second.cancel();
    await until(() => server.callsTo('core.unsubscribe').isNotEmpty);
    expect(server.callsTo('core.unsubscribe').single['params'], ['uuid-1']);
  });

  test('a clean notify_unsubscribed closes the stream', () async {
    final client = _LoopbackClient(baseUrl: server.url);
    addTearDown(client.close);

    final done = Completer<void>();
    final sub = client
        .subscribe('app.stats', {'interval': 5})
        .listen((_) {}, onDone: done.complete);
    addTearDown(sub.cancel);

    await until(() => server.callsTo('core.subscribe').isNotEmpty);
    server.push({
      'jsonrpc': '2.0',
      'method': 'notify_unsubscribed',
      'params': {'collection': 'app.stats:{"interval":5}', 'error': null},
    });
    await done.future.timeout(const Duration(seconds: 3));
  });

  test('a notify_unsubscribed with an error fails the stream', () async {
    final client = _LoopbackClient(baseUrl: server.url);
    addTearDown(client.close);

    final failure = Completer<Object>();
    final sub = client
        .subscribe('app.container_log_follow', {'container_id': 'x'})
        .listen(
          (_) {},
          onError: (Object e) => failure.complete(e),
          onDone: () {
            if (!failure.isCompleted) {
              failure.complete(StateError('closed without error'));
            }
          },
        );
    addTearDown(sub.cancel);

    await until(() => server.callsTo('core.subscribe').isNotEmpty);
    server.push({
      'jsonrpc': '2.0',
      'method': 'notify_unsubscribed',
      'params': {
        'collection': 'app.container_log_follow:{"container_id":"x"}',
        'error': {
          'error': 22,
          'errname': 'EINVAL',
          'reason': 'Container x not found',
          'trace': null,
        },
      },
    });
    final error = await failure.future.timeout(const Duration(seconds: 3));
    expect(error, isA<TrueNasException>());
    expect((error as TrueNasException).message, 'Container x not found');
  });

  test(
    'a refused subscribe is the stream error, a permission refusal',
    () async {
      server.errorMethods['core.subscribe'] = {
        'code': -32001,
        'message': 'Method call error',
        'data': {
          'error': 13,
          'errname': 'EACCES',
          'reason': '[EACCES] Not authorized',
        },
      };
      final client = _LoopbackClient(baseUrl: server.url);
      addTearDown(client.close);

      final failure = Completer<Object>();
      final sub = client
          .subscribe('reporting.realtime')
          .listen((_) {}, onError: (Object e) => failure.complete(e));
      addTearDown(sub.cancel);

      final error = await failure.future.timeout(const Duration(seconds: 3));
      expect(error, isA<TrueNasException>());
      expect((error as HasPermissionRefusal).isPermissionRefusal, isTrue);
    },
  );

  test(
    'a reconnect replays every live subscription on the new socket',
    () async {
      final client = _LoopbackClient(baseUrl: server.url);
      addTearDown(client.close);

      final frames = <Map<String, dynamic>>[];
      final sub = client.subscribe('zfs.pool.scan').listen(frames.add);
      addTearDown(sub.cancel);
      await until(() => server.callsTo('core.subscribe').isNotEmpty);
      // The first bind is no replay: no marker before any frame.
      server.collectionUpdate('zfs.pool.scan', {'name': 'first'});
      await until(() => frames.isNotEmpty);
      expect(frames, hasLength(1));
      expect(frames.single['msg'], 'added');

      await server.dropSockets();
      await until(() => server.callsTo('core.subscribe').length == 2);
      expect(server.upgrades, 2);

      server.collectionUpdate('zfs.pool.scan', {'name': 'after'});
      await until(() => frames.length == 3);
      // The rebind marker comes before any frame of the replayed subscription.
      expect(frames[1], {'msg': 'resubscribed'});
      expect(frames[2]['fields'], {'name': 'after'});
    },
  );

  test('a failed reconnect errors every live stream and closes it', () async {
    final client = _LoopbackClient(baseUrl: server.url);
    addTearDown(client.close);

    final failure = Completer<Object>();
    final sub = client
        .subscribe('zfs.pool.scan')
        .listen((_) {}, onError: (Object e) => failure.complete(e));
    addTearDown(sub.cancel);
    await until(() => server.callsTo('core.subscribe').isNotEmpty);

    server.refuseUpgrades = true;
    await server.dropSockets();

    final error = await failure.future.timeout(const Duration(seconds: 5));
    expect(error, isA<TrueNasException>());
  });

  test('a live subscription holds the socket past the idle close', () async {
    final client = _LoopbackClient(
      baseUrl: server.url,
      idleTimeout: const Duration(milliseconds: 100),
    );
    addTearDown(client.close);

    final frames = <Map<String, dynamic>>[];
    final sub = client.subscribe('zfs.pool.scan').listen(frames.add);
    addTearDown(sub.cancel);
    await until(() => server.callsTo('core.subscribe').isNotEmpty);

    await Future<void>.delayed(const Duration(milliseconds: 350));
    expect(server.upgrades, 1, reason: 'the idle close ran under a stream');
    server.collectionUpdate('zfs.pool.scan', {'name': 'still here'});
    await until(() => frames.isNotEmpty);
  });

  test('the ping runs only while a subscription is live', () async {
    final client = _LoopbackClient(
      baseUrl: server.url,
      subscriptionPingInterval: const Duration(milliseconds: 30),
    );
    addTearDown(client.close);

    final sub = client.subscribe('zfs.pool.scan').listen((_) {});
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(server.callsTo('core.ping'), isNotEmpty);

    await sub.cancel();
    await Future<void>.delayed(const Duration(milliseconds: 60));
    final pings = server.callsTo('core.ping').length;
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(server.callsTo('core.ping').length, pings);
  });

  test('id-less frames that are not subscription frames are ignored', () async {
    final client = _LoopbackClient(baseUrl: server.url);
    addTearDown(client.close);

    final frames = <Map<String, dynamic>>[];
    final sub = client.subscribe('zfs.pool.scan').listen(frames.add);
    addTearDown(sub.cancel);
    await until(() => server.callsTo('core.subscribe').isNotEmpty);

    server.push({'jsonrpc': '2.0', 'method': 'something_else', 'params': {}});
    server.push({'jsonrpc': '2.0', 'method': 'collection_update'});
    server.push({'jsonrpc': '2.0', 'method': 'collection_update', 'params': 3});
    server.collectionUpdate('zfs.pool.scan', {'name': 'real'});
    await until(() => frames.isNotEmpty);
    expect(frames, hasLength(1));
    expect(frames.single['fields'], {'name': 'real'});
  });
}
