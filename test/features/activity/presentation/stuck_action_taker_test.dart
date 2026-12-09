import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/activity/domain/stuck_download_fault.dart';
import 'package:cupola/features/activity/presentation/widgets/stuck_action_taker.dart';
import 'package:cupola/features/services/domain/in_flight.dart';
import 'package:cupola/features/services/presentation/services_queue.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/transmission/data/transmission_client.dart';
import 'package:cupola/features/transmission/presentation/transmission_provider.dart';

import '../../../test_helpers/settings_scope.dart';

/// A Transmission that records the one call this test is about.
class _RecordingTransmission implements TransmissionClient {
  final List<List<String>> reannounced = [];

  @override
  Future<void> reannounce(List<String> ids) async => reannounced.add(ids);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Offers the card's one remedy, taken through the same executor the card and
/// the Home's Downloads use.
class _Harness extends ConsumerStatefulWidget {
  const _Harness({required this.item});

  final ServiceQueueItem item;

  @override
  ConsumerState<_Harness> createState() => _HarnessState();
}

class _HarnessState extends ConsumerState<_Harness>
    with StuckActionTaker<_Harness> {
  @override
  String get stuckDownloadKey => 'harness';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: TextButton(
          onPressed: () =>
              takeStuckAction(StuckAction.lookForPeers, widget.item),
          child: const Text('Look for peers again'),
        ),
      ),
    );
  }
}

const _hash = '89abcdef0123456789abcdef0123456789abcdef';

ServiceQueueItem _transmissionItem() => const ServiceQueueItem(
  service: ServiceKey.transmission,
  id: _hash,
  title: 'Big Buck Bunny',
  progress: 0.47,
  clientLabel: 'Transmission',
  clientService: ServiceKey.transmission,
  clientInstanceId: '',
  downloadId: _hash,
  fault: InFlightFault.stalled,
);

void main() {
  // The remedy is offered on both torrent clients now; this holds that the
  // action goes to the client that was asked, with the torrent's own hash.
  testWidgets('Look for peers again reaches Transmission', (tester) async {
    final client = _RecordingTransmission();
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          ...await settingsScopeOverrides(
            configured: const [ServiceKey.transmission],
          ),
          transmissionClientProvider.overrideWith((ref) => client),
        ],
        child: MaterialApp(home: _Harness(item: _transmissionItem())),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Look for peers again'));
    await tester.pumpAndSettle();

    expect(client.reannounced, [
      [_hash],
    ]);
  });
}
