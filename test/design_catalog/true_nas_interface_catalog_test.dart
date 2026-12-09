@Tags(['catalog'])
library;

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/capability/capability_scope.dart';
import 'package:cupola/core/network/host_reach.dart';
import 'package:cupola/core/widgets/app_bottom_sheet.dart';
import 'package:cupola/features/onboarding/data/onboarding_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';
import 'package:cupola/features/truenas/domain/truenas_interface.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_interface_page.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_interface_trial.dart';

import '../test_helpers/capability_overrides.dart';
import '../test_helpers/settings_scope.dart';
import 'catalog.dart';
import 'truenas_system_world.dart';
import 'truenas_world.dart';

/// A trial state the catalog shows as it is: the notifier answers it and does
/// nothing else.
class _FixedTrial extends TrueNasInterfaceTrial {
  _FixedTrial(this._fixed);
  final TrueNasTrial _fixed;

  @override
  TrueNasTrial build() => _fixed;

  /// The page polls while it is on screen; a shown state must not move on
  /// its own, and a scene has no address to probe.
  @override
  Future<void> poll() async {}

  @override
  Future<void> attach() async {}
}

Override _trial(TrueNasTrial state) =>
    truenasInterfaceTrialProvider.overrideWith(() => _FixedTrial(state));

SettingsModel _settingsAt(String url) => settingsWithServices(const [
  ServiceKey.truenas,
  ServiceKey.radarr,
  ServiceKey.sonarr,
]).copyWithService(ServiceKey.truenas, url: url, apiKey: 'truenas-key');

Future<List<Override>> _shared() async {
  final scope = await settingsScope(configured: const [ServiceKey.truenas]);
  return [
    sharedPreferencesProvider.overrideWith((ref) => scope.prefs),
    secureSettingsStoreProvider.overrideWith((ref) => scope.secureStore),
    initialOnboardingCompletedProvider.overrideWith((ref) => true),
    hostReachProvider.overrideWithValue((_) async => false),
    capabilityOverride({
      trueNasConnectionId: const CapabilityGrant.readWrite(),
    }),
  ];
}

Override _reach(String url) =>
    initialSettingsProvider.overrideWith((ref) => _settingsAt(url));

const _byAddress = 'https://192.168.1.10';

/// The trial over enp3s0, moving TrueNAS from 192.168.1.10 to 192.168.1.30.
final _run = TrialRun(
  interfaceName: 'enp3s0',
  oldHost: '192.168.1.10',
  newHost: '192.168.1.30',
  path: TrialPath.moved,
  sentAt: DateTime.now(),
);

/// The interface page, in the phone frame of the TrueNAS shell.
Widget _page() => trueNasPhone(
  trueNasShell(const TrueNasInterfacePage(interfaceName: 'enp3s0')),
);

/// The page with a review open over it, drawn the way the settings-form card
/// draws a sheet: a modal opened by a tap lies off the scene, so the sheet is
/// composed here from its public parts.
Widget _sheetOver(Widget page, String title, Widget child) => Stack(
  fit: StackFit.expand,
  children: [
    page,
    const ColoredBox(color: Colors.black54),
    Align(
      alignment: Alignment.bottomCenter,
      child: AppBottomSheet(
        title: title,
        accent: ServiceKey.truenas.accent,
        showClose: true,
        child: child,
      ),
    ),
  ],
);

final _services = [
  const ServiceInstance(
    id: 'radarr',
    service: ServiceKey.radarr,
    url: 'https://192.168.1.10:7878',
    credential: 'r',
  ),
  const ServiceInstance(
    id: 'sonarr',
    service: ServiceKey.sonarr,
    url: 'https://192.168.1.10:8989',
    credential: 's',
  ),
];

