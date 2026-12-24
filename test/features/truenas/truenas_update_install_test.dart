import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/data/system_api.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/domain/truenas_update.dart';
import 'package:cupola/features/truenas/domain/truenas_version.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_install_flow.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';

/// Answers each method from [answers] and records every call, so a test can
/// say which install method ran and with which attributes. Nothing leaves the
/// process: an unlisted method is a test failure.
class _Nas extends TrueNasWsClient {
  _Nas(this.answers) : super(baseUrl: 'https://truenas.test', apiKey: 'k');

  final Map<String, Object? Function(List<dynamic> params)> answers;
  final List<(String, List<dynamic>)> calls = [];

  List<String> get methods => [for (final call in calls) call.$1];

  @override
  Future<dynamic> call(
    String method, [
    List<dynamic> params = const [],
    Duration? timeout,
  ]) async {
    calls.add((method, params));
    final answer = answers[method];
    if (answer == null) throw StateError('unexpected call: $method');
    return answer(params);
  }
}

Map<String, Object?> _job({
  required int id,
  required String state,
  String method = 'update.run',
  int? percent,
  String? description,
  String? error,
  String? version,
}) => {
  'id': id,
  'method': method,
  'state': state,
  'arguments': [
    if (version != null) {'version': version},
  ],
  'progress': {'percent': percent, 'description': description},
  'error': error,
};

