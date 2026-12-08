import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:cupola/core/capability/capability_scope.dart';
import 'package:cupola/core/platform/browser_opener.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_system_hub_screen.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';

import '../../test_helpers/capability_overrides.dart';
import '../../test_helpers/settings_scope.dart';

const _id = 'truenas';

/// Settled answers, one per row the hub reads. The configured TrueNAS
/// connection answers at `https://truenas.test`.
final Map<String, Object?> _answers = {
  'system.info': {'hostname': 'nas', 'version': '25.04.1'},
  'update.status': {
    'code': 'NORMAL',
    'status': {
      'current_version': {'profile': 'stable', 'matches_profile': true},
      'new_version': {'version': '25.10.7'},
    },
    'error': null,
    'update_download_progress': null,
  },
  'service.query': [
    {'id': 1, 'service': 'cifs', 'state': 'RUNNING', 'enable': true},
    {'id': 2, 'service': 'nfs', 'state': 'RUNNING', 'enable': true},
    {'id': 3, 'service': 'ssh', 'state': 'RUNNING', 'enable': true},
    {'id': 4, 'service': 'iscsitarget', 'state': 'STOPPED', 'enable': false},
  ],
  'system.general.config': {'timezone': 'Europe/Rome', 'ui_httpsport': 443},
  'network.configuration.config': {'hostname': 'nas', 'domain': 'local'},
  'interface.query': [
    {'name': 'enp1s0', 'type': 'PHYSICAL'},
  ],
  'user.query': [
    {'id': 1, 'username': 'root', 'builtin': true},
    {'id': 5, 'username': 'matt', 'builtin': false},
  ],
  'group.query': [
    {'id': 7, 'group': 'media', 'builtin': false},
  ],
  'certificate.query': [
    {
      'id': 1,
      'name': 'Cupola',
      'expired': false,
      'until': DateTime.now().add(const Duration(days: 21)).toIso8601String(),
    },
  ],
  'mail.config': {'outgoingserver': 'smtp.example.com'},
  'alertservice.query': [
    {'id': 1, 'name': 'Mail', 'enabled': true},
  ],
  'system.ntpserver.query': [
    {'id': 1, 'address': 'a'},
    {'id': 2, 'address': 'b'},
    {'id': 3, 'address': 'c'},
  ],
};

/// Answers every read from [answers]; a method in [failing] throws, the way a
/// read the server refuses does. Records every power call.
class _Nas extends TrueNasWsClient {
  _Nas(this.answers, {this.failing = const {}})
    : super(baseUrl: 'https://truenas.test', apiKey: 'k');

  final Map<String, Object?> answers;
  final Set<String> failing;
  final List<String> powerCalls = [];

  Object? _answer(String method) {
    if (method == 'system.reboot' || method == 'system.shutdown') {
      powerCalls.add(method);
      return null;
    }
    if (failing.contains(method)) throw StateError('refused: $method');
    return answers[method];
  }

  @override
  Future<dynamic> call(
    String method, [
    List<dynamic> params = const [],
    Duration? timeout,
  ]) async => _answer(method);

  @override
  Future<dynamic> callJob(
    String method, [
    List<dynamic> params = const [],
    TrueNasJobProgress? onProgress,
    Duration timeout = const Duration(minutes: 5),
    Duration pollInterval = const Duration(seconds: 1),
  ]) async => _answer(method);
}

class _Browser implements BrowserOpener {
  final opened = <Uri>[];

  @override
  Future<bool> open(Uri url) async {
    opened.add(url);
    return true;
  }

  @override
  Future<void> close() async {}
}

Future<List<Override>> _overrides(_Nas nas, _Browser browser) async => [
  ...await settingsScopeOverrides(configured: const [ServiceKey.truenas]),
  truenasClientProvider.overrideWithValue(nas),
  capabilityOverride({_id: const CapabilityGrant.readWrite()}),
  browserOpenerProvider.overrideWithValue(browser),
];

Future<void> _pumpHub(
  WidgetTester tester, {
  required _Nas nas,
  required _Browser browser,
}) async {
  tester.view.physicalSize = const Size(1000, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: await _overrides(nas, browser),
      child: const MaterialApp(home: TrueNasSystemHubScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('the System page', () {
    testWidgets('each row shows the value it read', (tester) async {
      await _pumpHub(tester, nas: _Nas(_answers), browser: _Browser());

      for (final line in const [
        '25.10.7 available',
        'SMB, NFS and SSH on\u00A0· 1 off',
        'Europe/Rome\u00A0· web UI on port 443',
        'nas.local\u00A0· 1 interface',
        '1 user\u00A0· 1 group of yours',
        '1 of 1 expires in 21 days',
        'Sends through smtp.example.com',
        'Mail on',
        '3 servers',
      ]) {
        expect(find.text(line), findsOneWidget, reason: line);
      }
    });

    testWidgets('a failed read shows its description, not an error', (
      tester,
    ) async {
      await _pumpHub(
        tester,
        nas: _Nas(_answers, failing: const {'update.status', 'mail.config'}),
        browser: _Browser(),
      );

      expect(find.text('Check for a new version'), findsOneWidget);
      expect(find.text('How alerts are sent'), findsOneWidget);
      expect(find.textContaining('refused'), findsNothing);
    });

    testWidgets('a tap on General pushes the General page', (tester) async {
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const TrueNasSystemHubScreen()),
          GoRoute(
            path: ServiceRoutes.truenasSystemSection('general'),
            builder: (_, _) => const Text('General page'),
          ),
        ],
      );
      tester.view.physicalSize = const Size(1000, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: await _overrides(_Nas(_answers), _Browser()),
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('General'));
      await tester.pumpAndSettle();

      expect(find.text('General page'), findsOneWidget);
    });

    testWidgets(
      'a web UI row hands the reached origin and path to the browser',
      (tester) async {
        final browser = _Browser();
        await _pumpHub(tester, nas: _Nas(_answers), browser: browser);

        final shell = find.text('Shell');
        await tester.ensureVisible(shell);
        await tester.tap(shell);
        await tester.pumpAndSettle();

        expect(browser.opened, [
          Uri.parse('https://truenas.test/ui/system/shell'),
        ]);
      },
    );

    testWidgets('Restart still asks for the hostname typed, then restarts', (
      tester,
    ) async {
      final nas = _Nas(_answers);
      await _pumpHub(tester, nas: nas, browser: _Browser());

      final restart = find.widgetWithText(OutlinedButton, 'Restart…');
      await tester.ensureVisible(restart);
      await tester.tap(restart);
      await tester.pumpAndSettle();
      expect(find.text('Restart nas?'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'nas');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Restart server'));
      await tester.pumpAndSettle();

      expect(nas.powerCalls, ['system.reboot']);
    });
  });
}
