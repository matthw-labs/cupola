import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/lifecycle/poll_clock.dart';
import 'package:cupola/features/discover/domain/models/seerr_admin_models.dart';
import 'package:cupola/features/discover/presentation/discover_provider.dart';
import 'package:cupola/features/requests/presentation/requests_screen.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../../../test_helpers/settings_scope.dart';

void main() {
  testWidgets('the requester\'s requests are read again every minute while '
      'watched, and not otherwise', (tester) async {
    var fakeNow = DateTime(2026, 9, 29, 20);
    final clock = PollClock()..now = () => fakeNow;
    var reads = 0;
    var ownReads = 0;
    final container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        pollClockProvider.overrideWithValue(clock),
        currentSettingsProvider.overrideWith(
          (ref) => settingsWithServices([ServiceKey.seerr]),
        ),
        requestRowsProvider.overrideWith((ref) async {
          reads++;
          return const [];
        }),
        requestsProvider.overrideWith(
          (ref) async => ref.watch(requestRowsProvider.future),
        ),
        ownIssuesProvider.overrideWith((ref, id) async {
          ownReads++;
          return SeerrAdminResult(items: const [], total: 0);
        }),
      ],
    );
    addTearDown(container.dispose);

    // The Requests tab on screen watches the poll.
    final onScreen = container.listen(requesterRequestsPollProvider, (_, _) {});
    addTearDown(onScreen.close);
    final listed = container.listen(requestsProvider, (_, _) {});
    addTearDown(listed.close);
    final reports = container.listen(ownIssuesProvider(''), (_, _) {});
    addTearDown(reports.close);
    await tester.pump();
    expect(reads, 1);
    expect(ownReads, 1);

    fakeNow = fakeNow.add(const Duration(seconds: 60));
    await tester.pump(const Duration(seconds: 60));
    await tester.pump();
    expect(reads, 2, reason: 'a waiting requester sees approvals as they land');
    expect(
      ownReads,
      2,
      reason:
          'her reports are read again with her requests, so one the '
          'operator resolved stops reading Reported',
    );

    onScreen.close();
    await tester.pump();
    fakeNow = fakeNow.add(const Duration(minutes: 5));
    await tester.pump(const Duration(minutes: 5));
    expect(reads, 2, reason: 'a tab that is not on screen asks nothing');
    expect(ownReads, 2, reason: 'a tab that is not on screen asks nothing');
  });
}