void main() {
  catalogCard(
    'TrueNasInterface',
    overrides: _shared,
    scenes: [
      CatalogScene(
        'The interface page on a phone · enp3s0 with its address and DHCP '
        'off, the IPv6 address and the MTU read only, each with Change in '
        'TrueNAS',
        (_) => _page(),
        width: 390,
        height: 844,
        overrides: [
          trueNasSystemWorldOverride(trueNasNetworkWorld()),
          _reach(_byAddress),
        ],
      ),
      CatalogScene(
        'The review of a new address · Try the new settings on enp3s0, the '
        'old address struck through, and the blue line that says TrueNAS '
        'tries it for 60 seconds',
        (_) => trueNasPhone(
          _sheetOver(
            _page(),
            'Try the new settings on enp3s0?',
            TrueNasInterfaceReviewSheet(
              changes: const [
                ('Address', '192.168.1.10/24', '192.168.1.30/24'),
              ],
              info: trialInfoLine(
                newHost: '192.168.1.30',
                oldHost: '192.168.1.10',
                path: TrialPath.moved,
              ),
              onTry: () {},
              onKeep: () {},
            ),
          ),
        ),
        width: 390,
        height: 844,
        overrides: [
          trueNasSystemWorldOverride(trueNasNetworkWorld()),
          _reach(_byAddress),
        ],
      ),
      CatalogScene(
        'Reached · Cupola reached TrueNAS at 192.168.1.30, with Keep these '
        'settings and Go back now, and the countdown on TrueNAS\'s seconds',
        (_) => _page(),
        width: 390,
        height: 844,
        overrides: [
          trueNasSystemWorldOverride(trueNasNetworkWorld()),
          _reach(_byAddress),
          _trial(TrialReached(_run, remaining: 42, answeredAt: DateTime.now())),
        ],
      ),
      CatalogScene(
        'Not reached · amber: Cupola can\'t reach TrueNAS at 192.168.1.30, '
        'the countdown from this machine\'s clock, and nothing to press',
        (_) => _page(),
        width: 390,
        height: 844,
        overrides: [
          trueNasSystemWorldOverride(trueNasNetworkWorld()),
          _reach(_byAddress),
          _trial(TrialNotReached(_run)),
        ],
      ),
      CatalogScene(
        'The review of a change on another interface · Try the new settings '
        'on enp2s0, and the blue line that says Cupola reaches TrueNAS at '
        '192.168.1.10, which this change does not touch',
        (_) => trueNasPhone(
          _sheetOver(
            _page(),
            'Try the new settings on enp2s0?',
            TrueNasInterfaceReviewSheet(
              changes: const [('Address', 'No address', '192.168.1.60/24')],
              info: trialInfoLine(
                newHost: '192.168.1.10',
                oldHost: '192.168.1.10',
                path: TrialPath.untouched,
              ),
              onTry: () {},
              onKeep: () {},
            ),
          ),
        ),
        width: 390,
        height: 844,
        overrides: [
          trueNasSystemWorldOverride(trueNasNetworkWorld()),
          _reach(_byAddress),
        ],
      ),
      CatalogScene(
        'after Go back now: the old settings, the switch back as TrueNAS holds '
        'it, and the blue line',
        (_) => _page(),
        width: 390,
        height: 844,
        overrides: [
          trueNasSystemWorldOverride(trueNasNetworkWorld()),
          _reach(_byAddress),
          _trial(
            const TrialIdle(
              notice: TrueNasInterfaceTrial.wentBackNotice,
              reverted: true,
            ),
          ),
        ],
      ),
      CatalogScene(
        'The other services · Move them to 192.168.1.30, with each service at '
        'the old address ticked, and Not now',
        (_) => trueNasPhone(
          _sheetOver(
            _page(),
            'Other services on 192.168.1.10',
            TrueNasMoveServicesSheet(
              newHost: '192.168.1.30',
              services: _services,
              onMove: (_) {},
              onNotNow: () {},
            ),
          ),
        ),
        width: 390,
        height: 844,
        overrides: [
          trueNasSystemWorldOverride(trueNasNetworkWorld()),
          _reach(_byAddress),
        ],
      ),
      CatalogScene(
        'Text at 200% · the interface page at twice the reading size: the '
        'address and the read-only rows wrap, and nothing is cut',
        (_) => _page(),
        width: 390,
        height: 844,
        textScale: catalogTextScale,
        overrides: [
          trueNasSystemWorldOverride(trueNasNetworkWorld()),
          _reach(_byAddress),
        ],
      ),
    ],
  );
}
