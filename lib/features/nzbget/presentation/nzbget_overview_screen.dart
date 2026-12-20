import 'package:go_router/go_router.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/features/services/domain/services_semantics.dart';
import 'package:cupola/core/utils/sample_age.dart';
import 'package:cupola/core/status/read_age.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/nzbget/presentation/nzbget_overview_provider.dart';
import 'package:cupola/features/nzbget/presentation/nzbget_provider.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';

/// The first tab of NZBGet's service home.
///
/// Overview alone carries the identity block and the readouts: every other tab
/// is a view of one kind of record, and then the four regions this client can
/// actually fill: what needs a person, History, Queue and the Disk.
///
/// **That is a deliberate deviation from both NZBGet artboards**, which draw
/// Queue above History (`HomeNzbgetMobile.dc.html` stacks `Queue / 1
/// downloading · 1 post-processing` over `History / failed first`, and the
/// desktop board does the same). The reason is the rule that outranks the
/// board's stacking order here: a failed download is the only thing on an
/// NZBGet page that needs a person, and a queue that is 56% of the way through
/// needs nobody. What needs a decision comes before what is merely outstanding.
/// That is the rule the \*arr Overviews follow when they put Needs you
/// above Recently added, and the same call the SABnzbd twin makes. The board's
/// own "failed first" instruction inside the History region is that rule one
/// level down; this applies it one level up.
///
/// Servers, Feeds and Messages have dedicated tab screens backed by the client.
/// They are intentionally not duplicated in this Overview, which stays a
/// compact queue/history summary. Disk free is drawn by the Disk region from
/// the `status` field it is already parsed from, and the news servers live on
/// their own tab, read from the `config` document the client already fetches.
///
/// **It draws neither the app bar nor the tab bar.** The host owns both as
/// glass bands floated above this page so the ambient gradient reads
/// continuously behind them; this screen reserves the room with [topPadding]
/// instead.
///
/// Sections load independently and fail independently: an NZBGet that answers
/// `listgroups` and not `history` still draws its queue, and the region that
/// could not load says so in its own slot rather than taking the page with it.
class NzbgetOverviewScreen extends StatelessWidget {
  const NzbgetOverviewScreen({
    super.key,
    this.topPadding = ServiceOverviewPage.hostedTopPadding,
  });

  /// Height of the chrome the host draws above this page.
  final double topPadding;

  @override
  Widget build(BuildContext context) {
    return ServiceOverviewPage(
      service: ServiceKey.nzbget,
      topPadding: topPadding,
      refresh: _refresh,
      poller: nzbgetPollingProvider,
      transferActivity: (ref) {
        final queue = ref.watch(nzbgetOverviewQueueProvider).value;
        return [
          if ((queue?.downloading ?? 0) > 0)
            '${queue!.downloading} downloading',
          if ((queue?.postProcessing ?? 0) > 0)
            '${queue!.postProcessing} processing',
        ];
      },
      lastQueue: const _QueueSection(lastKnown: true),
      sections: (ref) => [
        // The shared rail, not a private one: Speed, Queue, Remaining and
        // Status are the same four figures the stack matrix shows for this
        // service, and a second copy computed here would be free to drift.
        // The board's sixth tile ("no limit" under Speed) is not drawn: the
        // client can set a rate and cannot read the one in force. Disk free is
        // the Disk region below, in the same words the two torrent Overviews
        // use, so a queue stopped by a full disk has both readings on one page.

        const _HistoryAttention(),
        const _QueueSection(),
        ServiceOverviewPlaced.side(child: const _HistorySection()),
        ServiceOverviewPlaced.side(child: const _DiskSection()),
      ],
    );
  }
}

class _HistoryAttention extends ConsumerWidget {
  const _HistoryAttention();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reading = ref.watch(nzbgetOverviewHistoryProvider);
    // The retained value, as the History section below reads it: a refresh
    // that failed over a read already answered still holds the faults.
    final history = reading.value;
    final count = history == null ? null : history.failed + history.warned;

    if (count != null && count > 0) {
      final first = history!.rows
          .where((entry) => entry.outcome.isFault)
          .firstOrNull;
      final job = count == 1 ? first?.jobId : null;
      final instance = ref.watch(activeInstanceProvider(ServiceKey.nzbget))?.id;
      final headline = count == 1
          ? '1 download needs you'
          : '$count downloads need you';
      return DownloadOverviewNotice(
        title: headline,
        detail: count == 1 ? first?.detail : null,
        onReview: () {
          final router = GoRouter.maybeOf(context);
          if (router == null) return;
          if (job == null || instance == null) {
            goToServiceTab(context, ServiceKey.nzbget, ServiceTab.history);
          } else {
            router.go(
              Uri(
                path: ServiceRoutes.nzbgetHistory,
                queryParameters: {'job': job, 'instance': instance},
              ).toString(),
            );
          }
        },
      );
    }

