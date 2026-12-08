import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/truenas/data/apps_api.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';

/// Answers the reads the app page makes, and records every call's params.
class _Nas extends TrueNasWsClient {
  _Nas({this.answers = const {}})
    : super(baseUrl: 'https://nas.local', apiKey: 'key');

  final Map<String, Object?> answers;
  final List<(String, List<dynamic>)> calls = [];

  @override
  Future<dynamic> call(
    String method, [
    List<dynamic> params = const [],
    Duration? timeout,
  ]) async {
    calls.add((method, params));
    return answers[method];
  }

  @override
  Future<dynamic> callJob(
    String method, [
    List<dynamic> params = const [],
    TrueNasJobProgress? onProgress,
    Duration timeout = const Duration(minutes: 5),
    Duration pollInterval = const Duration(seconds: 1),
  ]) async {
    calls.add((method, params));
    return null;
  }
}

void main() {
  group('upgradeSummary', () {
    test('asks for the latest version of the named app', () async {
      final nas = _Nas(
        answers: {
          'app.upgrade_summary': {
            'upgrade_human_version': '6.1.0',
            'changelog': 'Faster queue refresh.',
          },
        },
      );
      final summary = await TrueNasAppsApi(nas).upgradeSummary('radarr');

      expect(nas.calls.single.$1, 'app.upgrade_summary');
      expect(nas.calls.single.$2, [
        'radarr',
        {'app_version': 'latest'},
      ]);
      expect(summary.upgradeHumanVersion, '6.1.0');
      expect(summary.changelog, 'Faster queue refresh.');
    });

    test('an unexpected reply is an error, not an empty summary', () async {
      final nas = _Nas(answers: {'app.upgrade_summary': 'nope'});
      await expectLater(
        TrueNasAppsApi(nas).upgradeSummary('radarr'),
        throwsA(isA<TrueNasException>()),
      );
    });
  });

  group('rollbackVersions', () {
    test('reads the versions, skipping anything that is not text', () async {
      final nas = _Nas(
        answers: {
          'app.rollback_versions': ['6.0.2', 3, null, '6.0.3'],
        },
      );
      expect(await TrueNasAppsApi(nas).rollbackVersions('radarr'), [
        '6.0.2',
        '6.0.3',
      ]);
      expect(nas.calls.single.$1, 'app.rollback_versions');
      expect(nas.calls.single.$2, ['radarr']);
    });

    test('no list is no versions', () async {
      final nas = _Nas();
      expect(await TrueNasAppsApi(nas).rollbackVersions('radarr'), isEmpty);
    });
  });

  test('rollback keeps the data: no snapshot rollback is asked', () async {
    final nas = _Nas();
    await TrueNasAppsApi(nas).rollback('radarr', '6.0.3');

    expect(nas.calls.single.$1, 'app.rollback');
    expect(nas.calls.single.$2, [
      'radarr',
      {'app_version': '6.0.3', 'rollback_snapshot': false},
    ]);
  });
}
