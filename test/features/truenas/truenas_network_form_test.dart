import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/features/truenas/data/network_api.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/domain/truenas_network.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_network_forms.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_settings_form.dart';

import '../../design_catalog/truenas_system_world.dart';
import '../../test_helpers/settings_scope.dart';

/// Answers the network config from a map that a save writes into, the way
/// TrueNAS does, and records every `network.configuration.update` argument.
/// A save with [refusal] set is refused with those field errors instead.
class _NetworkBackend extends TrueNasSystemCatalogBackend {
  _NetworkBackend({this.refusal = const []})
    : config = Map<String, Object?>.of(
        trueNasNetworkWorld()['network.configuration.config']!
            as Map<String, Object?>,
      ),
      super(trueNasNetworkWorld());

  final Map<String, Object?> config;
  final List<TrueNasFieldError> refusal;
  final List<Map<String, Object?>> updates = [];

  @override
  Future<dynamic> call(
    String method, [
    List<dynamic> params = const [],
    Duration? timeout,
  ]) async {
    if (method == 'network.configuration.config') {
      return Map<String, Object?>.of(config);
    }
    if (method == 'network.configuration.update') {
      final patch = params.first as Map<String, Object?>;
      if (refusal.isNotEmpty) {
        throw TrueNasRpcException('[EINVAL] refused', fieldErrors: refusal);
      }
      updates.add(patch);
      config.addAll(patch);
      return null;
    }
    return super.call(method, params, timeout);
  }
}

/// Opens [form] from a plain page, so a saved form can pop back to it.
Future<void> _pumpForm(
  WidgetTester tester,
  _NetworkBackend backend,
  TrueNasSettingsForm Function(TrueNasNetworkApi api) form,
) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final overrides = await settingsScopeOverrides();
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => form(TrueNasNetworkApi(backend)),
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

Finder _button(String label) => find.widgetWithText(FilledButton, label);

/// Taps the form's review action, which reads [label] (`Review 2 changes`).
Future<void> _review(WidgetTester tester, String label) async {
  await tester.tap(_button(label));
  await tester.pumpAndSettle();
}

Future<void> _enter(WidgetTester tester, String label, String value) async {
  await tester.enterText(find.widgetWithText(TextField, label), value);
  await tester.pumpAndSettle();
}

/// Confirms the review sheet with its apply action, [label] (`Apply 1 change`).
Future<void> _apply(WidgetTester tester, String label) async {
  await tester.tap(find.widgetWithText(FilledButton, label));
  await tester.pumpAndSettle();
}

TrueNasSettingsForm _thisMachine(TrueNasNetworkApi api, {String? host}) =>
    trueNasThisMachineForm(
      config: const {
        'hostname': 'nas',
        'domain': 'local',
        'ipv4gateway': '192.168.1.1',
        'nameserver1': '192.168.1.1',
        'nameserver2': '1.1.1.1',
        'nameserver3': '',
      },
      api: api,
      host: host,
    );

TrueNasSettingsForm _wayOut(TrueNasNetworkApi api) => trueNasWayOutForm(
  config: const {
    'hostname': 'nas',
    'domain': 'local',
    'ipv4gateway': '192.168.1.1',
    'ipv6gateway': 'fe80::1',
    'nameserver1': '192.168.1.1',
    'nameserver2': '1.1.1.1',
    'nameserver3': '',
  },
  api: api,
);

