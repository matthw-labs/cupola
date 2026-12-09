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
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';
import 'package:cupola/features/truenas/domain/truenas_network.dart';
import 'package:cupola/features/truenas/domain/truenas_settings_form.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_network_forms.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_system_config_screens.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_settings_form.dart';

import '../test_helpers/capability_overrides.dart';
import '../test_helpers/settings_scope.dart';
import 'catalog.dart';
import 'truenas_system_world.dart';
import 'truenas_world.dart';

/// The Network page and its two forms, with the address Cupola reaches
/// TrueNAS at set per scene: an address one interface carries (the page's
/// sentence and no name warning), or a name (the name warning).
SettingsModel _settingsAt(String url) => settingsWithServices(const [
  ServiceKey.truenas,
]).copyWithService(ServiceKey.truenas, url: url, apiKey: 'truenas-key');

/// The settings every scene shares, but the address the connection reaches.
/// The provider of the settings is overridden per scene (a provider may be
/// overridden once per container), so the shared list leaves it out.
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
const _byName = 'https://nas.local';

Map<String, Object?> get _config =>
    trueNasNetworkWorld()['network.configuration.config']!
        as Map<String, Object?>;

/// The way out, as the page opens it.
Widget _wayOut() => TrueNasSettingsForm(
  title: 'The way out',
  summary: 'TrueNAS\u00A0· Network',
  sections: trueNasWayOutSections(),
  config: _config,
  save: (_) async => null,
  reread: () async => _config,
  invalidate: const [],
  reviewWarning: trueNasWayOutWarning,
);

/// This machine, reached through [host].
Widget _thisMachine(String host) => TrueNasSettingsForm(
  title: 'This machine',
  summary: 'TrueNAS\u00A0· Network',
  sections: trueNasThisMachineSections(),
  config: _config,
  save: (_) async => null,
  reread: () async => _config,
  invalidate: const [],
  reviewWarning: thisMachineWarning(
    host: host,
    hostname: _config['hostname'] as String?,
    domain: _config['domain'] as String?,
  ),
);

List<TrueNasSettingSection> _wayOutSections() => trueNasWayOutSections();

List<TrueNasSettingSection> _thisMachineSections() =>
    trueNasThisMachineSections();

/// The changes [edited] makes to [sections] against the world's config.
List<TrueNasSettingChange> _changes(
  List<TrueNasSettingSection> sections,
  Map<String, Object?> edited,
) => settingChanges(
  fields: [for (final section in sections) ...section.fields],
  held: _config,
  edited: edited,
);

/// The review sheet over [page], drawn the way the settings-form card draws
/// it: a modal opened by a tap lies off the scene, so the sheet is composed
/// here from its public parts.
Widget _reviewOver(
  Widget page,
  List<TrueNasSettingChange> changes, {
  required String warning,
}) => Stack(
  fit: StackFit.expand,
  children: [
    page,
    const ColoredBox(color: Colors.black54),
    Align(
      alignment: Alignment.bottomCenter,
      child: AppBottomSheet(
        title:
            'Apply ${changes.length} change${changes.length == 1 ? '' : 's'}?',
        accent: ServiceKey.truenas.accent,
        showClose: true,
        child: TrueNasChangeReviewSheet(
          changes: changes,
          choices: const {},
          onApply: () {},
          onKeep: () {},
          warning: warning,
        ),
      ),
    ),
  ],
);

void main() {
  catalogCard(
    'TrueNasNetwork',
    overrides: _shared,
    scenes: [
      CatalogScene(
        'The page on a phone · three sections: This machine (name and '
        'domain), The way out (gateways and the name servers), and the '
        'interfaces, each with its addresses, mode and link state; the '
        'sentence names the address Cupola reaches TrueNAS at',
        (_) => trueNasPhone(trueNasShell(const TrueNasNetworkScreen())),
        width: 390,
        height: 844,
        overrides: [
          trueNasSystemWorldOverride(trueNasNetworkWorld()),
          _reach(_byAddress),
        ],
      ),
      CatalogScene(
        'Text at 200% · the Network page at twice the reading size: the rows '
        'wrap, and the addresses stay whole',
        (_) => trueNasPhone(trueNasShell(const TrueNasNetworkScreen())),
        width: 390,
        height: 844,
        textScale: catalogTextScale,
        overrides: [
          trueNasSystemWorldOverride(trueNasNetworkWorld()),
          _reach(_byAddress),
        ],
      ),
      CatalogScene(
        'The way out · the gateway changed, and the review open: the old '
        'gateway struck through, and the amber warning that TrueNAS applies '
        'this at once and keeps no way back',
        (_) => trueNasPhone(
          _reviewOver(
            _wayOut(),
            _changes(_wayOutSections(), {'ipv4gateway': '192.168.1.254'}),
            warning: trueNasWayOutWarning,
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
        'This machine · reached by its name, the name changed and the review '
        'open: the amber warning names both sentences, the second as Cupola '
        'reaches TrueNAS by this name',
        (_) => trueNasPhone(
          _reviewOver(
            _thisMachine('nas.local'),
            _changes(_thisMachineSections(), {'hostname': 'nas2'}),
            warning: thisMachineWarning(
              host: 'nas.local',
              hostname: 'nas',
              domain: 'local',
            ),
          ),
        ),
        width: 390,
        height: 844,
        overrides: [
          trueNasSystemWorldOverride(trueNasNetworkWorld()),
          _reach(_byName),
        ],
      ),
    ],
  );
}
