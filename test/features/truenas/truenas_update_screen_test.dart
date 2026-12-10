import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/capability/capability_scope.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/core/widgets/app_bottom_sheet.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_install_flow.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_update_page.dart';
import 'package:cupola/features/release_search/presentation/release_search_lifecycle.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';

import '../../test_helpers/capability_overrides.dart';
import '../../test_helpers/fixtures.dart';
import '../../test_helpers/settings_scope.dart';

const _id = 'truenas';

/// Answers `update.status` and `update.check_available` from [status] and
/// [check]. A value wrapped in [_Refused] is thrown the way the socket throws
/// an RPC error frame, through the same envelope parser the app uses.
class _Refused {
  const _Refused(this.error);
  final Object? error;
}

class _Nas extends TrueNasWsClient {
  _Nas({
    this.status,
    this.check,
    this.version,
    this.reboot,
    List<Map<String, Object?>>? jobs,
  }) : jobs = jobs ?? [],
       super(baseUrl: 'https://truenas.test', apiKey: 'k');

  final Object? status;
  final Object? check;

  /// What `system.reboot` answers (a test may refuse it, as a scoped key is).
  final Object? reboot;

  /// What `system.version` answers (a test may change it, as a restart does).
  Object? version;

  /// The job records `core.get_jobs` answers with. An install call adds one
  /// (RUNNING, at 0 percent) and answers [installId]; a test then moves it on.
  final List<Map<String, Object?>> jobs;
  final int installId = 9;

  final List<(String, List<dynamic>)> calls = [];

  /// Set to make every read fail, as a restarting NAS does.
  bool down = false;

  @override
  Future<dynamic> call(
    String method, [
    List<dynamic> params = const [],
    Duration? timeout,
  ]) async {
    calls.add((method, params));
    if (down) throw StateError('the NAS does not answer');
    final answer = switch (method) {
      'update.status' => status,
      'update.check_available' => check,
      'system.version' => version,
      'core.get_jobs' => jobs,
      'update.run' || 'update.update' => _startInstall(method, params),
      'system.reboot' => reboot,
      _ => throw StateError('the Update page reads only update methods'),
    };
    if (answer is _Refused) {
      throw trueNasRpcError(answer.error, method: method);
    }
    return answer;
  }

  Object? _startInstall(String method, List<dynamic> params) {
    final attrs = params.isEmpty ? const {} : params.first as Map;
    jobs.add(
      _job(
        id: installId,
        method: method,
        state: 'RUNNING',
        percent: 0,
        description: 'Retrieving update manifest',
        version: attrs['version'] as String?,
      ),
    );
    return installId;
  }
}

/// A job record as `core.get_jobs` answers it.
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

/// An update to [version] on the stable train, with or without release notes.
Map<String, Object?> _offer({
  String? notes = 'https://www.truenas.com/notes',
}) => {
  'code': 'NORMAL',
  'status': {
    'current_version': {
      'train': 'STABLE',
      'profile': 'stable',
      'matches_profile': true,
    },
    'new_version': {
      'version': '25.10.7',
      'manifest': {'train': 'STABLE'},
      'release_notes': null,
      'release_notes_url': notes,
    },
  },
  'error': null,
  'update_download_progress': null,
};

/// The state after an install: `update.status` answers EREBOOTREQUIRED.
const _restartNeeded = {
  'code': 'ERROR',
  'status': null,
  'error': {
    'errname': 'EREBOOTREQUIRED',
    'reason': '[EREBOOTREQUIRED] System update was already applied',
  },
  'update_download_progress': null,
};

