import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/proxmox/data/pve_client.dart';
import 'package:cupola/features/proxmox/data/pve_failures.dart';
import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/domain/pve_access.dart';

import '../../test_helpers/scripted_http_adapter.dart';

const _upid = 'UPID:pve:0000C530:0001D3E1:6765A1B2:qmstart:100:cupola@pve!app:';

const _version = {
  'version': '9.3.1',
  'release': '9.3',
  'repoid': '4cbab754a7da645d',
};

/// The client over a stubbed transport: what it sends, what it refuses to
/// send, and what it makes of Proxmox's refusals.
void main() {
  late ScriptedHttpAdapter wire;

  PveClient client(
    List<ScriptedReply> replies, {
    PveControl control = PveControl.full,
    String url = 'https://pve.home.arpa:8006',
  }) {
    wire = ScriptedHttpAdapter(replies);
    final pve = PveClient(
      baseUrl: url,
      tokenId: ' cupola@pve!app ',
      secret: ' s3cret ',
      control: control,
      followEvery: Duration.zero,
    );
    // Its own transport, with the last step stubbed.
    pve.dio.httpClientAdapter = wire;
    addTearDown(pve.close);
    return pve;
  }

  ScriptedReply data(Object? body) => ScriptedReply(body: {'data': body});

  group('what it sends', () {
    test('a read, signed with the token and nothing else', () async {
      final answer = await client([data(_version)]).getVersion();
      expect(answer, '9.3.1');
      expect(
        wire.lastRequest.uri.toString(),
        'https://pve.home.arpa:8006/api2/json/version',
      );
      expect(
        wire.lastRequest.headers['Authorization'],
        'PVEAPIToken=cupola@pve!app=s3cret',
      );
    });

    test('an address copied out of the web page, without its page', () async {
      await client([
        data(_version),
      ], url: 'https://pve:8006/#v1:0:18:4:::::::').getVersion();
      expect(
        wire.lastRequest.uri.toString(),
        'https://pve:8006/api2/json/version',
      );
    });

    test('a file, with the headers Proxmox looks for', () async {
      // It matches the header's name letter by letter, and to Dio's own
      // `content-disposition` it answered 500, `upload failed`.
      final sent = <int>[];
      final pve = client([data(null)]);
      pve.dio.httpClientAdapter = _Body(wire, sent);
      await pve.upload(
        node: 'pve',
        storage: 'local',
        content: 'iso',
        fileName: 'a.iso',
        length: 4,
        open: () => Stream.value(utf8.encode('disc')),
      );
      final body = utf8.decode(sent);
      const disposition = 'Content-Disposition: form-data; name=';
      expect(body, contains('$disposition"content"\r\n'));
      expect(body, contains('$disposition"filename"; filename="a.iso"\r\n'));
      expect(
        body.indexOf('"content"'),
        lessThan(body.indexOf('"filename"')),
        reason: 'the file goes last',
      );
    });

    test('a write as a web form, a list by naming it again', () async {
      await client([data(null)]).post('/nodes/pve/qemu/100/agent/exec', {
        'command': ['echo', 'a=b & c'],
        'force': true,
        'left-out': null,
      });
      expect(wire.lastRequest.body, 'command=echo&command=a%3Db+%26+c&force=1');
      expect(
        wire.lastRequest.headers['content-type'],
        startsWith('application/x-www-form-urlencoded'),
      );
    });

    test('a delete with its parameters in the address', () async {
      await client([
        data(null),
      ]).delete('/nodes/pve/qemu/100', {'purge': true, 'skiplock': null});
      expect(wire.lastRequest.method, 'DELETE');
      expect(wire.lastRequest.uri.queryParameters, {'purge': '1'});
    });
  });

  group('what it holds back', () {
    test('everything, over http://', () async {
      final far = client([data(null)], url: 'http://pve:8006');
      await expectLater(far.getVersion(), throwsA(isA<PveInsecureTransport>()));
      await expectLater(
        far.openConsole('/nodes/pve/vncwebsocket', port: 1, ticket: 't'),
        throwsA(isA<PveInsecureTransport>()),
      );
      expect(wire.callCount, 0);
    });

    test('every write, while it only looks', () async {
      final looking = client([data(null)], control: PveControl.look);
      for (final send in [
        () => looking.post('/nodes/pve/qemu/100/status/start'),
        () => looking.put('/cluster/options', {'console': 'html5'}),
        () => looking.delete('/nodes/pve/qemu/100'),
        () => looking.upload(
          node: 'pve',
          storage: 'local',
          content: 'iso',
          fileName: 'a.iso',
          length: 1,
          open: () => Stream.value([0]),
        ),
      ]) {
        await expectLater(send(), throwsA(isA<PveHeldBack>()));
      }
      expect(wire.callCount, 0);
    });

    test('a file out of a guest and a console, short of full control, though '
        'both are reads', () async {
      final everyday = client([data(null)], control: PveControl.operate);
      for (final ask in <Future<Object?> Function()>[
        () => everyday.read('/nodes/pve/qemu/100/agent/file-read'),
        () => everyday.open('/nodes/pve/storage/pbs/file-restore/download'),
        () => everyday.openConsole(
          '/nodes/pve/vncwebsocket',
          port: 1,
          ticket: 't',
        ),
        () => everyday.post('/nodes/pve/termproxy'),
      ]) {
        await expectLater(ask(), throwsA(isA<PveHeldBack>()));
      }
      expect(wire.callCount, 0);
    });

    test('a backup that would delete the older ones, at everyday commands', () {
      final everyday = client([data(_upid)], control: PveControl.operate);
      expect(
        everyday.post('/nodes/pve/vzdump', {'vmid': 100}),
        throwsA(isA<PveHeldBack>()),
      );
      expect(
        everyday.post('/nodes/pve/vzdump', {
          'vmid': 100,
          'remove': 0,
          'prune-backups': 'keep-last=1',
        }),
        throwsA(isA<PveHeldBack>()),
      );
      expect(
        everyday.post('/nodes/pve/vzdump', {'vmid': 100, 'remove': 0}),
        completion(_upid),
      );
    });
  });

  test('a console that will not open never gives its ticket away', () async {
    for (final failure in [
      (Uri address) => WebSocketException('$address was not upgraded'),
      (Uri address) => HttpException('Connection closed', uri: address),
    ]) {
      final pve = _Unanswered(failure);
      addTearDown(pve.close);
      await expectLater(
        pve.openConsole('/nodes/pve/vncwebsocket', port: 1, ticket: 'PVEVNC:x'),
        throwsA(
          isA<PveConsoleRefused>().having(
            (error) => '$error ${error.failureDetail}',
            'words',
            isNot(contains('PVEVNC')),
          ),
        ),
      );
    }
  });

  group('what it makes of an answer', () {
    Future<Object> refusal(ScriptedReply reply) async {
      try {
        await client([reply]).read('/nodes/pve2/status');
      } catch (error) {
        return error;
      }
      fail('nothing was refused');
    }

    test('a missing privilege is named, with where to give it', () async {
      final error =
          await refusal(
                const ScriptedReply(
                  statusCode: 403,
                  body: {
                    'data': null,
                    'message':
                        'Permission check failed (/nodes/pve, Sys.PowerMgmt)\n',
                  },
                ),
              )
              as PveRefused;
      expect(error.missing, PveNeed.on('/nodes/pve', 'Sys.PowerMgmt'));
      expect(error.isPermissionRefusal, isTrue);
      expect(
        error.failureDetail,
        'This token needs Sys.PowerMgmt on /nodes/pve. Add it in Proxmox '
        'under Datacenter, Permissions.',
      );
    });

    test('a wrong parameter keeps its name', () async {
      final error =
          await refusal(
                const ScriptedReply(
                  statusCode: 400,
                  body: {
                    'data': null,
                    'message': 'Parameter verification failed.\n',
                    'errors': {'vmid': 'invalid format\n'},
                  },
                ),
              )
              as PveRefused;
      expect(error.fields, {'vmid': 'invalid format'});
      expect(error.failureDetail, 'vmid: invalid format');
    });

    test('a node the cluster could not ask is that node\'s silence', () async {
      final error = await refusal(
        const ScriptedReply(statusCode: 595, body: {'data': null}),
      );
      expect(error, isA<PveNodeUnanswered>());
      expect('$error', 'PveNodeUnanswered(pve2)');
    });

    test('a page of something else is not put in Proxmox\'s mouth', () async {
      final error = await refusal(
        const ScriptedReply(statusCode: 502, body: '<html>Bad gateway</html>'),
      );
      expect(error, isA<DioException>());
    });

    test('a part that was never installed is no fault', () {
      String? of(String message) =>
          pveAbsence(PveRefused(status: 500, message: message));
      expect(
        of('binary not installed: /usr/bin/ceph-mon'),
        'Ceph is not set up here.',
      );
      expect(
        of('zfsutils-linux not installed'),
        'ZFS is not installed on this node.',
      );
      expect(of('unable to read tail'), isNull);
      expect(pveAbsence(Exception('ceph not installed')), isNull);
    });
  });

  group('tasks', () {
    ScriptedReply status(String state, [String? exit]) => data({
      'upid': _upid,
      'node': 'pve',
      'type': 'qmstart',
      'id': '100',
      'user': 'cupola@pve',
      'tokenid': 'app',
      'status': state,
      'exitstatus': ?exit,
    });

    test('a command is done when its task is', () async {
      final pve = client([
        data(_upid),
        status('running'),
        status('stopped', 'OK'),
      ]);
      await pve.carryOut(() => pve.post('/nodes/pve/qemu/100/status/start'));
      expect(wire.callCount, 3);
      expect(
        wire.lastRequest.uri.path,
        '/api2/json/nodes/pve/tasks/${Uri.encodeComponent(_upid)}/status',
      );
    });

    test('a task that ends badly is a failure, though the command was '
        'answered 200', () async {
      final pve = client([
        data(_upid),
        status('stopped', 'KVM virtualisation configured, but not available'),
      ]);
      await expectLater(
        pve.carryOut(() => pve.post('/nodes/pve/qemu/100/status/start')),
        throwsA(
          isA<PveTaskFailed>().having(
            (failed) => failed.failureDetail,
            'the sentence',
            'KVM virtualisation configured, but not available',
          ),
        ),
      );
    });

    test('a client that closed stops following', () async {
      final pve = client([status('running')]);
      final following = pve.follow(PveTask.fromUpid(_upid)!);
      final closed = expectLater(following, throwsA(isA<PveClientClosed>()));
      pve.close();
      await closed;
    });

    test('a token that may not read tasks still gets its guests', () async {
      final reading = await client([
        data([
          {
            'type': 'qemu',
            'vmid': 100,
            'node': 'pve',
            'name': 'home-assistant',
            'status': 'running',
          },
        ]),
        const ScriptedReply(
          statusCode: 403,
          body: {'data': null, 'message': 'Permission check failed'},
        ),
      ]).getReading();
      expect(reading.guests.single.name, 'home-assistant');
      expect(reading.tasks, isEmpty);
      expect(reading.quorate, isNull);
    });
  });
}

/// A Proxmox whose consoles hang up in the middle of the upgrade.
class _Unanswered extends PveClient {
  _Unanswered(this.failure)
    : super(
        baseUrl: 'https://pve.home.arpa:8006',
        tokenId: 'cupola@pve!app',
        secret: 's3cret',
        control: PveControl.full,
      );

  final Exception Function(Uri address) failure;

  @override
  Future<WebSocket> dial(Uri address, HttpClient client) =>
      throw failure(address);
}

/// Keeps the bytes of a request, and lets [_next] answer it.
class _Body implements HttpClientAdapter {
  _Body(this._next, this._sent);

  final HttpClientAdapter _next;
  final List<int> _sent;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    await for (final part in requestStream ?? const Stream<Uint8List>.empty()) {
      _sent.addAll(part);
    }
    return _next.fetch(options, null, cancelFuture);
  }

  @override
  void close({bool force = false}) => _next.close(force: force);
}
