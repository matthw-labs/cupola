import 'package:material_ui/material_ui.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_spacing.dart';

import 'package:cupola/core/utils/service_routes.dart';

import 'package:cupola/core/widgets/widgets.dart';

import 'package:cupola/features/music/domain/models/lidarr_artist.dart';

import 'package:cupola/features/music/presentation/lidarr_overview_provider.dart';

import 'package:cupola/features/discover/domain/library_calendar.dart';
import 'package:cupola/features/discover/presentation/arr_coming_up.dart';
import 'package:cupola/features/discover/presentation/library_calendar_provider.dart';
import 'package:cupola/features/music/presentation/music_provider.dart';

import 'package:cupola/features/services/domain/service_tab.dart';

import 'package:cupola/features/services/presentation/arr_health_provider.dart';
import 'package:cupola/features/services/presentation/arr_root_folders_provider.dart';
import 'package:cupola/features/services/presentation/services_queue_snapshots.dart';

import 'package:cupola/features/settings/domain/service_key.dart';

/// The first tab of Lidarr's service home.
///
/// Overview alone carries the identity block and the readouts: every other tab
/// is a view of one kind of record, and then the sections in the order the
/// narrow board draws them: what is coming up, what needs a decision, what
/// arrived, what happened today, and where it all lands. Each section that
/// belongs to exactly one tab ends in a link named exactly like that tab.
///
/// **It draws neither the app bar nor the tab bar.** `ServiceHomeScreen` owns
/// the first and `ServiceTabScaffold` the second, both as glass bands floated
/// above this page so the ambient gradient reads continuously behind them; this
/// screen reserves the room with [topPadding] instead.
///
/// **Coming up is the calendar's, not the library's.** A Lidarr artist carries
/// no release dates: the date belongs to the album, and `getAlbums` is
/// artist-scoped, so a window could not be derived from the rows this page
/// already reads. The calendar is the read that answers it
/// (`arr_coming_up.dart`), for all four \*arrs, and it is the same one the
/// Calendar tab and the Home's Coming up draw, narrowed to the `next 7 days`
/// Radarr's and Sonarr's sections say.
///
/// Sections load independently and fail independently. That is the design's
/// SECTION failure level: a Lidarr that answers the library and not the queue
/// still draws three regions, and the one that could not load says so in its
/// own slot rather than taking the page with it.
class LidarrOverviewScreen extends StatelessWidget {
  const LidarrOverviewScreen({
    super.key,
    this.topPadding = ServiceOverviewPage.hostedTopPadding,
  });

  /// Height of the chrome the host draws above this page.
  final double topPadding;

  @override
  Widget build(BuildContext context) {
    return ServiceOverviewPage(
      service: ServiceKey.lidarr,
      topPadding: topPadding,
      refresh: _refresh,
      sections: (ref) => [
        ServiceOverviewPlaced.side(
          child: const ArrComingUpSection(kind: CalendarKind.album),
        ),
        ArrNeedsYouSection(
          service: ServiceKey.lidarr,
          items: lidarrNeedsAttentionProvider,
          queueRecords: lidarrQueueRecordsProvider,
          retry: [
            lidarrNeedsAttentionProvider,
            lidarrQueueRecordsProvider,
            arrHealthFaultsProvider(ServiceKey.lidarr),
            lidarrMissingPageProvider,
          ],
        ),
        ServiceOverviewPlaced.side(
          child: ArrWantedSection(
            service: ServiceKey.lidarr,
            items: lidarrNeedsAttentionProvider,
          ),
        ),
        ServiceOverviewPlaced.across(child: const _RecentlyAddedSection()),
        ServiceOverviewPlaced.side(
          child: ArrHistoryTodaySection(
            service: ServiceKey.lidarr,
            entries: lidarrHistoryTodayProvider,
            retry: [lidarrHistoryTodayProvider],
          ),
        ),
        ServiceOverviewPlaced.side(
          child: ArrRootFoldersSection(service: ServiceKey.lidarr),
        ),
      ],
    );
  }
}