/// Pumps frames without settling: an indeterminate bar never settles.
Future<void> _pumpFlow(
  WidgetTester tester,
  _Nas nas, {
  CapabilityGrant grant = const CapabilityGrant.readWrite(),
  DateTime Function()? clock,
}) async {
  tester.view.physicalSize = const Size(1000, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: await _overrides(nas, grant: grant, clock: clock),
      child: const MaterialApp(home: TrueNasUpdateScreen()),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

Future<List<Override>> _overrides(
  _Nas nas, {
  CapabilityGrant grant = const CapabilityGrant.readWrite(),
  DateTime Function()? clock,
}) async => [
  ...await settingsScopeOverrides(configured: const [ServiceKey.truenas]),
  truenasClientProvider.overrideWithValue(nas),
  capabilityOverride({_id: grant}),
  if (clock != null) truenasInstallClockProvider.overrideWithValue(clock),
];

Future<void> _pumpUpdate(WidgetTester tester, _Nas nas) async {
  tester.view.physicalSize = const Size(1000, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: await _overrides(nas),
      child: const MaterialApp(home: TrueNasUpdateScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

/// Every label the Update page can draw under its Status row.
const _detailLabels = ['Reason', 'Version', 'Available version'];

void main() {
  group('the Update page', () {
    testWidgets('a failed check on 25.10 names the reason, never the code', (
      tester,
    ) async {
      await _pumpUpdate(
        tester,
        _Nas(status: jsonFixtureMap('truenas/update_status_check_failed.json')),
      );

      expect(find.text('Status'), findsOneWidget);
      expect(find.text('Could not check for updates'), findsOneWidget);
      expect(find.text('Reason'), findsOneWidget);
      expect(
        find.text('No releases match specified update profile'),
        findsOneWidget,
      );
      expect(find.textContaining('ENOPKG'), findsNothing);
      expect(find.textContaining('[ENOPKG]'), findsNothing);
    });

    testWidgets('a download shows the version once, in the Status row', (
      tester,
    ) async {
      await _pumpUpdate(
        tester,
        _Nas(status: jsonFixtureMap('truenas/update_status_downloading.json')),
      );

      expect(
        find.text(
          'Downloading 25.10.1$dotSeparator'
          '40%',
        ),
        findsOneWidget,
      );
      for (final label in _detailLabels) {
        expect(find.text(label), findsNothing, reason: label);
      }
      expect(find.text('25.10.1'), findsNothing);
    });

    testWidgets('up to date shows its status and nothing under it', (
      tester,
    ) async {
      await _pumpUpdate(
        tester,
        _Nas(status: jsonFixtureMap('truenas/update_status_up_to_date.json')),
      );

      expect(find.text('Up to date'), findsOneWidget);
      for (final label in _detailLabels) {
        expect(find.text(label), findsNothing, reason: label);
      }
    });

    testWidgets('a 25.04 NAS reads its check, with the version in Status', (
      tester,
    ) async {
      await _pumpUpdate(
        tester,
        _Nas(
          status: _Refused(
            jsonFixtureMap(
              'truenas/update_status_unknown_method.json',
            )['error'],
          ),
          check: {'status': 'AVAILABLE', 'version': '25.04.2.7'},
        ),
      );

      expect(find.text('25.04.2.7 is available'), findsOneWidget);
      for (final label in _detailLabels) {
        expect(find.text(label), findsNothing, reason: label);
      }
    });
  });

  group('the install and the restart', () {
    const pinned = {
      'resume': false,
      'reboot': false,
      'train': 'STABLE',
      'version': '25.10.7',
    };

    testWidgets('an available update names the release, notes and install', (
      tester,
    ) async {
      await _pumpFlow(
        tester,
        _Nas(status: _offer(), version: 'TrueNAS-SCALE-25.10.6'),
      );

      expect(find.text('25.10.7 is available'), findsOneWidget);
      expect(find.text('25.10.6 to 25.10.7'), findsOneWidget);
      expect(find.text('Release notes'), findsOneWidget);
      expect(find.text('Download and install'), findsOneWidget);
      expect(
        find.text(
          'TrueNAS downloads it and installs it beside the running system, and '
          'starts on it at the next restart, whenever that comes. Nothing stops '
          'until then; at that restart apps and shares are away for about 10 '
          'minutes.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('an update without release notes offers no notes row', (
      tester,
    ) async {
      await _pumpFlow(
        tester,
        _Nas(status: _offer(notes: null), version: 'TrueNAS-SCALE-25.10.6'),
      );

      expect(find.text('25.10.7 is available'), findsOneWidget);
      expect(find.text('Release notes'), findsNothing);
    });

    testWidgets('the install starts with reboot off and shows its progress', (
      tester,
    ) async {
      final nas = _Nas(status: _offer(), version: 'TrueNAS-SCALE-25.10.6');
      await _pumpFlow(tester, nas);

      await tester.tap(find.text('Download and install'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(nas.calls.map((c) => c.$1), contains('update.run'));
      expect(nas.calls.where((c) => c.$1 == 'update.run').single.$2, [pinned]);
      expect(nas.calls.map((c) => c.$1), isNot(contains('update.update')));

      nas.jobs[0] = _job(
        id: 9,
        state: 'RUNNING',
        percent: 62,
        description: 'Running pre-checks',
        version: '25.10.7',
      );
      await tester.pump(const Duration(seconds: 2));

      expect(
        find.text(
          'Installing 25.10.7$dotSeparator'
          '62%',
        ),
        findsOneWidget,
      );
      expect(find.text('Apps and shares keep running.'), findsOneWidget);
      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, closeTo(0.62, 0.001));
      expect(find.text('Download and install'), findsNothing);
    });

    testWidgets('a page opened during a download finds the job and shows it', (
      tester,
    ) async {
      await _pumpFlow(
        tester,
        _Nas(
          status: _offer(),
          version: 'TrueNAS-SCALE-25.10.6',
          jobs: [
            _job(
              id: 4,
              state: 'RUNNING',
              percent: 40,
              description: 'Downloading update: 1 GiB at 9 MiB/s',
              version: '25.10.7',
            ),
          ],
        ),
      );

      expect(
        find.text(
          'Downloading 25.10.7$dotSeparator'
          '40%',
        ),
        findsOneWidget,
      );
      expect(find.text('Download and install'), findsNothing);
    });

    testWidgets('a failed install says what failed, with Retry', (
      tester,
    ) async {
      final nas = _Nas(status: _offer(), version: 'TrueNAS-SCALE-25.10.6');
      await _pumpFlow(tester, nas);
      await tester.tap(find.text('Download and install'));
      await tester.pump();

      nas.jobs[0] = _job(
        id: 9,
        state: 'FAILED',
        error: '[EFAULT] Checksum mismatch for update.sqsh',
        version: '25.10.7',
      );
      await tester.pump(const Duration(seconds: 2));

      expect(find.text('Could not install 25.10.7'), findsOneWidget);
      expect(find.text('Checksum mismatch for update.sqsh'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('a restart still needed shows what it finishes', (
      tester,
    ) async {
      await _pumpFlow(
        tester,
        _Nas(
          status: _restartNeeded,
          version: 'TrueNAS-SCALE-25.10.6',
          jobs: [_job(id: 8, state: 'SUCCESS', version: '25.10.7')],
        ),
      );

      expect(find.text('Restart to finish the update'), findsOneWidget);
      expect(find.text('25.10.7 is installed'), findsOneWidget);
      expect(
        find.text('TrueNAS runs 25.10.6 until it restarts.'),
        findsOneWidget,
      );
      expect(find.text('Restart now'), findsOneWidget);
      expect(find.text('Later'), findsOneWidget);
    });

    testWidgets('Restart now asks first, in a sheet, and then restarts', (
      tester,
    ) async {
      final nas = _Nas(
        status: _restartNeeded,
        version: 'TrueNAS-SCALE-25.10.6',
        jobs: [_job(id: 8, state: 'SUCCESS', version: '25.10.7')],
      );
      await _pumpFlow(tester, nas);

      await tester.tap(find.text('Restart now'));
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Restart TrueNAS now?'), findsOneWidget);
      expect(
        find.textContaining(
          'It comes back on 25.10.7. Apps, shares and virtual machines stop',
        ),
        findsOneWidget,
      );
      await tester.tap(
        find.descendant(
          of: find.byType(AppBottomSheet),
          matching: find.text('Restart now'),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));

      expect(nas.calls.where((c) => c.$1 == 'system.reboot').single.$2, [
        'Requested from Cupola',
        {'delay': 0},
      ]);
      expect(find.text('Restarting…'), findsOneWidget);
    });

    testWidgets('after a restart, Cupola says when TrueNAS is back', (
      tester,
    ) async {
      final nas = _Nas(
        status: _restartNeeded,
        version: 'TrueNAS-SCALE-25.10.6',
        jobs: [_job(id: 8, state: 'SUCCESS', version: '25.10.7')],
      );
      await _pumpFlow(tester, nas);
      await tester.tap(find.text('Restart now'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(
        find.descendant(
          of: find.byType(AppBottomSheet),
          matching: find.text('Restart now'),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));

      // The NAS goes down, then answers on the new release.
      nas.down = true;
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Restarting…'), findsOneWidget);
      nas.down = false;
      nas.version = 'TrueNAS-SCALE-25.10.7';
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('TrueNAS is back on 25.10.7'), findsOneWidget);
    });

    testWidgets(
      'a restart past 15 minutes says so, and still reports the return',
      (tester) async {
        expect(truenasRestartPatience, const Duration(minutes: 15));
        final nas = _Nas(
          status: _restartNeeded,
          version: 'TrueNAS-SCALE-25.10.6',
          jobs: [_job(id: 8, state: 'SUCCESS', version: '25.10.7')],
        );
        await _pumpFlow(tester, nas);
        await tester.tap(find.text('Restart now'));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(
          find.descendant(
            of: find.byType(AppBottomSheet),
            matching: find.text('Restart now'),
          ),
        );
        await tester.pump(const Duration(milliseconds: 400));

        nas.down = true;
        await tester.pump(const Duration(minutes: 14));
        expect(
          find.textContaining('has not come back after 15 minutes'),
          findsNothing,
        );
        await tester.pump(const Duration(minutes: 2));
        expect(
          find.textContaining('has not come back after 15 minutes'),
          findsOneWidget,
        );
        expect(find.text('Restarting…'), findsOneWidget);

        nas.down = false;
        nas.version = 'TrueNAS-SCALE-25.10.7';
        await tester.pump(const Duration(seconds: 6));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('TrueNAS is back on 25.10.7'), findsOneWidget);
      },
    );

    testWidgets('an answer before the reboot is not TrueNAS coming back', (
      tester,
    ) async {
      final nas = _Nas(
        status: _restartNeeded,
        version: 'TrueNAS-SCALE-25.10.6',
        jobs: [_job(id: 8, state: 'SUCCESS', version: '25.10.7')],
      );
      await _pumpFlow(tester, nas);
      await tester.tap(find.text('Restart now'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(
        find.descendant(
          of: find.byType(AppBottomSheet),
          matching: find.text('Restart now'),
        ),
      );
      await tester.pump(const Duration(seconds: 6));

      expect(find.text('Restarting…'), findsOneWidget);
      expect(find.textContaining('TrueNAS is back'), findsNothing);
    });

    testWidgets(
      'a read-only key sees the update controls dimmed, and tapping one '
      'says why instead of installing',
      (tester) async {
        final nas = _Nas(status: _offer(), version: 'TrueNAS-SCALE-25.10.6');
        await _pumpFlow(tester, nas, grant: const CapabilityGrant.readOnly());

        expect(find.text('Download and install'), findsOneWidget);
        expect(
          find.textContaining('This TrueNAS key can read'),
          findsOneWidget,
        );
        await tester.tap(find.text('Download and install'));
        await tester.pump(const Duration(milliseconds: 400));

        expect(
          find.text("This TrueNAS key can't download and install the update."),
          findsOneWidget,
        );
        expect(nas.calls.map((c) => c.$1), isNot(contains('update.run')));
      },
    );

    testWidgets('a read-only key cannot restart from the Update page either', (
      tester,
    ) async {
      final nas = _Nas(
        status: _restartNeeded,
        version: 'TrueNAS-SCALE-25.10.6',
        jobs: [_job(id: 8, state: 'SUCCESS', version: '25.10.7')],
      );
      await _pumpFlow(tester, nas, grant: const CapabilityGrant.readOnly());

      await tester.tap(find.text('Restart now'));
      await tester.pump(const Duration(milliseconds: 400));

      expect(
        find.text("This TrueNAS key can't restart TrueNAS."),
        findsOneWidget,
      );
      expect(find.text('Restart TrueNAS now?'), findsNothing);
      expect(nas.calls.map((c) => c.$1), isNot(contains('system.reboot')));
    });

    testWidgets(
      'a restart TrueNAS refuses comes back to the restart offer, saying so',
      (tester) async {
        final nas = _Nas(
          status: _restartNeeded,
          version: 'TrueNAS-SCALE-25.10.6',
          reboot: const _Refused({
            'code': -32001,
            'message': 'Method call error',
            'data': {
              'error': 13,
              'errname': 'EACCES',
              'reason': '[EACCES] You do not have permission to reboot',
            },
          }),
          jobs: [_job(id: 8, state: 'SUCCESS', version: '25.10.7')],
        );
        await _pumpFlow(tester, nas);
        await tester.tap(find.text('Restart now'));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(
          find.descendant(
            of: find.byType(AppBottomSheet),
            matching: find.text('Restart now'),
          ),
        );
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.text('TrueNAS refused to restart.'), findsOneWidget);
        expect(
          find.textContaining('You do not have permission to reboot'),
          findsOneWidget,
        );
        expect(find.text('Restarting…'), findsNothing);
        expect(find.text('Restart now'), findsOneWidget);
      },
    );

    testWidgets(
      'a late restart can be checked again instead of waiting for ever',
      (tester) async {
        final nas = _Nas(
          status: _restartNeeded,
          version: 'TrueNAS-SCALE-25.10.6',
          jobs: [_job(id: 8, state: 'SUCCESS', version: '25.10.7')],
        );
        await _pumpFlow(tester, nas);
        await tester.tap(find.text('Restart now'));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(
          find.descendant(
            of: find.byType(AppBottomSheet),
            matching: find.text('Restart now'),
          ),
        );
        await tester.pump(const Duration(milliseconds: 400));

        nas.down = true;
        await tester.pump(const Duration(minutes: 16));
        expect(find.text('Check again'), findsOneWidget);

        nas.down = false;
        await tester.tap(find.text('Check again'));
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.text('Restarting…'), findsNothing);
        expect(find.text('Restart to finish the update'), findsOneWidget);
        expect(find.text('Restart now'), findsOneWidget);
      },
    );

    testWidgets(
      'an install past its hour returns to the status, so a reopen finds it',
      (tester) async {
        var now = DateTime(2026, 12, 9, 10);
        final nas = _Nas(status: _offer(), version: 'TrueNAS-SCALE-25.10.6');
        await _pumpFlow(tester, nas, clock: () => now);
        await tester.tap(find.text('Download and install'));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Download and install'), findsNothing);

        now = now.add(const Duration(hours: 2));
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(milliseconds: 400));

        // Idle again: what the status says (the offer), not a Failed card
        // that reopening the page could never resume.
        expect(find.text('Download and install'), findsOneWidget);
        expect(find.textContaining('Could not install'), findsNothing);
      },
    );

    testWidgets('a pushed page stops reading the install, and resumes on top', (
      tester,
    ) async {
      final nas = _Nas(status: _offer(), version: 'TrueNAS-SCALE-25.10.6');
      await _pumpFlow(tester, nas);
      await tester.tap(find.text('Download and install'));
      await tester.pump(const Duration(milliseconds: 100));

      final navigator = Navigator.of(
        tester.element(find.byType(TrueNasUpdateScreen)),
      );
      navigator.push(MaterialPageRoute<void>(builder: (_) => const SizedBox()));
      await tester.pump(const Duration(milliseconds: 400));
      final before = _jobReads(nas);

      await tester.pump(const Duration(seconds: 30));
      expect(_jobReads(nas), before);

      navigator.pop();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(seconds: 2));
      expect(_jobReads(nas), greaterThan(before));
    });

    testWidgets('a backgrounded app stops reading the install, and resumes', (
      tester,
    ) async {
      final nas = _Nas(status: _offer(), version: 'TrueNAS-SCALE-25.10.6');
      await _pumpFlow(tester, nas);
      await tester.tap(find.text('Download and install'));
      await tester.pump(const Duration(milliseconds: 100));

      final container = ProviderScope.containerOf(
        tester.element(find.byType(TrueNasUpdateScreen)),
      );
      container.read(appInForegroundProvider.notifier).set(false);
      await tester.pump(const Duration(milliseconds: 100));
      final before = _jobReads(nas);

      await tester.pump(const Duration(seconds: 30));
      expect(_jobReads(nas), before);

      container.read(appInForegroundProvider.notifier).set(true);
      // The rebuild that starts the poller lands at the end of a pump, so its
      // timer is set after that pump's own elapsed time: pump once to build.
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(_jobReads(nas), greaterThan(before));
    });
  });
}

/// Job reads (`core.get_jobs`) the page's flow has made so far.
int _jobReads(_Nas nas) =>
    nas.calls.where((c) => c.$1 == 'core.get_jobs').length;
