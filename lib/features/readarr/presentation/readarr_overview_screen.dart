import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/discover/domain/library_calendar.dart';
import 'package:cupola/features/discover/presentation/arr_coming_up.dart';
import 'package:cupola/features/discover/presentation/library_calendar_provider.dart';
import 'package:cupola/features/readarr/presentation/readarr_overview_provider.dart';
import 'package:cupola/features/readarr/presentation/readarr_provider.dart';
import 'package:cupola/features/services/presentation/arr_root_folders_provider.dart';
import 'package:cupola/features/services/presentation/service_kpi_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// The first tab of Readarr's service home.
///
/// Overview alone carries the identity block and the readouts: every other tab
/// is a view of one kind of record, and then the regions the client can
/// actually fill, in the order the board draws them.
///
/// **Coming up is the calendar's, not the library's.** A Readarr author carries
/// no release date: the date belongs to the book, and the library entity this
/// page reads is the author. The calendar is the read that already answers it
/// (`arr_coming_up.dart`), the same one the Calendar tab draws, and the same
/// section Radarr, Sonarr and Lidarr draw first.
///
/// **Recently added is still absent.** A rail of authors is possible (the
/// author record carries `added` and `images`), but it is a separate change and
/// not one this section can make honest by itself.
///
/// What the page really reads: what is coming up, the queue's faults, the
/// library's backlog, where the books are filed, and what happened today.
///
/// **It draws neither the app bar nor the tab bar.** `ServiceHomeScreen` owns
/// the first and `ServiceTabScaffold` the second, both as glass bands floated
/// above this page so the ambient gradient reads continuously behind them; this
/// screen reserves the room with [topPadding] instead.
///
/// Sections load independently and fail independently. That is the design's
/// SECTION failure level: a Readarr that answers the library and not the queue
/// still draws its other regions, and the one that could not load says so in
/// its own slot rather than taking the page with it.
class ReadarrOverviewScreen extends StatelessWidget {
  const ReadarrOverviewScreen({
    super.key,
    this.topPadding = ServiceOverviewPage.hostedTopPadding,
  });

  /// Height of the chrome the host draws above this page.
  final double topPadding;

  @override
  Widget build(BuildContext context) {
    return ServiceOverviewPage(
      service: ServiceKey.readarr,
      topPadding: topPadding,
      refresh: _refresh,
      sections: (ref) => [
        ServiceOverviewPlaced.side(
          child: const ArrComingUpSection(kind: CalendarKind.book),
        ),
        ArrNeedsYouSection(
          service: ServiceKey.readarr,
          items: readarrNeedsAttentionProvider,
          queueRecords: readarrQueueRecordsProvider,
          retry: [
            readarrNeedsAttentionProvider,
            readarrQueueRecordsProvider,
            // The library is plain, not autoDispose: a Retry that re-ran the
            // fold alone read its cached failure straight back.
            readarrAuthorsProvider,
          ],
        ),
        ServiceOverviewPlaced.side(
          child: ArrWantedSection(
            service: ServiceKey.readarr,
            items: readarrNeedsAttentionProvider,
          ),
        ),
        ServiceOverviewPlaced.side(
          child: ArrHistoryTodaySection(
            service: ServiceKey.readarr,
            entries: readarrHistoryTodayProvider,
            retry: [readarrHistoryTodayProvider],
          ),
        ),
        ServiceOverviewPlaced.side(
          child: ArrRootFoldersSection(service: ServiceKey.readarr),
        ),
      ],
    );
  }
}

/// What a pull re-reads besides the readout (`ServiceOverviewPage`).
void _refresh(WidgetRef ref) {
  // The authors list feeds both the rail and the backlog row, so a pull
  // that refreshed only the derived provider would redraw the same
  // cached figure and look broken.
  ref.invalidate(readarrAuthorsProvider);
  // And the rail's own non-swallowing read of it. See
  // `readarrKpiLibraryProvider`.
  ref.invalidate(readarrKpiLibraryProvider);
  // And the queue behind the rail's fourth figure. `serviceKpiProvider`
  // is autoDispose; `readarrQueueProvider` is not, so invalidating only
  // the derived provider redrew the same cached count for the life of the
  // scope: `Queue` frozen while Authors, Books and Missing moved.
  ref.invalidate(readarrQueueProvider);
  ref.invalidate(readarrQueueRecordsProvider);
  ref.invalidate(readarrBelowCutoffProvider);
  ref.invalidate(readarrNeedsAttentionProvider);
  ref.invalidate(arrRootFoldersProvider(ServiceKey.readarr));
  ref.invalidate(readarrHistoryTodayProvider);
  // The calendar the Coming up section draws, and the day it starts from.
  ref.invalidate(calendarDayProvider);
  ref.invalidate(calendarSourceProvider);
  ref.invalidate(arrComingUpProvider(CalendarKind.book));
}
