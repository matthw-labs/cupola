import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart' show TextEditingController;
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/network/cert_trust.dart';
import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/core/network/home_names.dart';
import 'package:cupola/core/network/observed_transport.dart';
import 'package:cupola/core/utils/url_utils.dart';

import '../../test_helpers/home_names.dart';
import '../../test_helpers/real_network.dart';

const _url = 'http://radarr.example.com:7878';
const _name = 'radarr.example.com';

/// Names on a real domain that lead to the home network (issue 22): what
/// lets an address field take them over `http://`, and what keeps the key at
/// home once it has.
void main() {
  group('a name is asked about only when it does not say where it leads', () {
    for (final (url, asks) in const [
      (_url, true),
      ('HTTP://Radarr.Example.com', true),
      ('https://radarr.example.com', false),
      ('radarr.example.com', false),
      ('http://nas.local', false),
      ('http://nas', false),
      ('http://192.168.1.10:7878', false),
      ('http://203.0.113.7', false),
      ('http://nas.tail1234.ts.net', false),
      ('http://', false),
      ('', false),
    ]) {
      test('"$url" ${asks ? 'is' : 'is not'}', () {
        expect(HomeNames.needsLook(url), asks);
      });
    }
  });

  group('http:// waits for the answer', () {
    Future<bool> taken(List<String>? addresses) async {
      answerNames({_name: ?addresses});
      expect(UrlUtils.cleartextWarning(_url), isNotNull, reason: 'before');
      await HomeNames.look(_url);
      return UrlUtils.cleartextWarning(_url) == null;
    }

    test('an address at home takes it', () async {
      expect(await taken(['192.168.1.10']), isTrue);
    });
    test('so does a tailnet one, which is encrypted', () async {
      expect(await taken(['100.101.102.103']), isTrue);
    });
    test('an address on the internet does not', () async {
      expect(await taken(['203.0.113.7']), isFalse);
    });
    test('one of each does not: a connection could go to either', () async {
      expect(await taken(['192.168.1.10', '203.0.113.7']), isFalse);
    });
    test('nor does a name that does not resolve', () async {
      expect(await taken(null), isFalse);
      expect(await taken([]), isFalse);
    });

    test('the answer is what DNS last said', () async {
      answerNames({
        _name: ['192.168.1.10'],
      });
      await HomeNames.look(_url);
      HomeNames.lookup = (_) async => [InternetAddress('203.0.113.7')];
      await HomeNames.look(_url);
      expect(UrlUtils.cleartextWarning(_url), isNotNull);
    });

    test(
      'a change is told once, and the case of the name is nothing',
      () async {
        answerNames({
          _name: ['192.168.1.10'],
        });
        var told = 0;
        void count() => told++;
        HomeNames.changes.addListener(count);
        addTearDown(() => HomeNames.changes.removeListener(count));
        await HomeNames.look(_url);
        await HomeNames.look('http://RADARR.example.com');
        expect(told, 1);
        expect(UrlUtils.cleartextWarning('http://Radarr.Example.COM'), isNull);
      },
    );
  });

  group('what is held', () {
    test('is what is added with a name that leads home', () async {
      answerNames({
        _name: ['192.168.1.10'],
      });
      await HomeNames.look(_url);
      await HomeNames.look('http://sonarr.example.com');
      expect(
        HomeNames.namesToHold(
          addresses: [_url, 'http://sonarr.example.com'],
          added: [_url, 'http://sonarr.example.com'],
        ),
        {_name},
      );
      // Saved before, over http and to anywhere: it goes on as it did.
      expect(HomeNames.namesToHold(addresses: [_url], added: []), isEmpty);
    });

    test('stays while an address uses it, and is taken away from home', () {
      answerNames();
      HomeNames.hold([_name]);
      expect(UrlUtils.cleartextWarning(_url), isNull);
      expect(HomeNames.namesToHold(addresses: ['$_url/x'], added: []), {_name});
      expect(HomeNames.namesToHold(addresses: [], added: []), isEmpty);
    });

    test('is guarded over http alone', () {
      answerNames();
      HomeNames.hold([_name]);
      expect(HomeNames.isGuarded(Uri.parse(_url)), isTrue);
      expect(HomeNames.isGuarded(Uri.parse('https://$_name')), isFalse);
      expect(HomeNames.isGuarded(Uri.parse('http://art.example.com')), isFalse);
    });
  });

  group('a connection to a held name', () {
    useRealNetwork();

    /// Asks [_url] with `X-Api-Key`, over a socket that [connect] opens.
    Future<Response<dynamic>> ask(
      Future<ConnectionTask<Socket>> Function() connect,
    ) => IOOverrides.runZoned(
      () async {
        final dio = Dio(BaseOptions(baseUrl: _url))
          ..httpClientAdapter = ObservedIOHttpClientAdapter(
            createHttpClient: buildPinnedHttpClient,
          );
        try {
          return await dio.get<dynamic>(
            '/api',
            options: Options(headers: {'X-Api-Key': 'sentinel-key'}),
          );
        } finally {
          dio.close(force: true);
        }
      },
      socketStartConnect:
          (host, port, {Object? sourceAddress, int sourcePort = 0}) {
            expect((host, port), (_name, 7878));
            return connect();
          },
    );

    test('goes through when it lands at home', () async {
      answerNames();
      HomeNames.hold([_name]);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) {
        request.response
          ..write(request.headers.value('X-Api-Key'))
          ..close();
      });
      final port = server.port;
      final answer = await ask(
        // Out of the zone whose sockets this answers for.
        () => Zone.root.run(
          () => Socket.startConnect(InternetAddress.loopbackIPv4, port),
        ),
      );
      expect(answer.data, 'sentinel-key');
    });

    test('is closed with nothing sent when it lands outside, and reads as an '
        'address that works only at home', () async {
      answerNames();
      HomeNames.hold([_name]);
      final socket = _Outside();
      final failure = await ask(
        () async => ConnectionTask.fromSocket(Future.value(socket), () {}),
      ).then<Object?>((_) => null, onError: (Object e) => e);

      expect(socket.sent, isEmpty);
      expect(socket.destroyed, isTrue);
      expect((failure! as DioException).type, DioExceptionType.connectionError);
      expect(
        classifyConnectionFailure(failure),
        ServiceFailureReason.onlyAtHome,
      );
    });

    test('a name that is not held goes where it goes', () async {
      answerNames();
      final socket = _Outside();
      await ask(
        () async => ConnectionTask.fromSocket(Future.value(socket), () {}),
      ).then<Object?>((_) => null, onError: (Object e) => e);
      expect(socket.sent, isNotEmpty);
    });

    test('behind a proxy the name itself is looked up', () async {
      answerNames({
        _name: ['203.0.113.7'],
      });
      HomeNames.hold([_name]);
      await expectLater(
        openHttpConnection(Uri.parse(_url), 'proxy.lan', 3128),
        throwsA(isA<NameLedOutside>()),
      );
    });
  });

  group('names being typed', () {
    testWidgets('are asked about when the typing pauses', (tester) async {
      final asked = <String>[];
      HomeNames.reset(
        lookup: (host) async {
          asked.add(host);
          return [InternetAddress('192.168.1.10')];
        },
      );
      addTearDown(HomeNames.reset);
      final field = TextEditingController(text: 'http://nas.example.com');
      final typed = HomeNamesTyped([field]);
      addTearDown(() {
        typed.dispose();
        field.dispose();
      });
      await tester.pump();
      expect(asked, ['nas.example.com'], reason: 'what it opens with, at once');

      field.text = 'http://radarr.example.co';
      await tester.pump(const Duration(milliseconds: 100));
      field.text = _url;
      await tester.pump(const Duration(milliseconds: 399));
      expect(asked, hasLength(1));
      await tester.pump(const Duration(milliseconds: 1));
      expect(asked, ['nas.example.com', _name]);
      expect(UrlUtils.cleartextWarning(_url), isNull);

      field.text = 'http://nas.local';
      expect(typed.needsLook, isFalse);
      await tester.pump(const Duration(seconds: 1));
      expect(asked, hasLength(2));
    });
  });
}

/// A socket that landed on the internet, and keeps what is written to it.
class _Outside extends Stream<Uint8List> implements Socket {
  final sent = <int>[];
  bool destroyed = false;
  final _done = Completer<void>();
  final _incoming = StreamController<Uint8List>();

  @override
  InternetAddress get remoteAddress => InternetAddress('203.0.113.7');
  @override
  int get remotePort => 7878;
  @override
  InternetAddress get address => InternetAddress('192.168.1.2');
  @override
  int get port => 50000;
  @override
  bool setOption(SocketOption option, bool enabled) => true;
  @override
  void add(List<int> data) {
    sent.addAll(data);
    // What it says is all a test asks of it: nobody answers.
    scheduleMicrotask(destroy);
  }

  @override
  Future<void> addStream(Stream<List<int>> stream) async {
    await stream.forEach(add);
    destroy();
  }

  @override
  Future<void> flush() async {}
  @override
  Future<void> close() async => destroy();
  @override
  Future<void> get done => _done.future;
  @override
  void destroy() {
    destroyed = true;
    if (!_done.isCompleted) _done.complete();
    unawaited(_incoming.close());
  }

  @override
  StreamSubscription<Uint8List> listen(
    void Function(Uint8List event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _incoming.stream.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
