@Tags(['catalog'])
library;

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/capability/capability_scope.dart';
import 'package:cupola/core/widgets/app_bottom_sheet.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/data/system_api.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/domain/truenas_settings_form.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_system_config_screens.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_settings_form.dart';

import '../test_helpers/capability_overrides.dart';
import '../test_helpers/settings_scope.dart';
import 'catalog.dart';
import 'truenas_world.dart';

/// A 25.10 General: no `language` key, the certificate read as an object.
const _general = <String, Object?>{
  'timezone': 'Europe/Rome',
  'kbdmap': 'us',
  'ui_port': 80,
  'ui_httpsport': 443,
  'ui_httpsredirect': true,
  'ui_certificate': {'id': 1, 'name': 'Default certificate'},
};

const _zones = {
  'Europe/Rome': 'Europe/Rome',
  'UTC': 'UTC',
  'America/New_York': 'America/New_York',
};

const _layouts = {'us': 'English (US)', 'de': 'German', 'fr': 'French'};

const _certificates = {1: 'Default certificate', 2: 'wildcard.nas.home.arpa'};

/// Answers the General choices, and the config, from the lists above.
class _GeneralBackend extends TrueNasCatalogBackend {
  @override
  Future<dynamic> call(
    String method, [
    List<dynamic> params = const [],
    Duration? timeout,
  ]) async => switch (method) {
    'system.general.config' => _general,
    'system.general.timezone_choices' => _zones,
    'system.general.kbdmap_choices' => _layouts,
    'system.general.ui_certificate_choices' => {
      for (final e in _certificates.entries) '${e.key}': e.value,
    },
    _ => super.call(method, params, timeout),
  };
}

Future<List<Override>> _overrides() async => [
  ...await settingsScopeOverrides(configured: const [ServiceKey.truenas]),
  truenasClientProvider.overrideWithValue(_GeneralBackend()),
  capabilityOverride({trueNasConnectionId: const CapabilityGrant.readWrite()}),
];

/// A server whose zone list does not read: the row keeps its value and says so.
class _FailingZonesBackend extends _GeneralBackend {
  @override
  Future<dynamic> call(
    String method, [
    List<dynamic> params = const [],
    Duration? timeout,
  ]) async => method == 'system.general.timezone_choices'
      ? throw const TrueNasException('no reply')
      : super.call(method, params, timeout);
}

TrueNasSystemApi _api({bool zonesFail = false}) =>
    TrueNasSystemApi(zonesFail ? _FailingZonesBackend() : _GeneralBackend());

/// The General form, as the General screen opens it. Nothing is written: the
/// catalog only draws.
Widget _generalForm({
  Map<String, Object?> initialEdits = const {},
  List<TrueNasFieldError> initialRefusal = const [],
  bool zonesFail = false,
}) => TrueNasSettingsForm(
  title: 'General',
  summary: 'TrueNAS\u00A0· System',
  config: _general,
  sections: trueNasGeneralSections(_general, _api(zonesFail: zonesFail)),
  save: (_) async => null,
  reread: () async => _general,
  invalidate: const [],
  initialEdits: initialEdits,
  initialRefusal: initialRefusal,
);

/// The sheet as it stands open: the page under the modal barrier, and the
/// app's own sheet frame risen from the bottom edge (`AppBottomSheet`, with
/// its title and close), as the other sheet cards draw it.
Widget _open(Widget sheet) => Builder(
  builder: (context) => Stack(
    fit: StackFit.expand,
    children: [
      ColoredBox(color: Theme.of(context).colorScheme.surface),
      // `showModalBottomSheet`'s default barrier.
      const ColoredBox(color: Colors.black54),
      Align(alignment: Alignment.bottomCenter, child: sheet),
    ],
  ),
);

/// The two changes the review sheet draws: the zone, and the certificate
/// (whose consequences name the restart as well).
Widget _review() {
  final fields = [
    for (final section in trueNasGeneralSections(_general, _api()))
      ...section.fields,
  ];
  final changes = settingChanges(
    fields: fields,
    held: _general,
    edited: {'timezone': 'UTC', 'ui_certificate': 2},
  );
  return trueNasPhone(
    _open(
      AppBottomSheet(
        title: 'Apply 2 changes?',
        accent: ServiceKey.truenas.accent,
        showClose: true,
        child: TrueNasChangeReviewSheet(
          changes: changes,
          choices: {
            'timezone': [
              for (final e in _zones.entries) TrueNasChoice(e.key, e.value),
            ],
            'ui_certificate': [
              for (final e in _certificates.entries)
                TrueNasChoice(e.key, e.value),
            ],
          },
          onApply: () {},
          onKeep: () {},
        ),
      ),
    ),
  );
}

void main() {
  catalogCard(
    'TrueNasSettingsForm',
    width: 480,
    overrides: _overrides,
    scenes: [
      CatalogScene(
        'General · the form on a phone: the place and language rows, the '
        'ports read only with their link to TrueNAS, and the bottom action dim '
        'until something changes',
        (_) => trueNasPhone(_generalForm()),
        width: 390,
        height: 844,
      ),
      CatalogScene(
        'General · review of two changes: the zone and the certificate, '
        'their old values struck through, and the certificate consequences '
        'under the rows',
        (_) => _review(),
        width: 390,
        height: 844,
      ),
      CatalogScene(
        'General · a refusal: the keyboard layout refused under its field in '
        'amber, and the one attribute no field claims in the banner',
        (_) => trueNasPhone(
          _generalForm(
            initialEdits: const {'kbdmap': 'de'},
            initialRefusal: const [
              TrueNasFieldError(
                attribute: 'general_settings.kbdmap',
                field: 'kbdmap',
                message: 'Unknown keyboard layout for this build',
              ),
              TrueNasFieldError(
                attribute: 'general_settings.ui_consolemsg',
                field: 'ui_consolemsg',
                message: 'Console messages cannot be shown on this build',
              ),
            ],
          ),
        ),
        width: 390,
        height: 844,
      ),
      CatalogScene(
        'General · the zone list did not read: the zone keeps its value on '
        'the row, read-only, with Could not read the choices from TrueNAS. '
        'and Retry under it',
        (_) => trueNasPhone(_generalForm(zonesFail: true)),
        width: 390,
        height: 844,
      ),
      CatalogScene(
        'Text at 200% · General: the page at twice the reading size; the '
        'rows wrap and the bottom action keeps its full width',
        (_) => trueNasPhone(_generalForm()),
        width: 390,
        height: 844,
        textScale: catalogTextScale,
      ),
    ],
  );
}
