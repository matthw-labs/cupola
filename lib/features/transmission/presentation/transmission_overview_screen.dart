import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/utils/arr_activity_display.dart';
import 'package:cupola/features/services/domain/attention_door.dart';
import 'package:cupola/features/services/domain/download_client_faults.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/core/status/read_age.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/transmission/domain/models/transmission_models.dart';
import 'package:cupola/features/transmission/domain/transmission_queue_order.dart';
import 'package:cupola/features/transmission/presentation/transmission_overview_provider.dart';
import 'package:cupola/features/transmission/presentation/transmission_provider.dart';
import 'package:cupola/features/transmission/presentation/transmission_screen.dart'
    show transmissionTorrentCountLabel;
import 'package:cupola/features/transmission/presentation/widgets/transmission_torrent_tile.dart';

/// The first tab of Transmission's service home.
///
/// Overview alone carries the identity block and the readouts; Queue, Labels
/// and Session are each a view of one kind of record, and then five regions in
/// the order the board draws them: what needs a person, what is moving, how it
/// is filed, how the daemon is configured, what landed today.
///
/// **Needs you is always drawn**, as on the other three download rooms: a
/// healthy daemon reads *Nothing stuck or errored* rather than hiding the
/// region, so the four Overviews keep one skeleton whether or not anything is
/// wrong.
///
/// **It draws neither the app bar nor the tab bar.** `ServiceHomeScreen` owns
/// the first and `ServiceTabScaffold` the second, both floated above this page
/// as glass bands so the ambient gradient reads continuously behind them; this
/// screen reserves the room with [topPadding] instead.
///
/// Regions load and fail independently, which is the design's SECTION failure
/// level. Here that independence is nearly free: three of the four regions are
/// projections of the same `torrent-get`, so they succeed and fail together by
/// construction, and only Session, the one built on `session-get` plus
/// `free-space`, can be the odd one out. That is the shape worth having: a
/// daemon that lists its torrents but will not report its own free space still
/// draws three full regions.
class TransmissionOverviewScreen extends StatelessWidget {
  const TransmissionOverviewScreen({
    super.key,
    this.topPadding = ServiceOverviewPage.hostedTopPadding,
  });

  /// Height of the chrome the host draws above this page.
  final double topPadding;

  @override
  Widget build(BuildContext context) {
    return ServiceOverviewPage(
      service: ServiceKey.transmission,
      topPadding: topPadding,
      refresh: _refresh,
      poller: transmissionPollingProvider,
      transferActivity: (ref) {
        final torrents = ref.watch(transmissionTorrentsProvider).value;
        return torrents == null
            ? []
            : [transmissionTransferringSubtitle(torrents)];
      },
      lastQueue: const _TransferringSection(lastKnown: true),
      sections: (ref) => [
        const _TransmissionAttention(),
        const _TransferringSection(),
        ServiceOverviewPlaced.side(child: const _LabelsSection()),
        ServiceOverviewPlaced.side(child: const _SessionSection()),
        ServiceOverviewPlaced.side(child: const _FinishedTodaySection()),
      ],
    );
  }
}

class _TransmissionAttention extends ConsumerWidget {
  const _TransmissionAttention();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reading = ref.watch(transmissionTorrentsProvider);
    // The retained value, not only a settled one: a refresh that failed over a
    // list already read still holds the faults, and dropping them would hide a
    // broken torrent behind a Retry the page offers elsewhere.
    final queue = reading.value;
    // The Queue tab's own fault rule, so the two surfaces cannot disagree: a
    // blocking error, or an in-flight fault (a stall past the stuck threshold,
    // not the stall flag alone, which flips at any instant the rate touches
    // zero). `warning` alone would count a just-stalled torrent the queue
    // still files under Downloading, and miss nothing else.
    final now = DateTime.now();
    bool isFault(TransmissionTorrent torrent) =>
        TransmissionQueueGroup.of(torrent, now) ==
        TransmissionQueueGroup.attention;
    final faults = queue?.where(isFault).toList();
    if (faults != null && faults.isNotEmpty) {
      final single = faults.singleOrNull;
      final instance = ref.watch(
        activeInstanceProvider(ServiceKey.transmission),
      );
      final door =
          single != null &&
              instance != null &&
              single.hashString.isNotEmpty &&
              transmissionInFlight(single, now: DateTime.now()) != null
          ? AttentionDoor.download(
              instanceId: instance.id,
              key: single.hashString,
            )
          : const AttentionDoor.tab(ServiceTab.queue);
      return DownloadOverviewNotice(
        title: single == null
            ? '${faults.length} torrents need you'
            : '1 torrent needs you',
        detail: single == null
            ? null
            : joinDisplayParts([single.name, single.warning]),
        onReview: () =>
            openAttentionDoor(context, ServiceKey.transmission, door),
      );
    }