    // The resting state, in qBittorrent's own words: a region that is always
    // there, saying in one line that nothing is wrong.
    return ServiceOverviewSection(
      service: ServiceKey.nzbget,
      title: 'Needs you',
      // `—` while the history is in flight or after it failed: `0` over an
      // unanswered question is a claim nobody made.
      subtitle: count == null ? '—' : '$count',
      // A failed job lives in history, and History is the tab that lists them.
      destination: ServiceTab.history,
      child: AsyncValueWidget<NzbgetHistorySection>.section(
        value: reading,
        service: ServiceKey.nzbget,
        consequence: 'what needs you is not shown',
        loadingLabel: 'Loading what needs you',
        onRetry: () => ref.invalidate(nzbgetHistoryProvider),
        skeleton: const ServiceOverviewRowsSkeleton(rows: 2),
        isEmpty: (value) => value.failed + value.warned == 0,
        emptyBuilder: const ServiceOverviewEmpty(
          icon: Symbols.check_circle_rounded,
          label: 'Nothing stuck or errored',
        ),
        // A failure was drawn above, as the notice, so the list that gets here
        // holds none and the empty state above is the one that draws. The arm
        // exists because `isEmpty` cannot be the only one.
        data: (value) => const SizedBox.shrink(),
      ),
    );
  }
}

/// What a pull re-reads besides the readout (`ServiceOverviewPage`).
void _refresh(WidgetRef ref) {
  // The three source calls, then the two derived regions. Invalidating
  // the sources alone would be enough. The derived providers watch them.
  // But naming all five keeps a pull-to-refresh honest if one of them
  // is ever given its own fetch.
  ref.invalidate(nzbgetStatusProvider);
  ref.invalidate(nzbgetQueueProvider);
  ref.invalidate(nzbgetHistoryProvider);
  ref.invalidate(nzbgetOverviewHistoryProvider);
  ref.invalidate(nzbgetOverviewQueueProvider);
  ref.invalidate(nzbgetOverviewDiskProvider);
}

// ─── 1. History ─────────────────────────────────────────────────────────────

/// What finished today, faults first.
class _HistorySection extends ConsumerWidget {
  const _HistorySection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final section = ref.watch(nzbgetOverviewHistoryProvider);
    // `AsyncValue.value`, never `asData?.value`: `asData` is null for an
    // `AsyncError` and for an `AsyncLoading` that is still carrying the
    // previous data, while `AsyncValueWidget` draws that retained readout at
    // full ink under the unreachable band. With `asData` the header would print
    // "today · —" over three rows stating the very figures it claims not to
    // know, on every pull-to-refresh, and for as long as the box stays off the
    // network. (`value` is riverpod 3's spelling of riverpod 2's `valueOrNull`;
    // the four earlier Overviews still use `asData?.value` and inherit the bug.)
    final data = section.value;

    return ServiceOverviewSection(
      service: ServiceKey.nzbget,
      title: 'History',
      // "today · —" while it loads or after it failed. A "0 completed" printed
      // over an unanswered question is a claim nobody made, and on this
      // section it would be the *reassuring* claim, which is the worse of the
      // two mistakes.
      subtitle: data == null ? 'today\u00A0· —' : data.subtitle,
      destination: ServiceTab.history,
      child: AsyncValueWidget<NzbgetHistorySection>.section(
        value: section,
        service: ServiceKey.nzbget,
        consequence: "today's downloads are not shown",
        loadingLabel: "Loading today's downloads",
        onRetry: () => ref.invalidate(nzbgetHistoryProvider),
        skeleton: const ServiceOverviewRowsSkeleton(rows: 2),
        isEmpty: (value) => value.rows.isEmpty,
        // A resting state wears no alarm chrome: a day with nothing finished on
        // it is not an error.
        emptyBuilder: const ServiceOverviewEmpty(
          icon: Symbols.history_rounded,
          label: 'Nothing finished today',
        ),
        data: (value) => Column(
          children: [for (final entry in value.rows) _HistoryRow(entry: entry)],
        ),
      ),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({required this.entry});

  final NzbgetHistoryEntry entry;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // Through the tone rule, never a raw `AppColors.*`: amber is a fault, and a
    // job NZBGet deleted on purpose (a dupe, a manual removal) is neutral by
    // construction. The surface is named because this row sits on the page's
    // own container and the walk is measured against what the ink lands on.
    final tone = statusToneColor(
      colorScheme,
      entry.tone,
      surface: colorScheme.surfaceContainerLow,
    );

    final door = entry.door;

    return ServiceOverviewRow(
      spoken: entry.spoken,
      leading: Container(
        width: 8,
        height: 8,
        margin: const EdgeInsets.only(top: DesignTokens.sizeDotInset),
        decoration: BoxDecoration(color: tone, shape: BoxShape.circle),
      ),
      title: entry.headline,
      // Only a fault carries its tone into the title. A row that merely
      // succeeded reads in ordinary ink, so a green page has one colour on it
      // and the amber lines are the ones the eye lands on, which is the whole
      // reason this section leads with them.
      titleColor: entry.outcome.isFault ? tone : null,
      detail: entry.detail,
      // A fault leads to the History tab, which lists it; a job that finished
      // as asked, or was removed on purpose, is only read.
      onTap: door == null
          ? null
          : () => openAttentionDoor(context, ServiceKey.nzbget, door),
      doorHint: door == null
          ? null
          : attentionDoorHint(ServiceKey.nzbget, door),
    );
  }
}

