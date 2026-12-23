/// What the registry, the router and the settings say of the four container
/// managers: one family, one set of tabs, four keys.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:cupola/core/capability/audience.dart';
import 'package:cupola/core/capability/role_gate.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/features/onboarding/presentation/widgets/onboarding_walk.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/settings/data/route_knock.dart';
import 'package:cupola/features/settings/data/settings_service.dart';
import 'package:cupola/features/settings/domain/probe_identity.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../../test_helpers/fake_secure_settings_store.dart';
import '../../test_helpers/fixtures.dart';

KnockAnswer _answer(int status, String body) =>
    (status: status, headers: const {}, body: body);

void main() {
  group('the registry', () {
    test('knows the four as one family', () {
      expect(containerManagers, [
        ServiceKey.portainer,
        ServiceKey.dockhand,
        ServiceKey.komodo,
        ServiceKey.arcane,
      ]);
      for (final service in ServiceKey.values) {
        expect(
          service.isContainerManager,
          containerManagers.contains(service),
          reason: service.title,
        );
      }
      for (final service in containerManagers) {
        expect(service.domain, ServiceKey.dockge.domain, reason: service.title);
        expect(serviceTabs[service], [
          ServiceTab.overview,
          ServiceTab.stacks,
          ServiceTab.containers,
        ], reason: service.title);
        expect(service.setupNote, isNotNull, reason: service.title);
        expect(service.walkNote, isNotNull, reason: service.title);
        expect(service.credentialPath, isNotNull, reason: service.title);
      }
    });

    test('a credential inside a sentence has no capital of its own', () {
      expect(
        walkInstruction(ServiceKey.portainer),
        'Enter the address and the access token, then test.',
      );
      expect(ServiceKey.portainer.credentialLabel, 'Access token');
      // An initialism and a name keep theirs.
      expect(ServiceKey.dockhand.credentialInline, 'API token');
      expect(ServiceKey.plex.credentialInline, 'Plex token');
    });

    test('Komodo alone takes a pair', () {
      expect(
        [
          for (final s in containerManagers)
            if (s.takesKeyPair) s,
        ],
        [ServiceKey.komodo],
      );
      expect(ServiceKey.komodo.usesApiKey, isFalse);
      for (final service in containerManagers) {
        if (service == ServiceKey.komodo) continue;
        expect(service.usesApiKey, isTrue, reason: service.title);
      }
    });

    test('no route of one is a route of another', () {
      for (final service in containerManagers) {
        final root = ServiceRoutes.forService(service);
        expect(
          ServiceRoutes.containerStack(service, 'a b/c'),
          '$root/stacks/stack?id=a+b%2Fc',
        );
        expect(
          ServiceRoutes.managedContainer(service, 'c1'),
          '$root/containers/container?name=c1',
        );
        // A container opened from its stack stays in the Stacks tab.
        expect(
          ServiceRoutes.managedContainerLog(service, 'c1', inStacks: true),
          '$root/stacks/container/log?name=c1',
        );
      }
    });

    test('a requester never sees one named', () {
      const gate = RoleGate(audience: Audience.requester);
      for (final service in containerManagers) {
        expect(gate.namesService(service), isFalse, reason: service.title);
      }
    });
  });

  group('who answers', () {
    final own = {
      ServiceKey.portainer: jsonFixture('portainer/system_status.json'),
      ServiceKey.dockhand: jsonFixture('dockhand/auth_session.json'),
      ServiceKey.arcane: jsonFixture('arcane/version.json'),
    };

    test('none of them is taken for another', () {
      for (final MapEntry(key: service, value: body) in own.entries) {
        for (final other in own.keys) {
          expect(
            identifyProbeAnswer(other, body),
            other == service
                ? ProbeIdentity.matches
                : ProbeIdentity.notThisService,
            reason: '${service.title} at ${other.title}\'s address',
          );
        }
      }
    });

    bool knocks(ServiceKey service, KnockAnswer answer) =>
        knockPlanOf(service, 'http://nas.lan')!.answers(answer);

    test('the keyless knock takes its own server and not a hotel\'s page', () {
      const portal = '<html><body>Hotel Wi-Fi</body></html>';
      for (final service in containerManagers) {
        expect(
          knocks(service, _answer(200, portal)),
          isFalse,
          reason: service.title,
        );
      }
      expect(
        knocks(
          ServiceKey.portainer,
          _answer(200, '{"Version":"2.45.6","InstanceID":"x"}'),
        ),
        isTrue,
      );
      expect(
        knocks(
          ServiceKey.dockhand,
          _answer(200, '{"authenticated":false,"authEnabled":false}'),
        ),
        isTrue,
      );
      expect(
        knocks(
          ServiceKey.komodo,
          _answer(200, '<html><head><title>Komodo</title></head></html>'),
        ),
        isTrue,
      );
      expect(
        knocks(ServiceKey.arcane, _answer(200, '{"currentVersion":"v3.4.2"}')),
        isTrue,
      );
    });

    test('Arcane 2 is known by how it says no', () {
      expect(
        knocks(
          ServiceKey.arcane,
          _answer(404, '{"error":"API endpoint not found"}'),
        ),
        isTrue,
      );
      expect(
        knocks(ServiceKey.arcane, _answer(404, '404 page not found')),
        isFalse,
      );
    });
  });

  group('settings', () {
    late SharedPreferences prefs;
    late FakeSecureSettingsStore secureStore;
    late SettingsService settings;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      secureStore = FakeSecureSettingsStore();
      settings = SettingsService(prefs, secureStore);
    });

    test('Komodo\'s pair comes back, its secret kept out of the '
        'preferences', () async {
      await settings.saveSettings(
        (await settings.loadSettings()).copyWithCredentials(
          ServiceKey.komodo,
          url: 'http://vps.lan:9120',
          username: 'K_name',
          password: 'S_secret',
        ),
      );

      expect(await secureStore.read(key: 'secure_komodo_password'), 'S_secret');
      expect(
        prefs.getKeys().map(prefs.get).whereType<String>(),
        isNot(contains('S_secret')),
      );
      final komodo = (await settings.loadSettings()).primaryOf(
        ServiceKey.komodo,
      )!;
      expect((komodo.username, komodo.credential), ('K_name', 'S_secret'));
    });

    test('the other three keep a key where the registry says', () async {
      for (final service in [
        ServiceKey.portainer,
        ServiceKey.dockhand,
        ServiceKey.arcane,
      ]) {
        await settings.saveSettings(
          (await settings.loadSettings()).copyWithService(
            service,
            url: 'http://nas.lan',
            apiKey: 'key of ${service.name}',
          ),
        );
        expect(
          await secureStore.read(key: 'secure_${service.name}_api_key'),
          'key of ${service.name}',
        );
        expect(
          (await settings.loadSettings()).isServiceConfigured(service),
          isTrue,
        );
      }
    });
  });
}
