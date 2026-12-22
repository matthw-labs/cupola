import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';
import 'package:cupola/features/deluge/presentation/deluge_provider.dart';

void main() {
  test('routes a second connection and reuses the lens client', () {
    final settings = SettingsModel(
      instances: [
        const ServiceInstance(
          id: 'deluge',
          service: ServiceKey.deluge,
          url: 'https://home.test',
          credential: 'home-password',
        ),
        const ServiceInstance(
          id: 'dl-seedbox',
          service: ServiceKey.deluge,
          url: 'https://seedbox.test',
          credential: 'seedbox-password',
        ),
      ],
    );
    final container = ProviderContainer(
      overrides: [
        currentSettingsProvider.overrideWith((ref) => settings),
        initialActiveInstancesProvider.overrideWithValue({
          ServiceKey.deluge: 'dl-seedbox',
        }),
      ],
    );
    addTearDown(container.dispose);

    final lens = container.read(delugeClientProvider);
    expect(lens.baseUrl, 'https://seedbox.test');
    expect(container.read(delugeClientForProvider('')), same(lens));
    expect(container.read(delugeClientForProvider('dl-seedbox')), same(lens));

    final second = container.read(delugeClientForProvider('deluge'));
    expect(second.baseUrl, 'https://home.test');
    expect(container.read(delugeClientForProvider('deluge')), same(second));
  });
}
