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
import 'package:cupola/features/services/presentation/services_history.dart'
    show stallClockProvider;
import 'package:cupola/features/deluge/domain/models/deluge_models.dart';
import 'package:cupola/features/deluge/domain/deluge_queue_order.dart';
import 'package:cupola/features/deluge/presentation/deluge_overview_provider.dart';
import 'package:cupola/features/deluge/presentation/deluge_provider.dart';
import 'package:cupola/features/deluge/presentation/deluge_screen.dart'
    show delugeTorrentCountLabel;
import 'package:cupola/features/deluge/presentation/widgets/deluge_torrent_tile.dart';

/// The first tab of Deluge's service home: five regions, in the order and the
/// words of the other torrent clients'. What needs a person, what is moving,
/// how it is filed, how the daemon is configured, what landed today.
///
/// **Needs you is always drawn**, as on the other download rooms: a healthy
/// daemon reads *Nothing stuck or errored* rather than hiding the region.
///
/// **It draws neither the app bar nor the tab bar.** `ServiceHomeScreen` owns
/// the first and `ServiceTabScaffold` the second, both floated above this page
/// as glass bands; this screen reserves the room with [topPadding] instead.
///
/// Regions load and fail independently. All but Session are looks into one
/// answer, so they succeed and fail together; Session reads the settings too,
/// and is the one that can be the odd one out.
class DelugeOverviewScreen extends StatelessWidget {
  const DelugeOverviewScreen({
    super.key,
    this.topPadding = ServiceOverviewPage.hostedTopPadding,
  });

  /// Height of the chrome the host draws above this page.
  final double topPadding;

  @override
  Widget build(BuildContext context) {
    return ServiceOverviewPage(
      service: ServiceKey.deluge,
      topPadding: topPadding,
      refresh: _refresh,
      poller: delugePollingProvider,
      transferActivity: (ref) {
        final torrents = ref.watch(delugeTorrentsProvider).value;
        return torrents == null ? [] : [delugeTransferringSubtitle(torrents)];
      },
      lastQueue: const _TransferringSection(lastKnown: true),
      sections: (ref) => [
        const _DelugeAttention(),
        const _TransferringSection(),
        ServiceOverviewPlaced.side(child: const _LabelsSection()),
        ServiceOverviewPlaced.side(child: const _SessionSection()),
        ServiceOverviewPlaced.side(child: const _FinishedTodaySection()),
      ],
    );
  }
}

class _DelugeAttention extends ConsumerWidget {
  const _DelugeAttention();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reading = ref.watch(delugeTorrentsProvider);
    // The retained value, not only a settled one: a refresh that failed over a
    // list already read still holds the faults, and dropping them would hide a
    // broken torrent behind a Retry the page offers elsewhere.
    final queue = reading.value;
    // The Queue tab's own fault rule, so the two surfaces cannot disagree: an
    // error the daemon reports, or a download with nothing arriving for longer
    // than the stuck threshold.
    final now = ref.watch(stallClockProvider)();
    bool isFault(DelugeTorrent torrent) =>
        DelugeQueueGroup.of(torrent, now) == DelugeQueueGroup.attention;
    final faults = queue?.where(isFault).toList();
    if (faults != null && faults.isNotEmpty) {
      final single = faults.singleOrNull;
      final instance = ref.watch(activeInstanceProvider(ServiceKey.deluge));
      final door =
          single != null &&
              instance != null &&
              single.hash.isNotEmpty &&
              delugeInFlight(single, now: now) != null
          ? AttentionDoor.download(instanceId: instance.id, key: single.hash)
          : const AttentionDoor.tab(ServiceTab.queue);
      return DownloadOverviewNotice(
        title: single == null
            ? '${faults.length} torrents need you'
            : '1 torrent needs you',
        detail: single == null
            ? null
            : joinDisplayParts([single.name, delugeTrouble(single, now)]),
        onReview: () => openAttentionDoor(context, ServiceKey.deluge, door),
      );
    }

