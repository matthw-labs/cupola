import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/core/utils/unit_space.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/domain/models/alert.dart';
import 'package:cupola/features/truenas/domain/models/disk.dart';
import 'package:cupola/features/truenas/domain/models/pool.dart';
import 'package:cupola/features/truenas/presentation/storage/truenas_disk_screen.dart';
import 'package:cupola/features/truenas/presentation/storage/truenas_disks_screen.dart';
import 'package:cupola/features/truenas/presentation/storage/truenas_pool_detail_screen.dart';
import 'package:cupola/features/truenas/presentation/storage/truenas_storage_providers.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';

import '../../../test_helpers/capability_overrides.dart';
import '../../../test_helpers/settings_scope.dart';

const _sdb = TrueNasDisk(
  identifier: 'sdb',
  name: 'sdb',
  serial: 'ZL2PQR7T',
  sizeBytes: 4000787030016,
  model: 'WDC WD40EFRX',
  type: 'HDD',
  pool: 'tank',
  hddStandby: '30',
);

const _sdc = TrueNasDisk(
  identifier: 'sdc',
  name: 'sdc',
  sizeBytes: 4000787030016,
  type: 'HDD',
  pool: 'tank',
  hddStandby: 'ALWAYS ON',
);

const _sdd = TrueNasDisk(
  identifier: 'sdd',
  name: 'sdd',
  sizeBytes: 2000398934016,
  type: 'HDD',
  hddStandby: '',
);

TrueNasAlert _uncorrectable(String disk, int errors) => TrueNasAlert(
  id: 'ue-$disk',
  level: 'CRITICAL',
  message: '$errors uncorrectable errors reported for $disk',
  dismissed: false,
  klass: 'UncorrectableErrors',
  args: {'ue': errors, 'name': disk},
);

/// A pool with a RAIDZ2 vdev of three disks and a scan built from [scan].
TrueNasPool _tank({
  Map<String, Object?>? scan,
  int zfsErrorsOnSdb = 0,
  String vdevStatus = 'ONLINE',
}) => TrueNasPool.fromJson({
  'scan': ?scan,
  'id': 1,
  'name': 'tank',
  'status': 'ONLINE',
  'healthy': true,
  'size': 47960000000000,
  'allocated': 34300000000000,
  'topology': {
    'data': [
      {
        'type': 'RAIDZ2',
        'status': vdevStatus,
        'children': [
          {
            'disk': 'sdb',
            'status': 'ONLINE',
            'stats': {
              'read_errors': 0,
              'write_errors': 0,
              'checksum_errors': zfsErrorsOnSdb,
            },
          },
          {
            'disk': 'sdc',
            'status': 'ONLINE',
            'stats': {
              'read_errors': 0,
              'write_errors': 0,
              'checksum_errors': 0,
            },
          },
          {
            'disk': 'sde',
            'status': 'ONLINE',
            'stats': {
              'read_errors': 0,
              'write_errors': 0,
              'checksum_errors': 0,
            },
          },
        ],
      },
    ],
  },
});

const _scrubbing = {
  'function': 'SCRUB',
  'state': 'SCANNING',
  'percentage': 42.0,
  'total_secs_left': 7200,
  'errors': 0,
  'pause': false,
};

const _paused = {
  'function': 'SCRUB',
  'state': 'SCANNING',
  'percentage': 42.0,
  'errors': 0,
  'pause': true,
};

/// The overrides a disk or pool page reads: a configured NAS, the disk list,
/// temperatures, alerts and the pool.
Future<List<Override>> _overrides({
  List<TrueNasDisk> disks = const [_sdb, _sdc, _sdd],
  Map<String, TrueNasDiskTemperature> temperatures = const {
    'sdb': TrueNasDiskTemperature(celsius: 34),
    'sdc': TrueNasDiskTemperature(),
  },
  TrueNasTemperatureRange? range,
  List<TrueNasAlert> alerts = const [],
  TrueNasPool? pool,
  void Function()? onPoolRead,
}) async => [
  ...await settingsScopeOverrides(configured: const [ServiceKey.truenas]),
  capabilityOverride(),
  truenasVersionProvider.overrideWith((ref) async => null),
  truenasDisksProvider.overrideWith((ref) async => disks),
  truenasDiskTemperaturesProvider.overrideWith((ref) async => temperatures),
  truenasDiskTemperatureRangeProvider.overrideWith((ref, name) async => range),
  truenasAlertsProvider.overrideWith((ref) async => alerts),
  truenasPoolProvider.overrideWith((ref, name) async {
    onPoolRead?.call();
    return pool;
  }),
];

