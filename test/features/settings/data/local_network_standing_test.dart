import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:cupola/core/platform/local_network_access.dart';
import 'package:cupola/demo/in_demo.dart';
import 'package:cupola/features/settings/data/connection_reach_provider.dart';
import 'package:cupola/features/settings/data/local_network_standing.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/connection_address.dart';
import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';

import '../../../test_helpers/fake_secure_settings_store.dart';

/// Issue 21: on Android 17 Cupola could reach nothing at home, never asked for
/// the permission and blamed the servers. Now it asks as it opens with a
/// connection at home, keeps what the person answered, and says which
/// connections a refusal keeps silent.
const _seerr = ServiceInstance(
  id: 'seerr',
  service: ServiceKey.seerr,
  url: 'http://192.168.1.150:5055',
  credential: 'key',
);
const _radarr = ServiceInstance(
  id: 'radarr',
  service: ServiceKey.radarr,
  url: 'http://nas.local:7878',
  credential: 'key',
  away: ConnectionAddress(url: 'https://radarr.example.net'),
);
const _radarr4k = ServiceInstance(
  id: 'radarr-4k',
  service: ServiceKey.radarr,
  url: 'http://100.64.0.7:7878',
  credential: 'key',
);

/// The connections set up, so one can be added while the app runs.
final _instances = NotifierProvider<_Instances, List<ServiceInstance>>(
  () => _Instances(const []),
);

class _Instances extends Notifier<List<ServiceInstance>> {
  _Instances(this._first);

  final List<ServiceInstance> _first;

  @override
  List<ServiceInstance> build() => _first;

  void add(ServiceInstance instance) => state = [...state, instance];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late List<MethodCall> asked;

  void host(FutureOr<Object?> Function(MethodCall call) answer) {
    asked = [];
    messenger.setMockMethodCallHandler(LocalNetworkPermission.channel, (
      call,
    ) async {
      asked.add(call);
      return answer(call);
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        LocalNetworkPermission.channel,
        null,
      ),
    );
  }

  Future<ProviderContainer> container({
    List<ServiceInstance> instances = const [_seerr],
    bool demo = false,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final store = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(store),
        secureSettingsStoreProvider.overrideWithValue(
          FakeSecureSettingsStore(),
        ),
        _instances.overrideWith(() => _Instances(instances)),
        currentSettingsProvider.overrideWith(
          (ref) => SettingsModel(instances: ref.watch(_instances)),
        ),
        initialActiveInstancesProvider.overrideWithValue(const {}),
        inDemoProvider.overrideWithValue(demo),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  /// The keeper as the app's root holds it: a provider only read is paused,
  /// and hears nothing change.
  LocalNetworkKeeper keep(ProviderContainer container) =>
      container.listen(localNetworkKeeperProvider, (_, _) {}).read();

  LocalNetworkAccess accessOf(ProviderContainer container) =>
      container.read(localNetworkStandingProvider).access;

  tearDown(() => debugDefaultTargetPlatformOverride = null);

  group('on Android', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);

    test('opening with a connection at home asks for the permission', () async {
      host((_) => 'just_granted');
      final app = await container();
      keep(app);
      await pumpEventQueue();

      expect(asked.single.method, 'resolve');
      // Somebody who refused is not asked again on every launch.
      expect((asked.single.arguments as Map)['askAgain'], isFalse);
      expect(accessOf(app), LocalNetworkAccess.justGranted);
      expect(app.read(localNetworkBlockedProvider), isEmpty);
    });

    test('nothing at home, nothing asked', () async {
      host((_) => 'denied');
      final app = await container(instances: const [_radarr4k]);
      keep(app);
      await pumpEventQueue();

      expect(asked, isEmpty);
      expect(app.read(localNetworkBlockedProvider), isEmpty);
    });

    test('the demo asks for nothing', () async {
      host((_) => 'denied');
      final app = await container(demo: true);
      keep(app);
      await pumpEventQueue();

      expect(asked, isEmpty);
    });

    test('a refusal names the connections it keeps silent', () async {
      host((_) => 'denied');
      final app = await container(
        instances: const [_seerr, _radarr, _radarr4k],
      );
      keep(app);
      await pumpEventQueue();

      // The one on Tailscale leaves through a tunnel the permission has no
      // say over.
      expect(app.read(localNetworkBlockedProvider), {'seerr', 'radarr'});
      expect(app.read(localNetworkExplainsProvider(ServiceKey.seerr)), isTrue);
      expect(
        app.read(localNetworkExplainsProvider(ServiceKey.radarr)),
        isFalse,
      );

      // Answering at its address away, a connection needs nothing.
      await app
          .read(connectionRoutesProvider.notifier)
          .set('radarr', ConnectionRoute.away);
      expect(app.read(localNetworkBlockedProvider), {'seerr'});
    });

    test('back on screen the permission is read, never asked', () async {
      var held = 'denied';
      host((_) => held);
      final app = await container();
      final keeper = keep(app);
      await pumpEventQueue();
      expect(accessOf(app), LocalNetworkAccess.denied);

      held = 'granted';
      keeper.onResume();
      await pumpEventQueue();

      expect(asked.map((call) => call.method), ['resolve', 'check']);
      expect(accessOf(app), LocalNetworkAccess.granted);
    });

    test('a connection added behind the dialog is not lost', () async {
      final answer = Completer<String>();
      host((call) => call.method == 'resolve' ? answer.future : 'denied');
      final app = await container();
      keep(app);
      await pumpEventQueue();

      app.read(_instances.notifier).add(_radarr);
      await pumpEventQueue();
      answer.complete('denied');
      await pumpEventQueue();

      expect(app.read(localNetworkBlockedProvider), {'seerr', 'radarr'});
    });
  });

  group("on Apple's systems", () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.iOS);

    test('nothing is asked until a connection stays silent', () async {
      host((_) => 'denied');
      final app = await container();
      final keeper = keep(app);
      await pumpEventQueue();
      expect(asked, isEmpty);

      keeper.onSilence();
      await pumpEventQueue();
      expect(asked.single.method, 'resolve');
      expect(app.read(localNetworkBlockedProvider), {'seerr'});
    });

    test('a refusal no longer seen is taken back', () async {
      // A released Mac app can see a refusal and never a grant.
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      var held = 'denied';
      host((_) => held);
      final app = await container();
      final keeper = keep(app)..onSilence();
      await pumpEventQueue();
      expect(app.read(localNetworkBlockedProvider), {'seerr'});

      held = 'unknown';
      keeper.onResume();
      await pumpEventQueue();
      expect(app.read(localNetworkBlockedProvider), isEmpty);
    });
  });

  test('a platform with no such permission is never asked', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    host((_) => 'denied');
    final app = await container();
    keep(app)
      ..onSilence()
      ..onResume();
    await pumpEventQueue();

    expect(asked, isEmpty);
  });
}
