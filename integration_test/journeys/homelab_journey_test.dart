/// The homelab, on a phone: Proxmox, the four container managers and Deluge,
/// as the app draws them out of real servers.
///
/// The house is `homelab` (`test/e2e/testlab/homelab.py`):
///
/// ~~~bash
/// python3 test/e2e/testlab/testlab.py --house homelab journeys
/// ~~~
///
/// The e2e tests of the house hold what each client reads and writes. These
/// hold what a person sees: that every tab of the six draws the house and not
/// an error, and that a command given from a page does what the page says.
@Tags(['e2e'])
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/router.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/features/proxmox/domain/pve_access.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';
import 'package:cupola/main.dart' as cupola;

import '../../test/test_helpers/reel_finders.dart';
import '../../test/test_helpers/testlab_host.dart';
import 'testlab_journey_harness.dart';

/// What each tab must draw, by a line only the house can have put there.
const _drawn = <ServiceKey, Map<ServiceTab, String>>{
  ServiceKey.proxmox: {
    ServiceTab.overview: 'pve',
    ServiceTab.guests: 'home-assistant',
    ServiceTab.storage: 'tank',
    ServiceTab.backups: 'Every night',
    ServiceTab.tasks: 'old-nas',
    ServiceTab.system: 'pve',
  },
  ServiceKey.portainer: {
    ServiceTab.overview: 'photos',
    ServiceTab.stacks: 'paperless',
    ServiceTab.containers: 'arcane-2',
  },
  ServiceKey.dockhand: {
    ServiceTab.overview: 'photos',
    ServiceTab.stacks: 'recipes',
    ServiceTab.containers: 'arcane-2',
  },
  ServiceKey.komodo: {
    ServiceTab.overview: 'photos',
    ServiceTab.stacks: 'monitoring',
    ServiceTab.containers: 'arcane-2',
  },
  ServiceKey.arcane: {
    ServiceTab.overview: 'photos',
    ServiceTab.stacks: 'finance',
    ServiceTab.containers: 'arcane-2',
  },
  ServiceKey.deluge: {
    ServiceTab.overview: 'family-videos-backup.tar',
    ServiceTab.queue: 'debian-13.2-netinst.iso',
    ServiceTab.labels: 'linux',
    ServiceTab.session: 'Session',
  },
};

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  for (final MapEntry(key: service, value: tabs) in _drawn.entries) {
    testWidgets('${service.title}: every tab draws the house', (tester) async {
      final app = await _Homelab.open(tester);
      expect(tabs.keys, unorderedEquals(tabsFor(service)!));
      for (final MapEntry(key: tab, value: line) in tabs.entries) {
        await app.go('${ServiceRoutes.forService(service)}/${tab.segment}');
        await app.reach(line);
        for (final wrong in ['Could not', "didn't answer", 'Unauthorized']) {
          expect(
            app.surface.drawsPart(wrong),
            isFalse,
            reason: '${tab.segment}: ${app.surface.texts().join(' | ')}',
          );
        }
      }
    });
  }

  testWidgets('Komodo: a stack is stopped and started from its page', (
    tester,
  ) async {
    final app = await _Homelab.open(tester);
    await app.go('${ServiceRoutes.forService(ServiceKey.komodo)}/stacks');
    await app.press('monitoring');
    await app.press('Stop');
    // It knows two hosts, so it says which of them.
    await app.surface.seePart('Stop monitoring on docker-host?');
    await app.press('Stop stack');
    await app.surface.seePart('Stopped monitoring');
    await app.press('Start');
    await app.surface.seePart('Started monitoring');
  });

  testWidgets('Proxmox: a guest starts only once Cupola is allowed to', (
    tester,
  ) async {
    final app = await _Homelab.open(tester);
    await app.go(ServiceRoutes.proxmoxGuest(201));
    await app.surface.seePart('print-server');
    expect(
      app.container.read(pveControlProvider(app.idOf(ServiceKey.proxmox))),
      PveControl.look,
    );
    await app.container
        .read(pveControlProvider(app.idOf(ServiceKey.proxmox)).notifier)
        .allow(PveControl.operate);
    await settle(tester, const Duration(seconds: 2));
    await app.press('Start');
    // Its other commands wait for the one under way to end, which this says.
    await app.surface.seePart('print-server started');
    expect(await app.stateOf(201), 'running');
    await app.press('Shut down');
    await app.surface.see('Shut down container?');
    await app.press('Shut down container');
    await app.surface.see('Start');
    expect(await app.stateOf(201), 'stopped');
  });
}

class _Homelab {
  _Homelab._(this.tester, this.container) : surface = LabSurface(tester);

  static Future<_Homelab> open(WidgetTester tester) async {
    final lab = LabCredentials.load();
    var settings = const SettingsModel();
    for (final service in _drawn.keys) {
      final name = 'CUPOLA_TESTLAB_${service.name.toUpperCase()}';
      final secure =
          service == ServiceKey.proxmox || service == ServiceKey.portainer;
      final port = service == ServiceKey.portainer ? 9443 : service.defaultPort;
      final url = '${secure ? 'https' : 'http'}://$labHost:$port';
      settings = settings.copyWithInstance(
        ServiceInstance(
          id: ServiceInstance.primaryIdFor(service),
          service: service,
          url: url,
          username: lab.optional('${name}_USERNAME') ?? '',
          credential:
              lab.optional('${name}_API_KEY') ??
              lab.require('${name}_PASSWORD'),
        ),
      );
      if (secure) {
        settings = settings.copyWithTrustedCertificate(
          url: url,
          fingerprint: lab.require('${name}_CERT_FINGERPRINT'),
        );
      }
    }
    final container = ProviderContainer(
      overrides: await labAppOverrides((_) => settings),
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const cupola.CupolaApp(),
      ),
    );
    addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
    await settle(tester, const Duration(seconds: 2));
    return _Homelab._(tester, container);
  }

  final WidgetTester tester;
  final ProviderContainer container;
  final LabSurface surface;

  String idOf(ServiceKey service) => ServiceInstance.primaryIdFor(service);

  /// What Proxmox says of the container [vmid], whatever the page says.
  Future<String> stateOf(int vmid) async {
    final row = await container
        .read(pveClientProvider)
        .read('/nodes/pve/lxc/$vmid/status/current');
    return (row! as Map)['status'] as String;
  }

  Future<void> go(String location) async {
    container.read(routerProvider).go(location);
    await settle(tester, const Duration(seconds: 2));
  }

  /// Waits for [line], and goes down the page for it when it is further.
  Future<void> reach(String line) async {
    for (var i = 0; i < 12; i++) {
      if (surface.drawsPart(line)) return;
      if (i > 2) {
        await tester.drag(
          find.byType(Scrollable).last,
          const Offset(0, -350),
          warnIfMissed: false,
        );
      }
      await settle(tester, const Duration(milliseconds: 700));
    }
    fail('no "$line"; the surface drew: ${surface.texts().join(' | ')}');
  }

  /// Taps the control that reads [label], once it is there.
  Future<void> press(String label) async {
    await surface.waitFor(
      findLine(label),
      reason: 'no "$label"; it drew: ${surface.texts().join(' | ')}',
    );
    await tester.ensureVisible(findLine(label).last);
    await settle(tester, const Duration(milliseconds: 300));
    await tester.tap(findLine(label).last);
    await settle(tester, const Duration(seconds: 1));
  }
}