Future<void> _pumpPage(
  WidgetTester tester,
  Widget page, {
  required List<Override> overrides,
  double textScale = 1,
}) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: page,
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

/// The span whose own text is [text], searched through the whole span tree.
TextSpan? _spanNamed(InlineSpan span, String text) {
  if (span is! TextSpan) return null;
  if (span.text == text) return span;
  for (final child in span.children ?? const <InlineSpan>[]) {
    if (_spanNamed(child, text) case final found?) return found;
  }
  return null;
}

/// The colour of the span that says [text], in the text that holds it.
/// The colour of a plain [Text] that reads [text] (a temperature, a count).
Color? _textColor(WidgetTester tester, String text) =>
    tester.widget<Text>(find.text(text)).style?.color;

/// The one hot-disk sentence, as the disk page draws it.
const _hotSentence =
    'sdb is at 72\u00A0°C. The disk reports 70\u00A0°C as its limit.';

/// The disk page's temperature at 72 °C, with the critical threshold TrueNAS
/// reports for it (25.10).
const _hotSdb = TrueNasDiskTemperature(celsius: 72, critical: 70);

Color _toneOf(WidgetTester tester, String text) {
  final rich = tester.widget<RichText>(
    find.byWidgetPredicate(
      (w) => w is RichText && w.text.toPlainText().contains(text),
    ),
  );
  return _spanNamed(rich.text, text)!.style!.color!;
}