/// What a pull re-reads besides the readout (`ServiceOverviewPage`).
void _refresh(WidgetRef ref) {
  // The artist list itself, and not only the two things derived from it.
  // `lidarrRecentlyAddedProvider` re-runs on invalidation but re-reads a
  // library that is still holding the answer it already had, so without
  // these a pull-to-refresh re-sorts the same six artists and reports
  // itself finished. Both reads: the grid's degrading one and this
  // screen's own. See `lidarrOverviewArtistsProvider`.
  // `lidarrOverviewArtistsProvider` and `lidarrKpiLibraryProvider` are
  // `musicProvider` under other names: one invalidation reaches all three.
  ref.invalidate(musicProvider);
  ref.invalidate(lidarrRecentlyAddedProvider);
  ref.invalidate(lidarrQueueRecordsProvider);
  ref.invalidate(arrHealthFaultsProvider(ServiceKey.lidarr));
  ref.invalidate(lidarrMissingPageProvider);
  ref.invalidate(lidarrNeedsAttentionProvider);
  ref.invalidate(lidarrHistoryTodayProvider);
  ref.invalidate(arrRootFoldersProvider(ServiceKey.lidarr));
  // The readout's Queue figure, off the same family the artists wall badges
  // from: invalidating only the figure would re-read a cached walk.
  ref.invalidate(lidarrQueueSnapshotsForProvider);
  // The calendar the Coming up section draws, and the day it starts from: a
  // pull the morning after would otherwise keep yesterday's window.
  ref.invalidate(calendarDayProvider);
  ref.invalidate(calendarSourceProvider);
  ref.invalidate(arrComingUpProvider(CalendarKind.album));
}

// ─── 1. Needs you ───────────────────────────────────────────────────────────

// ─── 2. Recently added ──────────────────────────────────────────────────────

class _RecentlyAddedSection extends ConsumerWidget {
  const _RecentlyAddedSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final artists = ref.watch(lidarrRecentlyAddedProvider);

    return ServiceOverviewSection.bleed(
      service: ServiceKey.lidarr,
      title: 'Recently added',
      // Says "artists" out loud, because the board says albums: the rail is
      // one granularity coarser than it was drawn, and the subtitle is where
      // that is admitted rather than hoped nobody notices.
      //
      // The word and **no figure**. The rail is the newest
      // [lidarrRecentlyAddedLimit] artists, so its length is the cap for any
      // library that has added that many: a count of the sample printed in the
      // place a section subtitle counts the set. Radarr's sibling rail, which
      // is capped the same way, states no figure at all for the same reason.
      subtitle: 'artists',
      destination: ServiceTab.library,
      child: AsyncValueWidget<List<LidarrArtist>>.bleedSection(
        value: artists,
        service: ServiceKey.lidarr,
        consequence: 'the recently added artists are not shown',
        loadingLabel: 'Loading recently added artists',
        onRetry: () {
          ref.invalidate(lidarrOverviewArtistsProvider);
          ref.invalidate(lidarrRecentlyAddedProvider);
        },
        skeleton: AppSkeleton.posterRow(height: 138),
        isEmpty: (items) => items.isEmpty,
        emptyBuilder: const Padding(
          padding: EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
          child: ServiceOverviewEmpty(
            icon: Symbols.library_music_rounded,
            label: 'Nothing added yet',
          ),
        ),
        data: (items) => ServicePosterRail<LidarrArtist>(
          service: ServiceKey.lidarr,
          items: items,
          idOf: (artist) => artist.id,
          titleOf: (artist) => artist.artistName,
          imagesOf: (artist) => artist.images,
          fallbackIcon: Symbols.person_rounded,
          // An artist is round here as in the Library (`MediaBrowseTileShape`).
          tileShape: MediaBrowseTileShape.circle,
          // Albums, never tracks: the two are different counts of different
          // things. Zero is silence, not a caption: `albumCount` reads
          // `statistics`, which is absent from any artist record the server
          // sent without it, so "0 albums" would be a fact about the payload
          // wearing the clothes of a fact about the artist.
          captionOf: (artist) => switch (artist.albumCount) {
            0 => null,
            1 => '1 album',
            final count => '$count albums',
          },
          onTap: (context, artist, heroTag) => context.push(
            ServiceRoutes.lidarrArtist(artist.id, heroTag: heroTag),
            extra: artist,
          ),
        ),
      ),
    );
  }
}