void main() {
  group('saving', () {
    testWidgets('a changed domain sends that key alone', (tester) async {
      final backend = _NetworkBackend();
      await _pumpForm(tester, backend, _thisMachine);

      await _enter(tester, 'Domain', 'lab');
      await _review(tester, 'Review 1 change');
      await _apply(tester, 'Apply 1 change');

      expect(backend.updates, [
        {'domain': 'lab'},
      ]);
    });

    testWidgets('a cleared domain is sent as the empty string, not null', (
      tester,
    ) async {
      final backend = _NetworkBackend();
      await _pumpForm(tester, backend, _thisMachine);

      await _enter(tester, 'Domain', '');
      await _review(tester, 'Review 1 change');
      await _apply(tester, 'Apply 1 change');

      expect(backend.updates, [
        {'domain': ''},
      ]);
    });

    testWidgets('a changed gateway and a cleared second server, nothing else', (
      tester,
    ) async {
      final backend = _NetworkBackend();
      await _pumpForm(tester, backend, _wayOut);

      await _enter(tester, 'Gateway', '192.168.1.254');
      await _enter(tester, 'Name server 2', '');
      await _review(tester, 'Review 2 changes');
      await _apply(tester, 'Apply 2 changes');

      expect(backend.updates, [
        {'ipv4gateway': '192.168.1.254', 'nameserver2': ''},
      ]);
    });

    testWidgets('a NAS on DHCP, with no gateway and no name servers, saves '
        'a change and keeps them empty', (tester) async {
      final backend = _NetworkBackend();
      await _pumpForm(
        tester,
        backend,
        (api) => trueNasWayOutForm(
          config: const {
            'hostname': 'nas',
            'domain': 'local',
            'ipv4gateway': '',
            'ipv6gateway': '',
            'nameserver1': '',
            'nameserver2': '',
            'nameserver3': '',
          },
          api: api,
        ),
      );

      await _enter(tester, 'Name server 2', '9.9.9.9');
      await _review(tester, 'Review 1 change');
      await _apply(tester, 'Apply 1 change');

      expect(backend.updates, [
        {'nameserver2': '9.9.9.9'},
      ]);
    });

    testWidgets('a cleared gateway is sent as the empty string', (
      tester,
    ) async {
      final backend = _NetworkBackend();
      await _pumpForm(tester, backend, _wayOut);

      await _enter(tester, 'Gateway', '');
      await _review(tester, 'Review 1 change');
      await _apply(tester, 'Apply 1 change');

      expect(backend.updates, [
        {'ipv4gateway': ''},
      ]);
    });

    testWidgets('a required name cannot be emptied', (tester) async {
      final backend = _NetworkBackend();
      await _pumpForm(tester, backend, _thisMachine);

      await _enter(tester, 'Name', '');

      expect(find.text('Required'), findsOneWidget);
      expect(_button('Review changes'), findsOneWidget);
    });
  });

  group('refusals', () {
    testWidgets('a gateway refusal lands under the Gateway field', (
      tester,
    ) async {
      await _pumpForm(
        tester,
        _NetworkBackend(
          refusal: const [
            TrueNasFieldError(
              attribute: 'network_configuration_update.ipv4gateway',
              field: 'ipv4gateway',
              message: 'Gateway is not on a local network',
            ),
          ],
        ),
        _wayOut,
      );
      await _enter(tester, 'Gateway', '10.0.0.1');
      await _review(tester, 'Review 1 change');
      await _apply(tester, 'Apply 1 change');

      expect(find.text('Gateway is not on a local network'), findsOneWidget);
      expect(find.text('TrueNAS refused the changes:'), findsNothing);
    });

    testWidgets(
      'a name server refusal lands under its field, past the wrapper',
      (tester) async {
        await _pumpForm(
          tester,
          _NetworkBackend(
            refusal: const [
              TrueNasFieldError(
                attribute: 'global_configuration_update.nameserver1',
                field: 'nameserver1',
                message: 'Nameserver is a loopback address',
              ),
            ],
          ),
          _wayOut,
        );
        await _enter(tester, 'Name server 1', '127.0.0.1');
        await _review(tester, 'Review 1 change');
        await _apply(tester, 'Apply 1 change');

        expect(find.text('Nameserver is a loopback address'), findsOneWidget);
      },
    );

    test('the matcher maps a wrapped attribute onto its bare field', () {
      const error = TrueNasFieldError(
        attribute: 'global_configuration_update.nameserver1',
        field: 'nameserver1',
        message: 'x',
      );
      expect(fieldErrorFor([error], 'nameserver1'), same(error));
      expect(fieldErrorFor([error], 'nameserver2'), isNull);
    });
  });

  group('the review warning', () {
    Color amber(WidgetTester tester) => statusToneColor(
      Theme.of(
        tester.element(find.byType(TrueNasChangeReviewSheet)),
      ).colorScheme,
      StatusTone.warning,
    );

    testWidgets('the way out names the consequence in amber', (tester) async {
      await _pumpForm(tester, _NetworkBackend(), _wayOut);
      await _enter(tester, 'Gateway', '192.168.1.254');
      await _review(tester, 'Review 1 change');

      expect(find.text(trueNasWayOutWarning), findsOneWidget);
      final icon = tester.widget<Icon>(
        find.byIcon(Symbols.warning_amber_rounded),
      );
      expect(icon.color, amber(tester));
    });

    testWidgets('a name reached by address warns with one sentence', (
      tester,
    ) async {
      await _pumpForm(
        tester,
        _NetworkBackend(),
        (api) => _thisMachine(api, host: '192.168.1.10'),
      );
      await _enter(tester, 'Name', 'nas2');
      await _review(tester, 'Review 1 change');

      expect(find.text(trueNasAppliesAtOnce), findsOneWidget);
      expect(
        find.textContaining('Cupola reaches TrueNAS by this name'),
        findsNothing,
      );
    });

    testWidgets('a name reached by the current name adds the name sentence', (
      tester,
    ) async {
      await _pumpForm(
        tester,
        _NetworkBackend(),
        (api) => _thisMachine(api, host: 'nas.local'),
      );
      await _enter(tester, 'Name', 'nas2');
      await _review(tester, 'Review 1 change');

      expect(
        find.text('$trueNasAppliesAtOnce $trueNasNameWarning'),
        findsOneWidget,
      );
      final icon = tester.widget<Icon>(
        find.byIcon(Symbols.warning_amber_rounded),
      );
      expect(icon.color, amber(tester));
    });

    testWidgets('a name reached by another name does not warn about it', (
      tester,
    ) async {
      await _pumpForm(
        tester,
        _NetworkBackend(),
        (api) => _thisMachine(api, host: 'other.local'),
      );
      await _enter(tester, 'Name', 'nas2');
      await _review(tester, 'Review 1 change');

      expect(find.text(trueNasAppliesAtOnce), findsOneWidget);
      expect(
        find.textContaining('Cupola reaches TrueNAS by this name'),
        findsNothing,
      );
    });
  });
}
