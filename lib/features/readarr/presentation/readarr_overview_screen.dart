import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/discover/domain/library_calendar.dart';
import 'package:cupola/features/discover/presentation/arr_coming_up.dart';
import 'package:cupola/features/discover/presentation/library_calendar_provider.dart';
import 'package:cupola/features/readarr/domain/models/readarr_models.dart';
import 'package:cupola/features/readarr/domain/readarr_author_caption.dart';
import 'package:cupola/features/readarr/presentation/readarr_overview_provider.dart';
import 'package:cupola/features/readarr/presentation/readarr_provider.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/services/presentation/arr_health_provider.dart';
import 'package:cupola/features/services/presentation/arr_root_folders_provider.dart';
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
/// **Recently added is a rail of authors**, the same substitution Lidarr's
/// makes: the author record carries `added` and `images`, and there is no
/// library-wide book read to draw the board's book covers from. The section
/// says "authors" out loud rather than letting the rail imply books.
///
/// What the page really reads: what is coming up, the queue's faults, the
/// library's backlog, what arrived, where the books are filed, and what
/// happened today.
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
            arrHealthFaultsProvider(ServiceKey.readarr),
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
        ServiceOverviewPlaced.across(child: const _RecentlyAddedSection()),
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
  // `readarrKpiLibraryProvider` is this same provider under the rail's name.
  ref.invalidate(readarrAuthorsProvider);
  // And the queue behind the rail's fourth figure. `serviceKpiProvider`
  // is autoDispose; `readarrQueueProvider` is not, so invalidating only
  // the derived provider redrew the same cached count for the life of the
  // scope: `Queue` frozen while Authors, Books and Missing moved.
  ref.invalidate(readarrQueueProvider);
  ref.invalidate(readarrQueueRecordsProvider);
  ref.invalidate(arrHealthFaultsProvider(ServiceKey.readarr));
  ref.invalidate(readarrBelowCutoffProvider);
  ref.invalidate(readarrNeedsAttentionProvider);
  ref.invalidate(arrRootFoldersProvider(ServiceKey.readarr));
  ref.invalidate(readarrHistoryTodayProvider);
  // The calendar the Coming up section draws, and the day it starts from.
  ref.invalidate(calendarDayProvider);
  ref.invalidate(calendarSourceProvider);
  ref.invalidate(arrComingUpProvider(CalendarKind.book));
  // The rail of authors, and the library it reads: without this a pull
  // re-sorts the same six authors and reports itself finished.
  ref.invalidate(readarrAuthorsProvider);
  ref.invalidate(readarrRecentlyAddedProvider);
}

/// The newest authors in the library, round as the Library draws them.
///
/// Says "authors" out loud: the rail is one granularity coarser than the
/// board's book covers, and the subtitle is where that is admitted. The word
/// and no figure, as Lidarr's rail: its length is the cap for any library that
/// has added that many, so a count of the sample would sit where a section
/// subtitle counts the set.
class _RecentlyAddedSection extends ConsumerWidget {
  const _RecentlyAddedSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authors = ref.watch(readarrRecentlyAddedProvider);

    return ServiceOverviewSection.bleed(
      service: ServiceKey.readarr,
      title: 'Recently added',
      subtitle: 'authors',
      destination: ServiceTab.library,
      child: AsyncValueWidget<List<ReadarrAuthor>>.bleedSection(
        value: authors,
        service: ServiceKey.readarr,
        consequence: 'the recently added authors are not shown',
        loadingLabel: 'Loading recently added authors',
        onRetry: () => ref.invalidate(readarrRecentlyAddedProvider),
        skeleton: AppSkeleton.posterRow(height: 138),
        isEmpty: (items) => items.isEmpty,
        emptyBuilder: const Padding(
          padding: EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
          child: ServiceOverviewEmpty(
            icon: Symbols.menu_book_rounded,
            label: 'Nothing added yet',
          ),
        ),
        data: (items) => ServicePosterRail<ReadarrAuthor>(
          service: ServiceKey.readarr,
          items: items,
          idOf: (author) => author.id,
          titleOf: (author) => author.authorName,
          imagesOf: (author) => author.images,
          fallbackIcon: Symbols.person_rounded,
          // An author is round here as on the Library's wall.
          tileShape: MediaBrowseTileShape.circle,
          captionOf: readarrAuthorCaption,
          onTap: (context, author, heroTag) => context.push(
            ServiceRoutes.readarrAuthor(author.id, heroTag: heroTag),
            extra: author,
          ),
        ),
      ),
    );
  }
}
