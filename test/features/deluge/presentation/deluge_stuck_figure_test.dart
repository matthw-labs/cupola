/// The rail's `Stuck` counts what the rows call `Stuck`. Deluge has no word for
/// a stall, so the figure counted only the errors and said 0 over a row, and a
/// Needs you, that named one.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/deluge/data/deluge_client.dart';
import 'package:cupola/features/deluge/presentation/deluge_provider.dart';
import 'package:cupola/features/services/presentation/service_kpi_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../../../test_helpers/deluge_page.dart';

void main() {
  test('a download with nothing arriving counts as stuck', () async {
    final web = delugeHolding([
      delugeRow(1),
      delugeRow(
        2,
        more: {
          'download_payload_rate': 0,
          'time_since_transfer': 2 * 60 * 60,
          'active_time': 3 * 60 * 60,
        },
      ),
    ]);
    final container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        currentSettingsProvider.overrideWith((ref) => delugeConfigured),
        delugeClientProvider.overrideWith((ref) {
          final client = DelugeClient(
            url: 'https://nas.local:8112',
            password: 'hunter2',
            dio: web.dio(),
          );
          ref.onDispose(client.close);
          return client;
        }),
      ],
    );
    addTearDown(container.dispose);

    final figures = await container.read(
      serviceKpiProvider(ServiceKey.deluge).future,
    );

    expect(figures.singleWhere((kpi) => kpi.label == 'Stuck').value, '1');
  });
}
