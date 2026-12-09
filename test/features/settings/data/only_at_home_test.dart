import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:cupola/core/api/api_client.dart';
import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/features/services/domain/service_summary.dart';
import 'package:cupola/features/services/presentation/services_provider.dart';
import 'package:cupola/features/settings/data/connection_reach_provider.dart';
import 'package:cupola/features/settings/data/service_connection_provider.dart';
import 'package:cupola/features/settings/data/service_verification.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/connection_address.dart';
import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';

import '../../../test_helpers/fake_secure_settings_store.dart';

/// Away from home, a connection whose one address can only be on the local
/// network is not asked: it reads `Only at home`, neutral (Q1, 13/10). One
/// holding a Tailscale or a public address is asked, because it answers from
/// anywhere: see `connectionHeldAtHome`.
///
/// Every address a probe would really reach is one nothing answers: a
/// TEST-NET or link-local one, so a case that went out by mistake fails at
/// once rather than passing for the wrong reason.
const _radarr = ServiceInstance(
  id: 'radarr',
  service: ServiceKey.radarr,
  url: 'http://192.0.2.10:7878',
  credential: 'radarr-key',
  away: ConnectionAddress(url: 'https://radarr.example.net'),
);
const _sabnzbd = ServiceInstance(
  id: 'sabnzbd',
  service: ServiceKey.sabnzbd,
  url: 'http://169.254.10.20:8080',
  credential: 'sab-key',
);

