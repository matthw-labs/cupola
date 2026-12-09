import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/capability/capability_scope.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_system_config_screens.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';

import '../../design_catalog/truenas_world.dart';
import '../../test_helpers/capability_overrides.dart';
import '../../test_helpers/settings_scope.dart';

/// Answers the General config from [general] and everything else from the
/// catalog's world.
class _GeneralConfigBackend extends TrueNasCatalogBackend {
  _GeneralConfigBackend(this.general);

  final Map<String, Object?> general;

  @override
  Future<dynamic> call(
    String method, [
    List<dynamic> params = const [],
    Duration? timeout,
  ]) async => method == 'system.general.config'
      ? general
      : super.call(method, params, timeout);
}

Future<void> _pump(WidgetTester tester, Map<String, Object?> general) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final overrides = [
    ...await settingsScopeOverrides(configured: const [ServiceKey.truenas]),
    truenasClientProvider.overrideWithValue(_GeneralConfigBackend(general)),
    capabilityOverride({
      trueNasConnectionId: const CapabilityGrant.readWrite(),
    }),
  ];
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: const MaterialApp(home: TrueNasGeneralScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'a 25.10 General has no Language row: the setting is gone there',
    (tester) async {
      await _pump(tester, {
        'timezone': 'Europe/Rome',
        'kbdmap': 'us',
        'ui_port': 80,
        'ui_httpsport': 443,
      });

      expect(find.text('Timezone'), findsOneWidget);
      expect(find.text('Language'), findsNothing);
    },
  );

  testWidgets('a 25.04 General keeps its Language row', (tester) async {
    await _pump(tester, {
      'timezone': 'Europe/Rome',
      'language': 'en',
      'kbdmap': 'us',
      'ui_port': 80,
      'ui_httpsport': 443,
    });

    expect(find.text('Language'), findsOneWidget);
    expect(find.text('en'), findsOneWidget);
  });
}
