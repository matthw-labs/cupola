import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/services/domain/service_summary.dart';
import 'package:cupola/features/services/presentation/services_probe.dart';
import 'package:cupola/features/settings/data/connection_test_command.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../../../test_helpers/settings_scope.dart';

void main() {
  testWidgets('Test all asks the reachability readout the Stack and the Home '
      'draw to probe again', (tester) async {
    final settings = settingsWithServices(const [ServiceKey.radarr]);
    final key = (
      service: ServiceKey.radarr,
      instanceId: settings.configuredInstances.single.id,
    );
    var probes = 0;
    final container = ProviderContainer(
      overrides: [
        ...await settingsScopeOverrides(configured: const [ServiceKey.radarr]),
        instanceSummaryProvider(key).overrideWith((ref) {
          probes++;
          return ServiceSummary(
            service: ServiceKey.radarr,
            status: ServiceSummaryStatus.online,
            host: 'four-k.lan',
            version: '5.0',
          );
        }),
      ],
    );
    addTearDown(container.dispose);
    // Watched, as the Stack's rows watch it: an invalidation re-runs the probe.
    container.listen(instanceSummaryProvider(key), (_, _) {});
    expect(probes, 1);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => testAllConnections(ref),
                child: const Text('Test all'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Test all'));
    await tester.pump();

    expect(probes, 2);
  });
}
