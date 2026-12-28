/// The road away from home: I-21.
///
/// The world: Radarr behind two listeners of the fault layer, one the app
/// reaches at home and one it reaches away from home. On a lab with a tailnet
/// address the second is at that address, so the two roads cross two networks;
/// on one without, they differ by their port alone and the journey still holds.
/// "Leaving home" is the listener at home that stops answering, which is all
/// the app ever learns of it: it reads no Wi-Fi name and no location.
///
/// What this proves:
///
/// - With both roads open the app stays at home, moves to the address
///   away when home stops answering, reads the library there without a word of
///   failure, and comes back when home answers again.
/// - A connection whose only address is the one away works like any
///   other, and is never said to be away: it has no home to be away from.
@Tags(['e2e'])
@Timeout(Duration(minutes: 10))
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/features/settings/data/connection_reach_provider.dart';
import 'package:cupola/features/settings/domain/connection_address.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import 'testlab_journey_harness.dart';

/// Puts the app in the background and back, which is when a phone that has
/// changed place asks again where it is.
Future<void> leaveAndReturn(WidgetTester tester) async {
  for (final state in const [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
  await settle(tester, const Duration(seconds: 3));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> readsTheLibrary(WidgetTester tester, LabApp app) async {
    await app.go(tester, ServiceRoutes.radarrOverview);
    await app.surface.see('Recently added');
    expect(app.surface.drawsPart('did not answer'), isFalse);
  }

  testWidgets('I-21 · out of the house and back, without a word of failure', (
    tester,
  ) async {
    IntegrationTestWidgetsFlutterBinding.instance.framePolicy =
        LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
    await overlookingFluttersFault(() async {
      final app = await LabApp.asOperator(
        tester,
        services: const {ServiceKey.radarr},
        away: const {ServiceKey.radarr},
      );
      addTearDown(() => app.command(['fault', 'radarr', 'clear']));
      ConnectionRoute? route() =>
          app.container.read(connectionRoutesProvider)['radarr'];

      // Both answer: home wins, on its second look at the latest when a phone
      // busy drawing its first frames missed the first.
      await app.go(tester, ServiceRoutes.settings);
      await app.surface.see('At home');
      await readsTheLibrary(tester, app);
      expect(route(), isNull);

      await app.command(['fault', 'radarr', 'down']);
      await leaveAndReturn(tester);
      await app.go(tester, ServiceRoutes.settings);
      await app.surface.see('Away');
      expect(route(), ConnectionRoute.away);
      await readsTheLibrary(tester, app);

      await app.command(['fault', 'radarr', 'clear']);
      await leaveAndReturn(tester);
      await app.go(tester, ServiceRoutes.settings);
      await app.surface.see('At home');
      expect(route(), isNull);
      await readsTheLibrary(tester, app);
    });
  });

  testWidgets('I-21 · one address for everywhere, and it is the one away', (
    tester,
  ) async {
    IntegrationTestWidgetsFlutterBinding.instance.framePolicy =
        LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
    await overlookingFluttersFault(() async {
      final app = await LabApp.asOperator(
        tester,
        services: const {ServiceKey.radarr},
        onlyAway: const {ServiceKey.radarr},
      );
      addTearDown(() => app.command(['fault', 'radarr', 'clear']));

      // The road at home is closed: an answer can only come from the other one.
      await app.command(['fault', 'radarr', 'down']);
      await readsTheLibrary(tester, app);
      await app.go(tester, ServiceRoutes.settings);
      await app.surface.seePart('1 set up');
      expect(app.surface.draws('Away'), isFalse);
      expect(app.surface.draws('At home'), isFalse);
    });
  });
}
