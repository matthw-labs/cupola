import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/services/domain/source_coverage.dart';
import 'package:cupola/features/services/presentation/dashboard_retry.dart';
import 'package:cupola/features/services/presentation/services_history.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../../../test_helpers/settings_scope.dart';

/// A Retry on Readarr asks its history again, for Recently added and for
/// Arrived: Readarr's `bookFileImported` history feeds both, and left
/// cached they kept showing the failure a Retry had just recovered from
/// until a Home pull or return refresh.
void main() {
  testWidgets('a Retry on Readarr reads its history and its week again', (
    tester,
  ) async {
    var historyReads = 0;
    var arrivalReads = 0;
    late WidgetRef ref;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...await settingsScopeOverrides(configured: [ServiceKey.readarr]),
          servicesArrHistoryProvider.overrideWith((ref) async {
            historyReads++;
            return (
              entries: const <ArrHistoryEntry>[],
              coverage: SourceCoverage.none,
            );
          }),
          servicesArrivalsProvider.overrideWith((ref) async {
            arrivalReads++;
            return (
              entries: const <ArrHistoryEntry>[],
              coverage: SourceCoverage.none,
            );
          }),
        ],
        child: Consumer(
          builder: (context, r, _) {
            ref = r;
            r.watch(servicesArrHistoryProvider);
            r.watch(servicesArrivalsProvider);
            return const SizedBox();
          },
        ),
      ),
    );
    await tester.pump();
    expect(historyReads, 1);
    expect(arrivalReads, 1);

    retryDashboardServices(ref, {ServiceKey.readarr});
    await tester.pump();
    await tester.pump();
    expect(historyReads, 2, reason: 'Recently added reads Readarr again');
    expect(arrivalReads, 2, reason: 'Arrived reads Readarr again');
  });
}