    // The resting state, in qBittorrent's own words: a region that is always
    // there, saying in one line that nothing is wrong. No alarm chrome: an
    // empty Needs you is not an error state.
    return ServiceOverviewSection(
      service: ServiceKey.transmission,
      title: 'Needs you',
      subtitle: faults == null ? '—' : '${faults.length}',
      // Every fault here is a torrent, and every torrent lives on the Queue
      // tab, so the destination is honest for all of them.
      destination: ServiceTab.queue,
      child: AsyncValueWidget<List<TransmissionTorrent>>.section(
        value: reading,
        service: ServiceKey.transmission,
        consequence: 'what needs you is not shown',
        loadingLabel: 'Loading what needs you',
        onRetry: () => ref.invalidate(transmissionTorrentsProvider),
        skeleton: const ServiceOverviewRowsSkeleton(rows: 2),
        isEmpty: (items) => !items.any(isFault),
        emptyBuilder: const ServiceOverviewEmpty(
          icon: Symbols.check_circle_rounded,
          label: 'Nothing stuck or errored',
        ),
        // A torrent with a fault was drawn above, as the notice, so the list
        // that gets here is always empty and the empty state above is the one
        // that draws. The arm exists because `isEmpty` cannot be the only one.
        data: (items) => const SizedBox.shrink(),
      ),
    );
  }
}

/// What a pull re-reads besides the readout (`ServiceOverviewPage`).
void _refresh(WidgetRef ref) {
  // The two sources first, then everything derived from them. Invalidating
  // only the derived providers would refresh nothing: they would rebuild
  // off the same cached `torrent-get` and print the figures the user just
  // pulled to replace.
  ref.invalidate(transmissionTorrentsProvider);
  ref.invalidate(transmissionSessionProvider);
  ref.invalidate(transmissionStatsProvider);
  ref.invalidate(transmissionTransferringProvider);
  ref.invalidate(transmissionLabelsProvider);
  ref.invalidate(transmissionFreeSpaceProvider);
  ref.invalidate(transmissionSessionFactsProvider);
  ref.invalidate(transmissionFinishedTodayProvider);
}

// ─── 1. Transferring ────────────────────────────────────────────────────────

class _TransferringSection extends ConsumerWidget {
  const _TransferringSection({this.lastKnown = false});

  final bool lastKnown;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rows = ref.watch(transmissionTransferringProvider);
    // The subtitle counts the whole queue rather than the two-row sample.
    final all = ref.watch(transmissionTorrentsProvider).value;

    if (lastKnown && !rows.hasValue) return const SizedBox.shrink();
    final age = ref.watchQueueReadAge(
      context,
      ServiceKey.transmission,
      underBand: lastKnown || rows.hasError,
    );
    return ServiceOverviewSection.queue(
      service: ServiceKey.transmission,
      title: lastKnown ? 'Last known queue' : 'Queue',
      subtitle: transmissionTorrentCountLabel(all?.length),
      child: AsyncValueWidget<List<TransmissionTorrent>>.section(
        value: lastKnown ? AsyncData(rows.requireValue) : rows,
        service: ServiceKey.transmission,
        consequence: 'the queue is not shown',
        loadingLabel: 'Loading the Transmission queue',
        onRetry: () => ref.invalidate(transmissionTorrentsProvider),
        skeleton: const ServiceOverviewRowsSkeleton(rows: 2),
        isEmpty: (items) => items.isEmpty,
        emptyBuilder: const ServiceOverviewEmpty(
          icon: Symbols.inbox_rounded,
          label: 'No torrents on this daemon',
        ),
        data: (items) => Column(
          children: [
            for (final torrent in items.take(2))
              TransmissionTorrentTile.preview(torrent: torrent, sampleAge: age),
          ],
        ),
      ),
    );
  }
}

// ─── 2. Labels ──────────────────────────────────────────────────────────────

class _LabelsSection extends ConsumerWidget {
  const _LabelsSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final labels = ref.watch(transmissionLabelsProvider);
    final count = labels.asData?.value.length;

    return ServiceOverviewSection(
      service: ServiceKey.transmission,
      title: 'Labels',
      subtitle: count == null ? '—' : '$count',
      destination: ServiceTab.labels,
      child: AsyncValueWidget<List<TransmissionLabelTally>>.section(
        value: labels,
        service: ServiceKey.transmission,
        consequence: 'its labels are not shown',
        loadingLabel: 'Loading Transmission labels',
        onRetry: () => ref.invalidate(transmissionTorrentsProvider),
        skeleton: const ServiceOverviewRowsSkeleton(rows: 2),
        isEmpty: (items) => items.isEmpty,
        // Nothing is wrong with a daemon whose owner never filed anything, so
        // the absence costs a line rather than an alarm.
        emptyBuilder: const ServiceOverviewEmpty(
          icon: Symbols.label_off_rounded,
          label: 'Nothing is labeled',
        ),
        data: (items) => Column(
          children: [
            for (final tally in items.take(transmissionLabelsPreviewLimit))
              _LabelRow(tally: tally),
          ],
        ),
      ),
    );
  }
}

class _LabelRow extends StatelessWidget {
  const _LabelRow({required this.tally});

