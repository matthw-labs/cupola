/// A stream item's page is read again when the person pulls it, the way its
/// failure's Retry reads it, so a play started in the server's own app shows.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/stream/presentation/stream_item_screen.dart';

import '../../test_helpers/profiles/profiles.dart';

const _item = '/Items/jf-cosmosLaundromat';

void main() {
  testWidgets('a pull re-reads the item the page shows', (tester) async {
    var reads = 0;
    final harness = await ProfileHarness.start(Profiles.p1);
    // A route that answers nothing lets the canned answer through, and counts
    // every read of the item on the way.
    harness.network.on(WorldIds.jellyfin, 'GET', _item, (_) {
      reads++;
      return null;
    });
    harness.network.followFakeTime(tester.binding);
    await tester.binding.setSurfaceSize(const Size(430, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: harness.overrides,
        child: MaterialApp(
          theme: AppTheme.darkTheme(),
          home: const StreamItemScreen(
            service: ServiceKey.jellyfin,
            itemId: 'jf-cosmosLaundromat',
          ),
        ),
      ),
    );
    await harness.settle(tester);
    final before = reads;
    expect(before, greaterThan(0));

    // The pull's own callback, run as a pull runs it.
    tester.state<RefreshIndicatorState>(find.byType(RefreshIndicator)).show();
    await harness.settle(tester);

    expect(reads, greaterThan(before));
    await harness.unmount(tester);
  });
}