    // The resting state, in qBittorrent's own words: a region that is always
    // there, saying in one line that nothing is wrong. No alarm chrome: an
    // empty Needs you is not an error state.
    return ServiceOverviewSection(
      service: ServiceKey.deluge,
      title: 'Needs you',
      subtitle: faults == null ? '—' : '${faults.length}',
      // Every fault here is a torrent, and every torrent lives on the Queue
      // tab, so the destination is honest for all of them.
      destination: ServiceTab.queue,
      child: AsyncValueWidget<List<DelugeTorrent>>.section(
        value: reading,
        service: ServiceKey.deluge,
        consequence: 'what needs you is not shown',
        loadingLabel: 'Loading what needs you',
        onRetry: () => ref.invalidate(delugeSnapshotProvider),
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

/// What a pull re-reads besides the readout (`ServiceOverviewPage`): the three
/// reads themselves. Every region is derived from them and follows.
void _refresh(WidgetRef ref) {
  ref.invalidate(delugeSnapshotProvider);
  ref.invalidate(delugeSessionProvider);
  ref.invalidate(delugeSessionTotalsProvider);
}

// ─── 1. Transferring ────────────────────────────────────────────────────────

class _TransferringSection extends ConsumerWidget {
  const _TransferringSection({this.lastKnown = false});

  final bool lastKnown;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rows = ref.watch(delugeTransferringProvider);
    // The subtitle counts the whole queue rather than the two-row sample.
    final all = ref.watch(delugeTorrentsProvider).value;

    final now = ref.watch(stallClockProvider)();

    if (lastKnown && !rows.hasValue) return const SizedBox.shrink();
    final age = ref.watchQueueReadAge(
      context,
      ServiceKey.deluge,
      underBand: lastKnown || rows.hasError,
    );
    return ServiceOverviewSection.queue(
      service: ServiceKey.deluge,
      title: lastKnown ? 'Last known queue' : 'Queue',
      subtitle: delugeTorrentCountLabel(all?.length),
      child: AsyncValueWidget<List<DelugeTorrent>>.section(
        value: lastKnown ? AsyncData(rows.requireValue) : rows,
        service: ServiceKey.deluge,
        consequence: 'the queue is not shown',
        loadingLabel: 'Loading the Deluge queue',
        onRetry: () => ref.invalidate(delugeSnapshotProvider),
        skeleton: const ServiceOverviewRowsSkeleton(rows: 2),
        isEmpty: (items) => items.isEmpty,
        emptyBuilder: const ServiceOverviewEmpty(
          icon: Symbols.inbox_rounded,
          label: 'No torrents on this daemon',
        ),
        data: (items) => Column(
          children: [
            for (final torrent in items.take(2))
              DelugeTorrentTile.preview(
                torrent: torrent,
                trouble: delugeTrouble(torrent, now),
                sampleAge: age,
              ),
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
    final labels = ref.watch(delugeLabelsProvider);
    final count = labels.asData?.value?.length;
    // No labels and no plugin are different facts: only the second has
    // something to switch on, on the Labels tab.
    final off = labels.hasValue && labels.value == null;

    return ServiceOverviewSection(
      service: ServiceKey.deluge,
      title: 'Labels',
      subtitle: count == null ? '—' : '$count',
      destination: ServiceTab.labels,
      child: AsyncValueWidget<List<DelugeLabelTally>?>.section(
        value: labels,
        service: ServiceKey.deluge,
        consequence: 'its labels are not shown',
        loadingLabel: 'Loading Deluge labels',
        onRetry: () => ref.invalidate(delugeSnapshotProvider),
        skeleton: const ServiceOverviewRowsSkeleton(rows: 2),
        isEmpty: (items) => items?.isEmpty ?? true,
        // Nothing is wrong with a daemon whose owner never filed anything, so
        // the absence costs a line rather than an alarm.
        emptyBuilder: ServiceOverviewEmpty(
          icon: Symbols.label_off_rounded,
          label: off ? 'The Label plugin is off' : 'No labels yet',
        ),
        data: (items) => Column(
          children: [
            for (final tally in (items ?? const <DelugeLabelTally>[]).take(
              delugeLabelsPreviewLimit,
            ))
              _LabelRow(tally: tally),
          ],
        ),
      ),
    );
  }
}

class _LabelRow extends StatelessWidget {
  const _LabelRow({required this.tally});

  final DelugeLabelTally tally;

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
        color: serviceOverviewInk(ServiceKey.deluge, colorScheme),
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
    final facts = ref.watch(delugeSessionFactsProvider);

    return ServiceOverviewSection(
      service: ServiceKey.deluge,
      title: 'Session',
      destination: ServiceTab.session,
      child: AsyncValueWidget<List<DelugeSessionFact>>.section(
        value: facts,
        service: ServiceKey.deluge,
        consequence: 'its session settings are not shown',
        loadingLabel: 'Loading Deluge session settings',
        onRetry: () {
          ref.invalidate(delugeSnapshotProvider);
          ref.invalidate(delugeSessionProvider);
          ref.invalidate(delugeSessionTotalsProvider);
        },
        skeleton: const ServiceOverviewRowsSkeleton(rows: 3),
        // No empty state: a daemon that answered always has these settings.
        data: (items) => Column(
          children: [for (final fact in items) _SessionRow(fact: fact)],
        ),
      ),
    );
  }
}

class _SessionRow extends StatelessWidget {
  const _SessionRow({required this.fact});

  final DelugeSessionFact fact;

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
      // The value rides the title line and the trailing slot stays empty: see
      // [DelugeSessionFact.titleLine].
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
    final finished = ref.watch(delugeFinishedTodayProvider);
    final count = finished.asData?.value.length;

    return ServiceOverviewSection(
      service: ServiceKey.deluge,
      title: 'Finished today',
      subtitle: count == null ? '—' : '$count',
      // No link: the daemon keeps no history, only the torrents it still holds,
      // so there is no tab to send anybody to.
      child: AsyncValueWidget<List<DelugeFinishedItem>>.section(
        value: finished,
        service: ServiceKey.deluge,
        consequence: 'what finished today is not shown',
        loadingLabel: 'Loading what finished today',
        onRetry: () => ref.invalidate(delugeSnapshotProvider),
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

  final DelugeFinishedItem item;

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
