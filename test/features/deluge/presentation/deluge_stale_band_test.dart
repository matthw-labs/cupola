import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/deluge/presentation/deluge_screen.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../../../test_helpers/profiles/profiles.dart';
import '../../../test_helpers/queue_stale_scenarios.dart';

void main() {
  defineQueueStaleScenarios(
    QueueStaleCase(
      service: ServiceKey.deluge,
      profile: Profiles.p4.withConnection(WorldConnections.deluge),
      connectionId: WorldIds.deluge,
      screen: () => const DelugeScreen(showAppBar: false),
      compactRates: () => find.textContaining(RegExp(r'/\u2060?s down')),
      isQueueRead: (request) {
        final body = request.json;
        return body is Map && body['method'] == 'web.update_ui';
      },
    ),
  );
}
