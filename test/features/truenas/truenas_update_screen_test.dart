import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/capability/capability_scope.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_system_config_screens.dart';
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
  _Nas({this.status, this.check})
    : super(baseUrl: 'https://truenas.test', apiKey: 'k');

  final Object? status;
  final Object? check;

  @override
  Future<dynamic> call(
    String method, [
    List<dynamic> params = const [],
    Duration? timeout,
  ]) async {
    final answer = switch (method) {
      'update.status' => status,
      'update.check_available' => check,
      _ => throw StateError('the Update page reads only update methods'),
    };
    if (answer is _Refused) {
      throw trueNasRpcError(answer.error, method: method);
    }
    return answer;
  }
}

Future<List<Override>> _overrides(_Nas nas) async => [
  ...await settingsScopeOverrides(configured: const [ServiceKey.truenas]),
  truenasClientProvider.overrideWithValue(nas),
  capabilityOverride({_id: const CapabilityGrant.readWrite()}),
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

      expect(find.text('25.04.2.7 available'), findsOneWidget);
      for (final label in _detailLabels) {
        expect(find.text(label), findsNothing, reason: label);
      }
    });
  });
}