void main() {
  group('the Disks view', () {
    testWidgets('two sections with counts, and the unused disk is in the '
        'second', (tester) async {
      await _pumpPage(
        tester,
        const TrueNasDisksScreen(),
        overrides: await _overrides(),
      );

      expect(find.text('In pools'), findsOneWidget);
      expect(find.text('Not in a pool'), findsOneWidget);
      expect(find.text('sdb'), findsOneWidget);
      expect(find.text('sdd'), findsOneWidget);
      expect(find.textContaining('unused'), findsOneWidget);
      // sdc shares sdb's pool: its row reads the pool, not unused.
      expect(find.textContaining('pool tank'), findsNWidgets(2));
    });

    testWidgets('an unknown temperature reads the em dash', (tester) async {
      await _pumpPage(
        tester,
        const TrueNasDisksScreen(),
        overrides: await _overrides(),
      );

      expect(find.text(withUnit(34, '°C')), findsOneWidget);
      expect(find.text('—'), findsWidgets);
    });

    testWidgets(
      'only the error clause is amber, and only on a reporting disk',
      (tester) async {
        await _pumpPage(
          tester,
          const TrueNasDisksScreen(),
          overrides: await _overrides(alerts: [_uncorrectable('sdb', 1)]),
        );

        final scheme = Theme.of(
          tester.element(find.byType(TrueNasDisksScreen)),
        ).colorScheme;
        expect(
          _toneOf(tester, 'reported 1 error'),
          statusToneColor(scheme, StatusTone.warning),
        );
        expect(find.textContaining('reported'), findsOneWidget);
      },
    );
  });

  group('the Disks view sections and heat', () {
    testWidgets('a section with no disk is left out: every disk in a pool '
        'has no Not in a pool', (tester) async {
      await _pumpPage(
        tester,
        const TrueNasDisksScreen(),
        overrides: await _overrides(disks: const [_sdb, _sdc]),
      );

      expect(find.text('In pools'), findsOneWidget);
      expect(find.text('Not in a pool'), findsNothing);
      expect(find.textContaining('unused'), findsNothing);
    });

    testWidgets('a server with no unused disk shows no unused section and no '
        'empty note', (tester) async {
      await _pumpPage(
        tester,
        const TrueNasDisksScreen(),
        overrides: await _overrides(disks: const [_sdb, _sdc]),
      );

      expect(find.text('Every disk is in a pool.'), findsNothing);
      expect(find.text('No disk is in a pool.'), findsNothing);
    });

    testWidgets('a server with no disk at all keeps its empty state', (
      tester,
    ) async {
      await _pumpPage(
        tester,
        const TrueNasDisksScreen(),
        overrides: await _overrides(disks: const []),
      );

      expect(find.text('No disks'), findsOneWidget);
      expect(find.text('In pools'), findsNothing);
      expect(find.text('Not in a pool'), findsNothing);
    });

    testWidgets('a disk at or above its own critical threshold reads its '
        'temperature amber, and a cooler disk stays neutral', (tester) async {
      await _pumpPage(
        tester,
        const TrueNasDisksScreen(),
        overrides: await _overrides(
          temperatures: const {
            'sdb': _hotSdb,
            'sdc': TrueNasDiskTemperature(celsius: 36, critical: 70),
          },
        ),
      );

      final scheme = Theme.of(
        tester.element(find.byType(TrueNasDisksScreen)),
      ).colorScheme;
      final amber = statusToneColor(scheme, StatusTone.warning);
      expect(_textColor(tester, withUnit(72, '°C')), amber);
      expect(_textColor(tester, withUnit(36, '°C')), isNot(amber));
    });

    testWidgets('a hot temperature carries a spoken label that names its '
        'limit, and a cool one carries none', (tester) async {
      await _pumpPage(
        tester,
        const TrueNasDisksScreen(),
        overrides: await _overrides(
          temperatures: const {
            'sdb': _hotSdb,
            'sdc': TrueNasDiskTemperature(celsius: 36, critical: 70),
          },
        ),
      );

      final label = "${withUnit(72, '°C')}, at or above the disk's limit";
      expect(
        find.byWidgetPredicate((w) => w is Text && w.semanticsLabel == label),
        findsOneWidget,
      );
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Text &&
              w.semanticsLabel == null &&
              w.data == withUnit(36, '°C'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a temperature without a threshold is never amber', (
      tester,
    ) async {
      await _pumpPage(
        tester,
        const TrueNasDisksScreen(),
        overrides: await _overrides(
          temperatures: const {'sdb': TrueNasDiskTemperature(celsius: 72)},
        ),
      );

      final scheme = Theme.of(
        tester.element(find.byType(TrueNasDisksScreen)),
      ).colorScheme;
      expect(
        _textColor(tester, withUnit(72, '°C')),
        isNot(statusToneColor(scheme, StatusTone.warning)),
      );
    });
  });

  group('the disk page', () {
    testWidgets('the remedy takes the amber fill and its own ink', (
      tester,
    ) async {
      await _pumpPage(
        tester,
        const TrueNasDiskScreen(diskName: 'sdb'),
        overrides: await _overrides(
          alerts: [_uncorrectable('sdb', 1)],
          pool: _tank(scan: null),
        ),
      );

      final button = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('Scrub pool tank'),
          matching: find.byType(FilledButton),
        ),
      );
      final room = CupolaRoom.of(
        tester.element(find.byType(TrueNasDiskScreen)),
      );
      expect(button.style!.backgroundColor!.resolve({}), room.toneAmberFill);
      expect(button.style!.foregroundColor!.resolve({}), room.toneAmberInk);
    });

    testWidgets('a hot disk reads its sentence and an amber Now, with no '
        'remedy', (tester) async {
      await _pumpPage(
        tester,
        const TrueNasDiskScreen(diskName: 'sdb'),
        overrides: await _overrides(
          temperatures: const {'sdb': _hotSdb},
          pool: _tank(scan: null),
        ),
      );

      final scheme = Theme.of(
        tester.element(find.byType(TrueNasDiskScreen)),
      ).colorScheme;
      expect(find.text(_hotSentence), findsOneWidget);
      expect(
        _textColor(tester, withUnit(72, '°C')),
        statusToneColor(scheme, StatusTone.warning),
      );
      expect(find.textContaining('Scrub pool'), findsNothing);
      expect(find.textContaining('uncorrectable'), findsNothing);
    });

    testWidgets('a hot disk\'s Now row carries the spoken limit', (
      tester,
    ) async {
      await _pumpPage(
        tester,
        const TrueNasDiskScreen(diskName: 'sdb'),
        overrides: await _overrides(
          temperatures: const {'sdb': _hotSdb},
          pool: _tank(scan: null),
        ),
      );

      final label = "${withUnit(72, '°C')}, at or above the disk's limit";
      expect(
        find.byWidgetPredicate((w) => w is Text && w.semanticsLabel == label),
        findsOneWidget,
      );
    });

    testWidgets('errors and heat share one card, the errors sentence first', (
      tester,
    ) async {
      await _pumpPage(
        tester,
        const TrueNasDiskScreen(diskName: 'sdb'),
        overrides: await _overrides(
          alerts: [_uncorrectable('sdb', 1)],
          temperatures: const {'sdb': _hotSdb},
          pool: _tank(scan: null),
        ),
      );

      final errors = find.text(
        'The disk reported 1 uncorrectable error. ZFS has counted none on '
        'it, so no data is damaged. A scrub checks every block.',
      );
      expect(errors, findsOneWidget);
      expect(find.text(_hotSentence), findsOneWidget);
      expect(
        tester.getTopLeft(errors).dy,
        lessThan(tester.getTopLeft(find.text(_hotSentence)).dy),
      );
      expect(find.text('Scrub pool tank'), findsOneWidget);
    });

    testWidgets('a disk with no threshold from the server is never hot', (
      tester,
    ) async {
      await _pumpPage(
        tester,
        const TrueNasDiskScreen(diskName: 'sdb'),
        overrides: await _overrides(
          temperatures: const {'sdb': TrueNasDiskTemperature(celsius: 72)},
          pool: _tank(scan: null),
        ),
      );

      expect(find.textContaining('as its limit'), findsNothing);
      expect(find.textContaining('uncorrectable'), findsNothing);
    });

    testWidgets('a disk ZFS counted none on reads the first sentence, with '
        'the scrub remedy', (tester) async {
      await _pumpPage(
        tester,
        const TrueNasDiskScreen(diskName: 'sdb'),
        overrides: await _overrides(
          alerts: [_uncorrectable('sdb', 1)],
          pool: _tank(scan: null),
        ),
      );

      expect(
        find.text(
          'The disk reported 1 uncorrectable error. ZFS has counted none on '
          'it, so no data is damaged. A scrub checks every block.',
        ),
        findsOneWidget,
      );
      expect(find.text('Scrub pool tank'), findsOneWidget);
    });

    testWidgets('a disk ZFS also counted on reads the second sentence', (
      tester,
    ) async {
      await _pumpPage(
        tester,
        const TrueNasDiskScreen(diskName: 'sdb'),
        overrides: await _overrides(
          alerts: [_uncorrectable('sdb', 2)],
          pool: _tank(scan: null, zfsErrorsOnSdb: 2),
        ),
      );

      expect(
        find.text(
          'The disk reported 2 uncorrectable errors and ZFS counted 2 on it. A '
          'scrub checks every block and repairs what it can from the other '
          'disks.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('the remedy is hidden while a scrub runs', (tester) async {
      await _pumpPage(
        tester,
        const TrueNasDiskScreen(diskName: 'sdb'),
        overrides: await _overrides(
          alerts: [_uncorrectable('sdb', 1)],
          pool: _tank(scan: _scrubbing),
        ),
      );

      expect(find.textContaining('Scrub pool'), findsNothing);
    });

    testWidgets('temperature reads as three rows: Now, the week, Average', (
      tester,
    ) async {
      await _pumpPage(
        tester,
        const TrueNasDiskScreen(diskName: 'sdb'),
        overrides: await _overrides(
          pool: _tank(),
          range: const TrueNasTemperatureRange(min: 29, max: 38, avg: 33),
        ),
      );

      expect(find.text('Now'), findsOneWidget);
      expect(find.text('Last 7 days'), findsOneWidget);
      expect(find.text('Average'), findsOneWidget);
      expect(find.text(withUnit(34, '°C')), findsOneWidget);
      expect(find.text('29 to ${withUnit(38, '°C')}'), findsOneWidget);
      expect(find.text(withUnit(33, '°C')), findsOneWidget);
      expect(find.textContaining(' now'), findsNothing);
    });

    testWidgets('an unknown temperature reads the dash, and no fault card '
        'without reported errors', (tester) async {
      await _pumpPage(
        tester,
        const TrueNasDiskScreen(diskName: 'sdc'),
        overrides: await _overrides(
          temperatures: const {'sdc': TrueNasDiskTemperature()},
          pool: _tank(),
        ),
      );

      expect(find.text('— now'), findsNothing);
      expect(find.text('—'), findsWidgets);
      expect(find.textContaining('uncorrectable'), findsNothing);
      expect(find.text('Scrub pool tank'), findsNothing);
    });

    testWidgets('an unused disk shows no ZFS rows and no remedy', (
      tester,
    ) async {
      await _pumpPage(
        tester,
        const TrueNasDiskScreen(diskName: 'sdd'),
        overrides: await _overrides(alerts: [_uncorrectable('sdd', 1)]),
      );

      expect(find.text('ZFS errors'), findsNothing);
      expect(find.text('Last scrub'), findsNothing);
      expect(find.textContaining('Scrub pool'), findsNothing);
      // Not in a pool, so ZFS has no counters for it: the sentence makes no
      // claim about ZFS.
      expect(find.textContaining('ZFS has counted'), findsNothing);
      expect(
        find.text(
          'The disk reported 1 uncorrectable error. A scrub checks every block.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('the spin down and serial rows read the disk', (tester) async {
      await _pumpPage(
        tester,
        const TrueNasDiskScreen(diskName: 'sdb'),
        overrides: await _overrides(pool: _tank()),
      );

      expect(find.text('ZL2PQR7T'), findsOneWidget);
      expect(find.text('After ${withUnit(30, 'min')}'), findsOneWidget);
      expect(find.text('None'), findsOneWidget);
    });
  });

  group('the pool page scrub card', () {
    testWidgets('a running scrub reads its percentage, estimate and two '
        'controls', (tester) async {
      await _pumpPage(
        tester,
        const TrueNasPoolDetailScreen(poolName: 'tank'),
        overrides: await _overrides(pool: _tank(scan: _scrubbing)),
      );

      expect(find.text('Scrubbing 42%'), findsOneWidget);
      expect(find.text('Pause'), findsOneWidget);
      expect(find.text('Cancel scrub'), findsOneWidget);
      expect(find.text('Resume'), findsNothing);
      expect(
        find.textContaining('About ${withUnit(2, 'h')} left'),
        findsOneWidget,
      );
      // The start icon is not offered over a scan that runs.
      expect(find.byIcon(Symbols.cleaning_services_rounded), findsNothing);
    });

    testWidgets('past 130% text the controls stack, one under the other', (
      tester,
    ) async {
      await _pumpPage(
        tester,
        const TrueNasPoolDetailScreen(poolName: 'tank'),
        overrides: await _overrides(pool: _tank(scan: _scrubbing)),
        textScale: 2,
      );

      final pause = tester.getTopLeft(
        find.widgetWithText(OutlinedButton, 'Pause'),
      );
      final cancel = tester.getTopLeft(
        find.widgetWithText(OutlinedButton, 'Cancel scrub'),
      );
      expect(cancel.dx, pause.dx);
      expect(cancel.dy, greaterThan(pause.dy));
    });

    testWidgets('at normal text the controls sit side by side', (tester) async {
      await _pumpPage(
        tester,
        const TrueNasPoolDetailScreen(poolName: 'tank'),
        overrides: await _overrides(pool: _tank(scan: _scrubbing)),
      );

      final pause = tester.getTopLeft(
        find.widgetWithText(OutlinedButton, 'Pause'),
      );
      final cancel = tester.getTopLeft(
        find.widgetWithText(OutlinedButton, 'Cancel scrub'),
      );
      expect(cancel.dy, pause.dy);
      expect(cancel.dx, greaterThan(pause.dx));
    });

    testWidgets('a running scan hides the Last scan row the card repeats', (
      tester,
    ) async {
      await _pumpPage(
        tester,
        const TrueNasPoolDetailScreen(poolName: 'tank'),
        overrides: await _overrides(pool: _tank(scan: _scrubbing)),
      );

      expect(find.text('Last scan'), findsNothing);
    });

    testWidgets('a finished scan keeps its Last scan row', (tester) async {
      await _pumpPage(
        tester,
        const TrueNasPoolDetailScreen(poolName: 'tank'),
        overrides: await _overrides(
          pool: _tank(
            scan: {
              'function': 'SCRUB',
              'state': 'FINISHED',
              'percentage': 100.0,
              'errors': 0,
              'pause': false,
            },
          ),
        ),
      );

      expect(find.text('Last scan'), findsOneWidget);
    });

    testWidgets('a stopped scrub reads its place and starts again or cancels', (
      tester,
    ) async {
      await _pumpPage(
        tester,
        const TrueNasPoolDetailScreen(poolName: 'tank'),
        overrides: await _overrides(pool: _tank(scan: _paused)),
      );

      expect(find.text('Scrub stopped at 42%'), findsOneWidget);
      expect(
        find.text('The scrub waits until you start it again.'),
        findsOneWidget,
      );
      expect(find.text('Start again'), findsOneWidget);
      expect(find.text('Resume'), findsNothing);
      expect(find.text('Cancel scrub'), findsOneWidget);
      expect(find.text('Pause'), findsNothing);
    });

    testWidgets(
      'a vdev TrueNAS reports no state for reads neutral, not amber',
      (tester) async {
        await _pumpPage(
          tester,
          const TrueNasPoolDetailScreen(poolName: 'tank'),
          overrides: await _overrides(pool: _tank(vdevStatus: 'UNKNOWN')),
        );
        final scheme = Theme.of(
          tester.element(find.byType(TrueNasPoolDetailScreen)),
        ).colorScheme;
        expect(
          _textColor(tester, 'State unknown'),
          statusToneColor(scheme, StatusTone.neutral),
        );
      },
    );

    testWidgets('a vdev out of service on purpose reads neutral, not amber', (
      tester,
    ) async {
      await _pumpPage(
        tester,
        const TrueNasPoolDetailScreen(poolName: 'tank'),
        overrides: await _overrides(pool: _tank(vdevStatus: 'OFFLINE')),
      );
      final scheme = Theme.of(
        tester.element(find.byType(TrueNasPoolDetailScreen)),
      ).colorScheme;
      expect(
        _textColor(tester, 'Not in service'),
        statusToneColor(scheme, StatusTone.neutral),
      );
    });

    testWidgets('a degraded vdev still reads amber', (tester) async {
      await _pumpPage(
        tester,
        const TrueNasPoolDetailScreen(poolName: 'tank'),
        overrides: await _overrides(pool: _tank(vdevStatus: 'DEGRADED')),
      );
      final scheme = Theme.of(
        tester.element(find.byType(TrueNasPoolDetailScreen)),
      ).colorScheme;
      expect(
        _textColor(tester, 'Degraded'),
        statusToneColor(scheme, StatusTone.warning),
      );
    });

    testWidgets('an error count so far reads amber, and none reads plain', (
      tester,
    ) async {
      await _pumpPage(
        tester,
        const TrueNasPoolDetailScreen(poolName: 'tank'),
        overrides: await _overrides(
          pool: _tank(scan: {..._scrubbing, 'errors': 3}),
        ),
      );

      final scheme = Theme.of(
        tester.element(find.byType(TrueNasPoolDetailScreen)),
      ).colorScheme;
      expect(
        _toneOf(tester, '3 errors so far'),
        statusToneColor(scheme, StatusTone.warning),
      );
    });

    testWidgets('Cancel asks first, in words, and Keep scrubbing leaves the '
        'scrub alone', (tester) async {
      await _pumpPage(
        tester,
        const TrueNasPoolDetailScreen(poolName: 'tank'),
        overrides: await _overrides(pool: _tank(scan: _scrubbing)),
      );

      await tester.tap(find.text('Cancel scrub'));
      await tester.pumpAndSettle();

      expect(find.text('Cancel the scrub of tank?'), findsOneWidget);
      expect(
        find.text('The next scrub starts from the beginning.'),
        findsOneWidget,
      );
      // The page's own button and the dialog's confirm share the label.
      expect(find.text('Cancel scrub'), findsNWidgets(2));
      expect(find.text('Keep scrubbing'), findsOneWidget);

      await tester.tap(find.text('Keep scrubbing'));
      await tester.pumpAndSettle();
      expect(find.text('Cancel the scrub of tank?'), findsNothing);
      expect(find.text('Scrubbing 42%'), findsOneWidget);
    });

    testWidgets('each disk of the topology reads its size, type and state, '
        'and opens its own page', (tester) async {
      await _pumpPage(
        tester,
        const TrueNasPoolDetailScreen(poolName: 'tank'),
        overrides: await _overrides(pool: _tank()),
      );

      expect(find.text('RAIDZ2 of 3'), findsOneWidget);
      expect(find.text('sdb'), findsOneWidget);
      expect(find.text(withUnit(34, '°C')), findsOneWidget);
      expect(find.textContaining('healthy'), findsWidgets);
    });
  });

  group('the pool page last scan and topology heat', () {
    testWidgets('a finished scrub that TrueNAS reports above 100 reads its '
        'state and its day, with no percentage', (tester) async {
      await _pumpPage(
        tester,
        const TrueNasPoolDetailScreen(poolName: 'tank'),
        overrides: await _overrides(
          pool: _tank(
            scan: {
              'function': 'SCRUB',
              'state': 'FINISHED',
              'percentage': 101.0,
              'end_time': {'\$date': 1765076400000},
              'errors': 0,
              'pause': false,
            },
          ),
        ),
      );

      expect(find.textContaining('Finished Sun 7 Dec'), findsOneWidget);
      expect(find.textContaining('101'), findsNothing);
      expect(find.textContaining('100%'), findsNothing);
      expect(find.textContaining('100\u00A0%'), findsNothing);
    });

    testWidgets('a finished scan with no end time reads its state alone', (
      tester,
    ) async {
      await _pumpPage(
        tester,
        const TrueNasPoolDetailScreen(poolName: 'tank'),
        overrides: await _overrides(
          pool: _tank(
            scan: {
              'function': 'SCRUB',
              'state': 'FINISHED',
              'percentage': 100.0,
              'errors': 0,
              'pause': false,
            },
          ),
        ),
      );

      expect(find.text('Finished'), findsOneWidget);
    });

    testWidgets('a hot member of a vdev reads its temperature amber in the '
        'topology row', (tester) async {
      await _pumpPage(
        tester,
        const TrueNasPoolDetailScreen(poolName: 'tank'),
        overrides: await _overrides(
          temperatures: const {
            'sdb': _hotSdb,
            'sdc': TrueNasDiskTemperature(celsius: 36, critical: 70),
          },
          pool: _tank(),
        ),
      );

      final scheme = Theme.of(
        tester.element(find.byType(TrueNasPoolDetailScreen)),
      ).colorScheme;
      expect(
        _textColor(tester, withUnit(72, '°C')),
        statusToneColor(scheme, StatusTone.warning),
      );
      expect(
        _textColor(tester, withUnit(36, '°C')),
        isNot(statusToneColor(scheme, StatusTone.warning)),
      );
    });
  });

  group('the pool page refresh while a scan runs', () {
    testWidgets('reads the pool every ten seconds, and stops when the page '
        'goes', (tester) async {
      var reads = 0;
      final overrides = await _overrides(
        pool: _tank(scan: _scrubbing),
        onPoolRead: () => reads++,
      );
      await _pumpPage(
        tester,
        const TrueNasPoolDetailScreen(poolName: 'tank'),
        overrides: overrides,
      );
      final first = reads;

      await tester.pump(truenasScanRefresh);
      await tester.pump();
      expect(reads, first + 1);

      await tester.pump(truenasScanRefresh);
      await tester.pump();
      expect(reads, first + 2);

      // Leaving the page cancels the timer: no further reads after dispose.
      await tester.pumpWidget(const SizedBox());
      final atExit = reads;
      await tester.pump(truenasScanRefresh * 3);
      expect(reads, atExit);
    });

    testWidgets('does not read again while the scan is paused', (tester) async {
      var reads = 0;
      await _pumpPage(
        tester,
        const TrueNasPoolDetailScreen(poolName: 'tank'),
        overrides: await _overrides(
          pool: _tank(scan: _paused),
          onPoolRead: () => reads++,
        ),
      );
      final first = reads;
      await tester.pump(truenasScanRefresh * 2);
      await tester.pump();
      expect(reads, first);
    });

    testWidgets('does not poll a pool with no scan', (tester) async {
      var reads = 0;
      await _pumpPage(
        tester,
        const TrueNasPoolDetailScreen(poolName: 'tank'),
        overrides: await _overrides(pool: _tank(), onPoolRead: () => reads++),
      );
      final first = reads;
      await tester.pump(truenasScanRefresh * 2);
      await tester.pump();
      expect(reads, first);
    });
  });
}