void main() {
  group('the poll interval follows the flow (no timer in the notifier)', () {
    test('installing reads every 2 seconds, restarting probes every 3', () {
      expect(
        truenasInstallPollEvery(
          const TrueNasFlowInstalling(version: '25.10.7'),
        ),
        const Duration(seconds: 2),
      );
      expect(
        truenasInstallPollEvery(const TrueNasFlowRestarting()),
        const Duration(seconds: 3),
      );
    });

    test('every other state has nothing to read', () {
      for (final flow in <TrueNasInstallFlow>[
        const TrueNasFlowIdle(),
        const TrueNasFlowFailed(reason: 'Checksum mismatch'),
        const TrueNasFlowInstalled(version: '25.10.7'),
        const TrueNasFlowBack(version: '25.10.7'),
      ]) {
        expect(truenasInstallPollEvery(flow), isNull, reason: '$flow');
      }
    });
  });

  group('the install method follows the version (never a fallback)', () {
    test('25.04 installs through update.update', () {
      expect(
        installMethodFor(TrueNasVersion.parse('TrueNAS-SCALE-25.04.2.6')),
        TrueNasInstallMethod.update,
      );
    });

    test('25.10 and later install through update.run, never update.update', () {
      for (final raw in ['25.10', '25.10.9', '26.04.1']) {
        final method = installMethodFor(TrueNasVersion.parse(raw));
        expect(method, TrueNasInstallMethod.run, reason: raw);
        expect(method!.jobMethod, isNot('update.update'), reason: raw);
      }
    });

    test('an unknown version picks no method', () {
      expect(installMethodFor(null), isNull);
    });
  });

  group('progress wording', () {
    test('fetching words are the download', () {
      for (final text in [
        'Retrieving update manifest',
        'Downloading update: 1 GiB at 9 MiB/s',
        'Verifying existing update',
      ]) {
        expect(
          installPhaseOf(text),
          TrueNasInstallPhase.downloading,
          reason: text,
        );
      }
    });

    test('the end of the fetch and the installer are the install', () {
      for (final text in [
        'Update downloaded.',
        'Verifying manifest.json',
        'Running pre-checks',
        null,
      ]) {
        expect(
          installPhaseOf(text),
          TrueNasInstallPhase.installing,
          reason: '$text',
        );
      }
    });

    test(
      'a job record reads its percent, clamped, and the release it names',
      () {
        final job = TrueNasInstallJob.fromJson(
          _job(
            id: 9,
            state: 'RUNNING',
            percent: 62,
            description: 'Running pre-checks',
            version: '25.10.7',
          ),
        )!;
        expect(job.percent, 62);
        expect(job.phase, TrueNasInstallPhase.installing);
        expect(job.version, '25.10.7');
        expect(job.isDone, isFalse);

        final over = TrueNasInstallJob.fromJson(
          _job(id: 10, state: 'RUNNING', percent: 140),
        )!;
        expect(over.percent, 100);
      },
    );

    test(
      'a failed job keeps its server sentence, without the errno prefix',
      () {
        final job = TrueNasInstallJob.fromJson(
          _job(id: 11, state: 'FAILED', error: '[EFAULT] Checksum mismatch'),
        )!;
        expect(job.isFailed, isTrue);
        expect(job.error, 'Checksum mismatch');
      },
    );

    test('a record without an id or a state is not a job', () {
      expect(TrueNasInstallJob.fromJson({'state': 'RUNNING'}), isNull);
      expect(TrueNasInstallJob.fromJson({'id': 1}), isNull);
    });
  });

  group('the update status read', () {
    test(
      'a 25.10 offer carries its train and a safe release notes address',
      () {
        final state = updateStateFromStatus({
          'code': 'NORMAL',
          'error': null,
          'update_download_progress': null,
          'status': {
            'new_version': {
              'version': '25.10.7',
              'manifest': {'train': 'STABLE'},
              'release_notes_url': 'https://www.truenas.com/notes/25.10.7',
            },
          },
        });
        expect(state, isA<TrueNasUpdateAvailable>());
        final offer = state! as TrueNasUpdateAvailable;
        expect(offer.version, '25.10.7');
        expect(offer.train, 'STABLE');
        expect(offer.releaseNotesUrl, 'https://www.truenas.com/notes/25.10.7');
      },
    );

    test('a notes address that is not http or https is not offered', () {
      final state = updateStateFromStatus({
        'code': 'NORMAL',
        'status': {
          'new_version': {
            'version': '25.10.7',
            'manifest': {'train': 'STABLE'},
            'release_notes_url': 'javascript:alert(1)',
          },
        },
      });
      expect((state! as TrueNasUpdateAvailable).releaseNotesUrl, isNull);
    });

    test('a fetch that ended at 100 is not a download any more', () {
      final state = updateStateFromStatus({
        'code': 'NORMAL',
        'status': {
          'new_version': {
            'version': '25.10.7',
            'manifest': {'train': 'STABLE'},
            'release_notes_url': null,
          },
        },
        'update_download_progress': {
          'percent': 100,
          'description': 'Update downloaded.',
          'version': '25.10.7',
        },
      });
      expect(state, isA<TrueNasUpdateAvailable>());
    });

    test('25.04 reads its notes from the check', () {
      final state = updateStateFromCheckAvailable({
        'status': 'AVAILABLE',
        'version': '25.04.2.7',
        'release_notes_url': 'https://www.truenas.com/notes/25.04.2.7',
      });
      expect(
        (state! as TrueNasUpdateAvailable).releaseNotesUrl,
        'https://www.truenas.com/notes/25.04.2.7',
      );
    });

    test('EREBOOTREQUIRED is the restart state, not a failed check', () {
      final state = updateStateFromStatus({
        'code': 'ERROR',
        'status': null,
        'error': {
          'errname': 'EREBOOTREQUIRED',
          'reason': '[EREBOOTREQUIRED] already applied',
        },
      });
      expect(state, isA<TrueNasUpdateRestartNeeded>());
    });
  });

  group('the install calls', () {
    test(
      '25.10 pins the release the page showed and turns the reboot off',
      () async {
        final nas = _Nas({
          'system.version': (_) => 'TrueNAS-SCALE-25.10.6',
          'update.run': (_) => 41,
        });
        final id = await TrueNasSystemApi(nas).startUpdateInstall(
          const TrueNasUpdateAvailable(version: '25.10.7', train: 'STABLE'),
        );
        expect(id, 41);
        expect(nas.calls.last.$1, 'update.run');
        expect(nas.calls.last.$2, [
          {
            'resume': false,
            'reboot': false,
            'train': 'STABLE',
            'version': '25.10.7',
          },
        ]);
        expect(nas.methods, isNot(contains('update.update')));
      },
    );

    test(
      '25.10 without a known train asks for the profile default, unpinned',
      () async {
        final nas = _Nas({
          'system.version': (_) => 'TrueNAS-SCALE-25.10.6',
          'update.run': (_) => 42,
        });
        await TrueNasSystemApi(
          nas,
        ).startUpdateInstall(const TrueNasUpdateAvailable(version: '25.10.7'));
        expect(nas.calls.last.$2, [
          {'resume': false, 'reboot': false},
        ]);
      },
    );

    test('25.04 installs through update.update and never update.run', () async {
      final nas = _Nas({
        'system.version': (_) => 'TrueNAS-SCALE-25.04.2.6',
        'update.update': (_) => 52,
      });
      final id = await TrueNasSystemApi(nas).startUpdateInstall(
        const TrueNasUpdateAvailable(version: '25.04.2.7', train: 'STABLE'),
      );
      expect(id, 52);
      expect(nas.calls.last.$1, 'update.update');
      expect(nas.calls.last.$2, [
        {'resume': false, 'reboot': false},
      ]);
      expect(nas.methods, isNot(contains('update.run')));
    });

    test('an unknown version starts nothing', () async {
      final nas = _Nas({'system.version': (_) => null});
      await expectLater(
        TrueNasSystemApi(
          nas,
        ).startUpdateInstall(const TrueNasUpdateAvailable(version: '25.10.7')),
        throwsA(isA<TrueNasException>()),
      );
      expect(nas.methods.where((m) => m.startsWith('update.')), isEmpty);
    });

    test('a running install is found by its method and state', () async {
      final nas = _Nas({
        'core.get_jobs': (_) => [
          _job(
            id: 9,
            state: 'RUNNING',
            percent: 62,
            description: 'Running pre-checks',
            version: '25.10.7',
          ),
        ],
      });
      final job = await TrueNasSystemApi(nas).findRunningInstall();
      expect(job?.id, 9);
      expect(job?.version, '25.10.7');
      final filters = nas.calls.single.$2.first as List;
      expect(filters.last, ['state', '=', 'RUNNING']);
      expect(filters.first, [
        'method',
        'in',
        ['update.run', 'update.update'],
      ]);
    });

    test('a finished job is not a running install', () async {
      final nas = _Nas({
        'core.get_jobs': (_) => [
          _job(id: 3, state: 'SUCCESS', version: '25.10.7'),
        ],
      });
      expect(await TrueNasSystemApi(nas).findRunningInstall(), isNull);
    });

    test('a restart names the release the last install put on', () async {
      final nas = _Nas({
        'update.status': (_) => {
          'code': 'ERROR',
          'status': null,
          'error': {
            'errname': 'EREBOOTREQUIRED',
            'reason': '[EREBOOTREQUIRED] already applied',
          },
        },
        'core.get_jobs': (_) => [
          _job(id: 8, state: 'SUCCESS', version: '25.10.7'),
        ],
      });
      final state = await TrueNasSystemApi(nas).getUpdateState();
      expect(state, isA<TrueNasUpdateRestartNeeded>());
      expect((state! as TrueNasUpdateRestartNeeded).version, '25.10.7');
    });

    test('a 25.04 restart with no record of its release says none', () async {
      final nas = _Nas({
        'update.status': (_) => throw const TrueNasRpcException(
          '[ENOMETHOD] Method update.status not found',
          unknownMethod: true,
        ),
        'update.check_available': (_) => {'status': 'REBOOT_REQUIRED'},
        'core.get_jobs': (_) => <Object?>[],
      });
      final state = await TrueNasSystemApi(nas).getUpdateState();
      expect(state, isA<TrueNasUpdateRestartNeeded>());
      expect((state! as TrueNasUpdateRestartNeeded).version, isNull);
      final filters =
          nas.calls.where((c) => c.$1 == 'core.get_jobs').single.$2.first
              as List;
      expect(filters.first, ['method', '=', 'update.update']);
    });

    test('the running release reads as 25.10.6', () async {
      final nas = _Nas({'system.version': (_) => 'TrueNAS-SCALE-25.10.6'});
      expect(await TrueNasSystemApi(nas).getRunningVersion(), '25.10.6');
    });
  });

  test('what one NAS installed is never offered on another', () async {
    ServiceInstance nas(String id) => ServiceInstance(
      id: id,
      service: ServiceKey.truenas,
      url: 'https://$id.test',
      credential: 'k',
    );
    List<Override> inView(String id, _Nas wire) => [
      activeInstanceProvider(ServiceKey.truenas).overrideWithValue(nas(id)),
      truenasSystemApiProvider.overrideWithValue(TrueNasSystemApi(wire)),
    ];
    final first = _Nas({
      'core.get_jobs': (_) => [
        _job(id: 4, state: 'RUNNING', percent: 10, version: '25.10.7'),
      ],
    });
    final second = _Nas({'core.get_jobs': (_) => <Object?>[]});
    final container = ProviderContainer(overrides: inView('a', first));
    addTearDown(container.dispose);
    addTearDown(container.listen(truenasInstallFlowProvider, (_, _) {}).close);

    final flow = container.read(truenasInstallFlowProvider.notifier);
    await flow.attach();
    await pumpEventQueue();
    expect(
      container.read(truenasInstallFlowProvider),
      isA<TrueNasFlowInstalling>(),
    );

    // A read of the first NAS is still out when the second comes into view.
    final late = flow.poll();
    container.updateOverrides(inView('b', second));
    await late;
    await pumpEventQueue();
    expect(container.read(truenasInstallFlowProvider), isA<TrueNasFlowIdle>());
  });
}
