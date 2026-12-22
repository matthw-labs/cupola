/// One verdict per pool: the Overview, Needs you, the Storage tab and the
/// pool's own page all read `TrueNasPool.clean`.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/features/home/domain/storage.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/truenas/domain/models/pool.dart';
import 'package:cupola/features/truenas/presentation/storage/truenas_storage_screen.dart';
import 'package:cupola/features/truenas/presentation/storage/truenas_storage_providers.dart';

import 'package:cupola/features/truenas/presentation/truenas_provider.dart';

import '../../test_helpers/settings_scope.dart';

TrueNasPool _tank({int errors = 0, String? spare}) => TrueNasPool.fromJson({
  'id': 1,
  'name': 'tank',
  'status': 'ONLINE',
  'healthy': true,
  'size': 1000,
  'allocated': 250,
  'topology': {
    'data': [
      {
        'type': 'MIRROR',
        'status': 'ONLINE',
        'children': [
          {'disk': 'sda', 'status': 'ONLINE'},
          {
            'disk': 'sdd',
            'status': 'ONLINE',
            'stats': {'checksum_errors': errors},
          },
        ],
      },
    ],
    if (spare != null)
      'spare': [
        {'type': 'DISK', 'disk': 'sde', 'status': spare},
      ],
  },
});

void main() {
  test('a disk with errors counts against a pool ZFS calls healthy', () {
    final pool = _tank(errors: 8);
    expect(pool.sound, isTrue);
    expect(pool.clean, isFalse);
    expect(pool.stateWord, 'Has errors');

    final home = storagePoolOfTrueNas(
      pool,
      instanceId: 'nas',
      now: DateTime(2026, 12, 22),
    );
    expect((home.healthy, home.state), (pool.clean, pool.stateWord));
  });

  test('a spare waiting its turn is no trouble, and one that failed is', () {
    expect(_tank(spare: 'AVAIL').clean, isTrue);
    expect(_tank(spare: 'FAULTED').clean, isFalse);
  });

  testWidgets('the Storage tab says it as the Overview does', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          currentSettingsProvider.overrideWith(
            (ref) => settingsWith(
              truenasUrl: 'https://nas.local',
              truenasApiKey: 'key',
            ),
          ),
          truenasVersionProvider.overrideWith((ref) async => null),
          truenasPoolsProvider.overrideWith((ref) async => [_tank(errors: 8)]),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme(),
          home: const TrueNasStorageScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Has errors'), findsOneWidget);
    expect(find.text('Healthy'), findsNothing);
    expect(find.byIcon(Symbols.check_circle_rounded), findsNothing);
  });
}