Future<ProviderContainer> _container({
  List<ServiceInstance> instances = const [_radarr, _sabnzbd],
  Map<String, Object> prefs = const {},
  List<Override> overrides = const [],
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final store = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(store),
      secureSettingsStoreProvider.overrideWithValue(FakeSecureSettingsStore()),
      currentSettingsProvider.overrideWith(
        (ref) => SettingsModel(instances: instances),
      ),
      initialActiveInstancesProvider.overrideWithValue(const {}),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  return container;
}

Future<void> _away(ProviderContainer container) => container
    .read(connectionRoutesProvider.notifier)
    .set('radarr', ConnectionRoute.away);

void main() {
  group('awayFromHomeProvider', () {
    test('is false while no connection has an address away', () async {
      // Without one the app cannot tell away from a server that is down.
      final container = await _container(instances: const [_sabnzbd]);
      expect(container.read(awayFromHomeProvider), isFalse);
    });

    test('follows the connection that moved away, and back', () async {
      final container = await _container();
      expect(container.read(awayFromHomeProvider), isFalse);

      await _away(container);
      expect(container.read(awayFromHomeProvider), isTrue);

      await container
          .read(connectionRoutesProvider.notifier)
          .set('radarr', ConnectionRoute.home);
      expect(container.read(awayFromHomeProvider), isFalse);
    });

    test('is away at a cold start, from the route remembered', () async {
      final container = await _container(
        prefs: {'connection_routes': '["radarr"]'},
      );
      expect(container.read(awayFromHomeProvider), isTrue);
    });

    test(
      'ignores a route kept for a connection with no address away',
      () async {
        // The map can keep the id of a connection whose address away was
        // taken off: it is no evidence of being away.
        final container = await _container(
          instances: const [
            ServiceInstance(
              id: 'radarr-4k',
              service: ServiceKey.radarr,
              url: 'http://192.0.2.10:7879',
              credential: 'radarr-key',
              away: ConnectionAddress(url: 'https://radarr-4k.example.net'),
            ),
            _sabnzbd,
          ],
          prefs: {'connection_routes': '["radarr"]'},
        );
        expect(container.read(awayFromHomeProvider), isFalse);
      },
    );
  });

  group('a home address on the local network decides', () {
    // Read from the routes alone: nothing is knocked on here, so these
    // addresses never go out.
    const seerr = ServiceInstance(
      id: 'seerr',
      service: ServiceKey.seerr,
      url: 'http://192.168.1.10:5055',
      credential: 'seerr-key',
      away: ConnectionAddress(url: 'https://seerr.example.net'),
    );
    const qbittorrent = ServiceInstance(
      id: 'qbittorrent',
      service: ServiceKey.qbittorrent,
      url: 'http://192.168.1.11:8080',
      away: ConnectionAddress(url: 'https://qbit.example.net'),
    );
    const truenas = ServiceInstance(
      id: 'truenas',
      service: ServiceKey.truenas,
      url: 'https://nas.example.net',
      credential: 'truenas-key',
      away: ConnectionAddress(url: 'https://nas-away.example.net'),
    );

    Future<void> move(ProviderContainer container, String id) => container
        .read(connectionRoutesProvider.notifier)
        .set(id, ConnectionRoute.away);

    test(
      'one connection moving away, a local home still answering: at home',
      () async {
        // A mistyped home address moves its connection away on the home Wi-Fi.
        // That is no reason to stop reading the connections only at home.
        final container = await _container(
          instances: const [seerr, qbittorrent, _sabnzbd],
        );
        await move(container, 'qbittorrent');

        expect(container.read(awayFromHomeProvider), isFalse);
      },
    );

    test('every local home moved away: away', () async {
      final container = await _container(
        instances: const [seerr, qbittorrent, truenas, _sabnzbd],
      );
      await move(container, 'seerr');
      await move(container, 'qbittorrent');

      // TrueNAS still answers at its home address, a public name, which
      // answers from anywhere and so says nothing about where the phone is.
      expect(container.read(awayFromHomeProvider), isTrue);
    });

    test(
      'a local home that answered at neither address is no evidence',
      () async {
        final container = await _container(
          instances: const [seerr, qbittorrent, _sabnzbd],
        );
        await move(container, 'qbittorrent');
        container.read(unansweredConnectionsProvider.notifier).mark('seerr');

        expect(container.read(awayFromHomeProvider), isTrue);
      },
    );

    test(
      'without a local home address, one connection away still says so',
      () async {
        final container = await _container(
          instances: const [truenas, _radarr, _sabnzbd],
        );
        await move(container, 'truenas');

        expect(container.read(awayFromHomeProvider), isTrue);
      },
    );
  });

  group('away from home, a connection held at home', () {
    test('reads only at home, and is not asked', () async {
      final container = await _container();
      await _away(container);

      final diagnosis = await container.read(
        instanceDiagnosisProvider('sabnzbd').future,
      );
      expect(diagnosis.status, ServiceConnectionStatus.disconnected);
      expect(diagnosis.reason, ServiceFailureReason.onlyAtHome);

      final summary = await container.read(
        instanceSummaryProvider((
          service: ServiceKey.sabnzbd,
          instanceId: 'sabnzbd',
        )).future,
      );
      expect(summary.status, ServiceSummaryStatus.onlyAtHome);
      expect(summary.isOnlyAtHome, isTrue);
      expect(summary.didNotAnswer, isFalse);
      expect(summary.isFault, isFalse);
      expect(summary.failureReason, ServiceFailureReason.onlyAtHome);
      expect(summary.host, '169.254.10.20:8080');
    });

    test('folds apart from silence and faults', () async {
      final container = await _container();
      await _away(container);
      await container.read(
        instanceSummaryProvider((
          service: ServiceKey.sabnzbd,
          instanceId: 'sabnzbd',
        )).future,
      );

      expect(container.read(foldedServiceHealthProvider(ServiceKey.sabnzbd)), (
        total: 1,
        offline: 0,
        faulted: 0,
        stuck: 0,
        checking: 0,
        onlyAtHome: 1,
      ));
    });

    test('a folded service is never better than its worst answer, and only '
        'at home is below a fault', () {
      const answered = ServiceDiagnosis.connected();
      const home = ServiceDiagnosis.onlyAtHome();
      const silent = ServiceDiagnosis.dropped();
      expect(
        worstDiagnosis([answered, home]).reason,
        ServiceFailureReason.onlyAtHome,
      );
      expect(
        worstDiagnosis([home, silent]).reason,
        ServiceFailureReason.unreachable,
      );
    });
  });

  group('away from home, the address decides who is held back', () {
    // The app is away because Radarr, which has an address away, moved to it.
    // The connection under test is Sonarr's, alone at [url].
    ServiceInstance alone(String url) => ServiceInstance(
      id: 'sonarr',
      service: ServiceKey.sonarr,
      url: url,
      credential: 'sonarr-key',
    );

    /// The app away, with what the probe asked for in [asked]: a client
    /// built is a request sent, and none is built for a connection held at
    /// home.
    Future<(ProviderContainer, List<String>)> awayWith(String url) async {
      final asked = <String>[];
      final container = await _container(
        instances: [_radarr, alone(url)],
        overrides: [
          serviceStatusClientFactoryProvider.overrideWith(
            (ref) =>
                ({
                  required String baseUrl,
                  required String apiKey,
                  String? pinnedCertFingerprint,
                  Map<String, String> accessHeaders = const {},
                }) {
                  asked.add(baseUrl);
                  return _AnsweringClient(baseUrl);
                },
          ),
        ],
      );
      await _away(container);
      return (container, asked);
    }

    Future<ServiceSummary> summaryOf(ProviderContainer container) =>
        container.read(
          instanceSummaryProvider((
            service: ServiceKey.sonarr,
            instanceId: 'sonarr',
          )).future,
        );

    for (final url in const [
      'http://100.101.102.103:7878',
      'https://nas.tail1234.ts.net',
      'https://radarr.example.com',
    ]) {
      test('$url answers from anywhere, so it is asked away', () async {
        final (container, asked) = await awayWith(url);
        final summary = await summaryOf(container);

        expect(asked, [url], reason: 'the client sent its request');
        expect(summary.isOnlyAtHome, isFalse);
        expect(summary.status, ServiceSummaryStatus.online);
      });
    }

    for (final url in const [
      'http://192.168.1.10:7878',
      'http://nas.local:7878',
    ]) {
      test(
        '$url can only be on the local network, so it is held at home',
        () async {
          final (container, asked) = await awayWith(url);
          final summary = await summaryOf(container);

          expect(asked, isEmpty, reason: 'nothing was dialled');
          expect(summary.isOnlyAtHome, isTrue);
          expect(summary.status, ServiceSummaryStatus.onlyAtHome);
        },
      );
    }

    test('the rule: one address, and only a local one is held', () {
      expect(
        connectionHeldAtHome(alone('http://100.101.102.103:7878')),
        isFalse,
      );
      expect(
        connectionHeldAtHome(alone('https://nas.tail1234.ts.net')),
        isFalse,
      );
      expect(
        connectionHeldAtHome(alone('https://radarr.example.com')),
        isFalse,
      );
      expect(connectionHeldAtHome(alone('http://192.168.1.10:7878')), isTrue);
      expect(connectionHeldAtHome(alone('http://nas.local:7878')), isTrue);
      // An address away is always somewhere to go: never held.
      expect(connectionHeldAtHome(_radarr), isFalse);
    });
  });
}

/// An arr that answers its status: the probe's client with no socket under
/// it, so a case that asks a server goes nowhere.
class _AnsweringClient extends ApiClient {
  _AnsweringClient(String baseUrl) : super(baseUrl: baseUrl, apiKey: 'test');

  @override
  Future<Response> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
    Duration? receiveTimeout,
  }) async => Response(
    requestOptions: RequestOptions(path: path),
    statusCode: 200,
    data: {'appName': 'Sonarr', 'version': '4.0.0'},
  );

  @override
  void close({bool force = false}) {}
}
