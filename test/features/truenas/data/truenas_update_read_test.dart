import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/truenas/data/system_api.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/domain/truenas_update.dart';

import '../../../test_helpers/fixtures.dart';

/// Answers each method from a fixture: a map with an `error` key is refused
/// the way the socket refuses it, anything else is the result. A method with
/// no answer is recorded and throws, as a dead socket would.
class _Nas extends TrueNasWsClient {
  _Nas(this.answers) : super(baseUrl: 'https://truenas.test', apiKey: 'k');

  final Map<String, Object?> answers;
  final List<String> calls = [];

  @override
  Future<dynamic> call(
    String method, [
    List<dynamic> params = const [],
    Duration? timeout,
  ]) async {
    calls.add(method);
    if (!answers.containsKey(method)) throw StateError('no answer: $method');
    final answer = answers[method];
    // An RPC error envelope (an `error` with a message) is refused the way
    // the socket refuses it. A payload whose own `error` field is data, as
    // `update.status`'s EREBOOTREQUIRED is, is returned as it came.
    final error = answer is Map ? answer['error'] : null;
    if (error is Map && error['message'] != null) {
      throw trueNasRpcError(error, method: method);
    }
    return answer;
  }
}

Map<String, dynamic> _fixture(String name) =>
    jsonFixtureMap('truenas/$name.json');

void main() {
  group('reading the update state, version-proof', () {
    test(
      '25.10 answers update.status and never asks the 25.04 method',
      () async {
        final nas = _Nas({
          'update.status': _fixture('update_status_available'),
        });
        final state = await TrueNasSystemApi(nas).getUpdateState();

        expect(
          state,
          isA<TrueNasUpdateAvailable>().having(
            (s) => s.version,
            'version',
            '25.10.1',
          ),
        );
        expect(nas.calls, ['update.status']);
      },
    );

    test(
      '25.04 refuses update.status as unknown, then reads check_available',
      () async {
        final nas = _Nas({
          'update.status': _fixture('update_status_unknown_method'),
          'update.check_available': _fixture('update_check_25_04_available'),
        });
        final state = await TrueNasSystemApi(nas).getUpdateState();

        expect(
          state,
          isA<TrueNasUpdateAvailable>().having(
            (s) => s.version,
            'version',
            '25.04.2.6',
          ),
        );
        expect(nas.calls, ['update.status', 'update.check_available']);
      },
    );

    test('the bare JSON-RPC "method not found" also falls back', () async {
      final nas = _Nas({
        'update.status': _fixture('update_status_method_not_found'),
        'update.check_available': _fixture('update_check_25_04_unavailable'),
      });
      final state = await TrueNasSystemApi(nas).getUpdateState();

      expect(state, isA<TrueNasUpToDate>());
      expect(nas.calls, ['update.status', 'update.check_available']);
    });

    test(
      'a restart state survives a failed last install job read, with no version',
      () async {
        final nas = _Nas({
          'update.status': _fixture('update_status_restart_required'),
          // No core.get_jobs answer: the fake throws, as a timeout would.
        });
        final state = await TrueNasSystemApi(nas).getUpdateState();

        expect(
          state,
          isA<TrueNasUpdateRestartNeeded>().having(
            (s) => s.version,
            'version',
            isNull,
          ),
        );
        expect(nas.calls, ['update.status', 'core.get_jobs']);
      },
    );

    test(
      'a real refusal of update.status is a failure, never a fallback',
      () async {
        final nas = _Nas({
          'update.status': _fixture('rpc_error_eacces'),
          'update.check_available': _fixture('update_check_25_04_available'),
        });

        await expectLater(
          TrueNasSystemApi(nas).getUpdateState(),
          throwsA(
            isA<TrueNasRpcException>().having(
              (e) => e.isPermissionRefusal,
              'a role refusal',
              isTrue,
            ),
          ),
        );
        expect(nas.calls, ['update.status'], reason: 'no 25.04 read was made');
      },
    );

    test(
      'a dropped socket on update.status is a failure, never a fallback',
      () async {
        final nas = _Nas({});

        await expectLater(
          TrueNasSystemApi(nas).getUpdateState(),
          throwsA(isA<StateError>()),
        );
        expect(nas.calls, ['update.status']);
      },
    );
  });

  group('the RPC envelope marks an unknown method', () {
    TrueNasRpcException rpc(Object? error) =>
        trueNasRpcError(error, method: 'update.status');

    test('the middleware ENOMETHOD', () {
      expect(
        rpc(_fixture('update_status_unknown_method')['error']).unknownMethod,
        isTrue,
      );
    });

    test('the JSON-RPC -32601 with no data', () {
      expect(
        rpc(_fixture('update_status_method_not_found')['error']).unknownMethod,
        isTrue,
      );
    });

    test('a refusal, an expired session and a plain failure are not', () {
      expect(rpc(_fixture('rpc_error_eacces')['error']).unknownMethod, isFalse);
      expect(
        rpc({
          'code': -32001,
          'message': 'Method call error',
          'data': {'errname': 'EINVAL', 'reason': '[EINVAL] Bad value'},
        }).unknownMethod,
        isFalse,
      );
    });
  });
}