// ─── 2. Queue ───────────────────────────────────────────────────────────────

/// What is downloading now.
class _QueueSection extends ConsumerWidget {
  const _QueueSection({this.lastKnown = false});

  final bool lastKnown;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final section = ref.watch(nzbgetOverviewQueueProvider);
    // `AsyncValue.value` for the reason spelled out on the History section: a
    // retained readout drawn under the fault band must not be contradicted by
    // an em dash in the header above it.
    final data = section.value;

    if (lastKnown && !section.hasValue) return const SizedBox.shrink();
    final age = ref.watchQueueReadAge(
      context,
      ServiceKey.nzbget,
      underBand: lastKnown || section.hasError,
    );
    return ServiceOverviewSection.queue(
      service: ServiceKey.nzbget,
      title: lastKnown ? 'Last known queue' : 'Queue',
      subtitle: lastKnown
          ? null
          : data == null
          ? '—'
          : data.subtitle,
      child: AsyncValueWidget<NzbgetQueueSection>.section(
        value: lastKnown ? AsyncData(section.requireValue) : section,
        service: ServiceKey.nzbget,
        consequence: 'its queue is not shown',
        loadingLabel: 'Loading the queue',
        onRetry: () => ref.invalidate(nzbgetQueueProvider),
        skeleton: const ServiceOverviewRowsSkeleton(rows: 2),
        isEmpty: (value) => value.rows.isEmpty,
        emptyBuilder: const ServiceOverviewEmpty(
          icon: Symbols.download_done_rounded,
          label: 'Nothing in the queue',
        ),
        data: (value) => Column(
          children: [
            for (final entry in value.rows.take(2))
              _QueueRow(
                entry: entry,
                lastKnown: lastKnown || section.hasError,
                age: age,
              ),
          ],
        ),
      ),
    );
  }
}

class _QueueRow extends StatelessWidget {
  const _QueueRow({required this.entry, required this.lastKnown, this.age});

  final bool lastKnown;
  final Duration? age;

  final NzbgetQueueEntry entry;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tone = statusToneColor(
      colorScheme,
      entry.tone,
      surface: colorScheme.surfaceContainerLow,
    );

    final detail = lastKnown
        ? age == null
              ? 'Last known reading'
              : 'Last read ${formatDurationAge(age!)}'
        : entry.detail;

    return ServiceOverviewRow(
      spoken: lastKnown
          ? joinSpokenParts([entry.name, detail, entry.percentLabel])
          : entry.spoken,
      leading: Icon(entry.icon, size: DesignTokens.sizeIcon, color: tone),
      title: entry.name,
      detail: detail,
      // The figure on the right, capped by the shared row so an accessibility
      // reading size ellipsises it instead of overflowing. Null (not "0%")
      // when NZBGet reported no size for the job.
      trailing: entry.percentLabel,
      progress: entry.progress,
    );
  }
}

// ─── 3. Disk ────────────────────────────────────────────────────────────────

/// How much room is left where the next download lands.
///
/// Both torrent Overviews have drawn this from the start, and it is the figure
/// a user reads before starting a large grab. NZBGet answers it on the `status`
/// call the rail already makes (it is also what tells a paused queue apart from
/// one the disk stopped), so drawing it costs no request.
///
/// No link: NZBGet's bar has no Disk tab.
class _DiskSection extends ConsumerWidget {
  const _DiskSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final disk = ref.watch(nzbgetOverviewDiskProvider);

    return ServiceOverviewSection(
      service: ServiceKey.nzbget,
      title: 'Disk',
      child: AsyncValueWidget<NzbgetDiskFact>.section(
        value: disk,
        service: ServiceKey.nzbget,
        consequence: 'the free space is not shown',
        loadingLabel: 'Loading free space',
        onRetry: () => ref.invalidate(nzbgetStatusProvider),
        skeleton: const ServiceOverviewRowsSkeleton(rows: 1),
        data: (fact) => _DiskRow(fact: fact),
      ),
    );
  }
}

class _DiskRow extends StatelessWidget {
  const _DiskRow({required this.fact});

  final NzbgetDiskFact fact;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // Through the tone rule: a full disk is the one fault here, and the same
    // amber the Status readout would wear for it.
    final tone = statusToneColor(
      colorScheme,
      fact.full ? StatusTone.warning : StatusTone.neutral,
      surface: colorScheme.surfaceContainerLow,
    );

    return ServiceOverviewRow(
      spoken: fact.spoken,
      leading: Icon(
        Symbols.sd_storage_rounded,
        size: DesignTokens.sizeIcon,
        color: tone,
      ),
      // The value rides the title line, as Transmission's Session region draws
      // the same fact: the trailing slot is one line and ellipsises, and these
      // values are prose beside a folder name.
      title: fact.titleLine,
      detail: fact.detail,
    );
  }
}
