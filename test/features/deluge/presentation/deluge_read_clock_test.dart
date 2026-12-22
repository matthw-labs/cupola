import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/status/read_clock.dart';
import 'package:cupola/features/deluge/data/deluge_client.dart';
import 'package:cupola/features/deluge/presentation/deluge_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';

import '../../../test_helpers/fake_deluge_web.dart';

final _settings = SettingsModel(
  instances: [
    const ServiceInstance(
      id: 'home',
      service: ServiceKey.deluge,
      url: 'http://home.deluge.test',
    ),
    const ServiceInstance(
      id: 'seedbox',
      service: ServiceKey.deluge,
      url: 'http://seedbox.deluge.test',
    ),
  ],
);

String _key(String connection) => queueReadKey(ServiceKey.deluge, connection);

void main() {
  late FakeDelugeWeb web;
  late DateTime now;
  late ReadClock clock;

  setUp(() {
    web = FakeDelugeWeb();
    now = DateTime(2026, 10, 12, 9);
    clock = ReadClock(now: () => now);
  });

  ProviderContainer containerOn(String lens) {
    final client = DelugeClient(
      url: 'https://nas.local:8112',
      password: 'hunter2',
      dio: web.dio(),
    );
    final container = ProviderContainer(
      overrides: [
        currentSettingsProvider.overrideWith((ref) => _settings),
        initialActiveInstancesProvider.overrideWithValue({
          ServiceKey.deluge: lens,
        }),
        readClockProvider.overrideWithValue(clock),
        delugeClientProvider.overrideWithValue(client),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('the read is noted for the connection it came from', () async {
    final container = containerOn('seedbox');

    await container.read(delugeTorrentsProvider.future);

    expect(clock.at(_key('seedbox')), now);
    expect(clock.at(_key('home')), isNull);
  });

  test('a read that failed notes nothing, and keeps the one before', () async {
    final container = containerOn('home');
    await container.read(delugeSnapshotProvider.future);
    final readAt = now;

    now = now.add(const Duration(minutes: 6));
    web
      ..connected = false
      ..hosts = [];
    container.invalidate(delugeSnapshotProvider);
    await expectLater(
      container.read(delugeSnapshotProvider.future),
      throwsA(isA<DelugeDaemonDetached>()),
    );
    expect(clock.at(_key('home')), readAt);
  });
}