  final TransmissionLabelTally tally;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ServiceOverviewRow(
      spoken: tally.spoken,
      leading: Icon(
        Symbols.sell_rounded,
        size: DesignTokens.sizeIcon,
        // The service accent walked until it can carry ink. A label is not a
        // state, so it takes the service's own colour rather than a tone:
        // painting it through the tone rule would have to pick an arm, and
        // "movies" is not any of the five.
        color: serviceOverviewInk(ServiceKey.transmission, colorScheme),
      ),
      title: tally.label,
      detail: '',
      trailing: '${tally.count}',
    );
  }
}

// ─── 3. Session ─────────────────────────────────────────────────────────────

class _SessionSection extends ConsumerWidget {
  const _SessionSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final facts = ref.watch(transmissionSessionFactsProvider);

    return ServiceOverviewSection(
      service: ServiceKey.transmission,
      title: 'Session',
      // No count and no summary line. The board's subtitle here was the port
      // test's result, which this app cannot run; see the library comment on
      // `transmission_overview_provider.dart` for the three rows that went with
      // it.
      destination: ServiceTab.session,
      child: AsyncValueWidget<List<TransmissionSessionFact>>.section(
        value: facts,
        service: ServiceKey.transmission,
        consequence: 'its session settings are not shown',
        loadingLabel: 'Loading Transmission session settings',
        onRetry: () {
          ref.invalidate(transmissionSessionProvider);
          ref.invalidate(transmissionStatsProvider);
          ref.invalidate(transmissionFreeSpaceProvider);
        },
        skeleton: const ServiceOverviewRowsSkeleton(rows: 3),
        // No empty state: `session-get` and `session-stats` either answer or
        // throw, and a daemon that answered always has these settings. An
        // `isEmpty` here would be a branch nothing can reach.
        data: (items) => Column(
          children: [for (final fact in items) _SessionRow(fact: fact)],
        ),
      ),
    );
  }
}

class _SessionRow extends StatelessWidget {
  const _SessionRow({required this.fact});

  final TransmissionSessionFact fact;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // Through the tone rule, never a raw `AppColors.*`, and walked against the
    // surface these rows actually land on rather than against the scaffold's.
    final tone = statusToneColor(
      colorScheme,
      fact.tone,
      surface: colorScheme.surfaceContainerLow,
    );

    return ServiceOverviewRow(
      spoken: fact.spoken,
      leading: Icon(fact.icon, size: DesignTokens.sizeIcon, color: tone),
      // The value rides the title line and the trailing slot stays empty. That
      // slot is 132pt wide, one line, ellipsised, shaped for a figure like
      // `298 queries`. These values are sentences: at 3× reading size it
      // would hold about seven characters of `Not limited`, and the value is
      // the whole row. On the title line it wraps instead, which is also the
      // shape the board draws this region in.
      title: fact.titleLine,
      detail: fact.detail,
    );
  }
}

// ─── 4. Finished today ──────────────────────────────────────────────────────

class _FinishedTodaySection extends ConsumerWidget {
  const _FinishedTodaySection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finished = ref.watch(transmissionFinishedTodayProvider);
    final count = finished.asData?.value.length;

    return ServiceOverviewSection(
      service: ServiceKey.transmission,
      title: 'Finished today',
      subtitle: count == null ? '—' : '$count',
      // No link, deliberately. The board labels this region's link `History`,
      // and Transmission's bar has no History tab. The daemon keeps no history
      // of its own, only the torrents it still holds, which is exactly why this
      // region is derived from `doneDate` rather than fetched. A link naming a
      // tab that does not exist is a promise the app cannot keep.
      child: AsyncValueWidget<List<TransmissionFinishedItem>>.section(
        value: finished,
        service: ServiceKey.transmission,
        consequence: 'what finished today is not shown',
        loadingLabel: 'Loading what finished today',
        onRetry: () => ref.invalidate(transmissionTorrentsProvider),
        skeleton: const ServiceOverviewRowsSkeleton(rows: 2),
        isEmpty: (items) => items.isEmpty,
        emptyBuilder: const ServiceOverviewEmpty(
          icon: Symbols.done_all_rounded,
          label: 'Nothing finished today',
        ),
        data: (items) => Column(
          children: [for (final item in items) _FinishedRow(item: item)],
        ),
      ),
    );
  }
}

class _FinishedRow extends StatelessWidget {
  const _FinishedRow({required this.item});

  final TransmissionFinishedItem item;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tone = statusToneColor(
      colorScheme,
      item.tone,
      surface: colorScheme.surfaceContainerLow,
    );

    return ServiceOverviewRow(
      spoken: item.spoken,
      // A dot and not a glyph: the row's state is already a word in its detail
      // line, so the mark's only job is to let the eye group the rows by tone.
      leading: Container(
        width: 8,
        height: 8,
        margin: const EdgeInsets.only(top: DesignTokens.sizeDotInset),
        decoration: BoxDecoration(color: tone, shape: BoxShape.circle),
      ),
      title: item.name,
      detail: item.detail,
      trailing: item.ratioLabel,
    );
  }
}
