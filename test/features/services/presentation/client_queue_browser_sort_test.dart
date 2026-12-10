import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/features/services/domain/download_queue_sort.dart';
import 'package:cupola/features/services/presentation/client_queue_browser.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// The offered sorts can shrink while the queue page stays mounted (the
/// queue order sort goes once no torrent carries a queue priority): the
/// chosen sort follows, instead of leaving the dropdown holding a value
/// among none of its items.
void main() {
  Widget browser(List<DownloadQueueSort> sorts) => ProviderScope(
    child: MaterialApp(
      theme: AppTheme.darkTheme(),
      home: Scaffold(
        body: ClientQueueBrowser<String>(
          service: ServiceKey.qbittorrent,
          value: const AsyncData(['b', 'a']),
          sections: const ['Jobs'],
          sectionOf: (_) => 'Jobs',
          matches: (row, query) => row.contains(query),
          sorts: sorts,
          sortValue: (row, _) => row,
          rowBuilder: (context, row, section, sort) => Text(row),
          summary: null,
          countLabel: (count) => '$count',
          onRefresh: () async {},
          onRetry: () {},
          emptyTitle: 'No jobs',
        ),
      ),
    ),
  );

  testWidgets('a sort the dropdown no longer offers is dropped', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      browser(const [DownloadQueueSort.name, DownloadQueueSort.queue]),
    );
    await tester.pump();

    await tester.tap(find.text('Sort'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButton<DownloadQueueSort>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Queue order').last);
    await tester.pumpAndSettle();
    final dropdown = find.byType(DropdownButton<DownloadQueueSort>);
    expect(
      tester.widget<DropdownButton<DownloadQueueSort>>(dropdown.first).value,
      DownloadQueueSort.queue,
    );

    // The queue order sort is no longer offered, on the same mounted page.
    await tester.pumpWidget(browser(const [DownloadQueueSort.name]));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(
      tester.widget<DropdownButton<DownloadQueueSort>>(dropdown.first).value,
      DownloadQueueSort.name,
    );
  });
}
