import 'package:go_router/go_router.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/features/services/domain/services_semantics.dart';
import 'package:cupola/core/utils/sample_age.dart';
import 'package:cupola/core/status/read_age.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/providers/async_value_kept.dart';

import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/core/status/lexicon.dart';
import 'package:cupola/core/utils/arr_activity_display.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/sabnzbd/presentation/sabnzbd_overview_provider.dart';
import 'package:cupola/features/sabnzbd/presentation/sabnzbd_provider.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/settings/domain/connection_presentation.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';

/// The first tab of SABnzbd's service home.
///
/// Overview alone carries the identity block and the readouts: Queue, History
/// and Servers are each one kind of record, and then the four regions this
/// client can actually fill: **what needs a person**, **what is downloading
/// now**, **what finished today, failures first**, and **the disk the next
/// grab will fill**.
///
/// **Needs you is always drawn**, as on qBittorrent: a healthy SABnzbd reads
/// *Nothing stuck or errored* rather than hiding the region, so the four
/// download Overviews keep one skeleton whether or not anything is wrong.
///
/// **Queue before History**, which is the board's order and the spine's: the
/// service's own work first, history last. On the wide artboard the queue is
/// the main column and history sits under it; on the narrow one the body is
/// composed fault card → queue → history, and what needs a person is the only
/// thing the board puts above the queue. An earlier draft of this file had
/// them the other way round and
/// described that as the board's order; it is not, and the description was the
/// worse half of the mistake.
///
/// **Servers now live on a dedicated tab**, backed by the configured server
/// reads and their independent volume report. The Overview does not duplicate
/// that table. Warnings remain absent because the current client does not ask
/// SABnzbd for the warning document; a fabricated disk-space alert would be
/// worse than an explicit omission.
///
/// **It draws neither the app bar nor the tab bar.** `ServiceHomeScreen` owns
/// the first and `ServiceTabScaffold` the second, both floated above this page
/// as glass bands so the ambient gradient reads continuously behind them; this
/// screen reserves the room with [topPadding] instead.
///
/// Sections load and fail independently: a SABnzbd that answers `mode=queue`
/// and not `mode=history` still draws its queue, and the region that could not
/// load says so in its own slot rather than taking the page down.
class SabnzbdOverviewScreen extends StatelessWidget {
  const SabnzbdOverviewScreen({
    super.key,
    this.topPadding = ServiceOverviewPage.hostedTopPadding,
  });

  /// Height of the chrome the host draws above this page.
  final double topPadding;

  @override
  Widget build(BuildContext context) {
    return ServiceOverviewPage(
      service: ServiceKey.sabnzbd,
      topPadding: topPadding,
      kpis: (ref) =>
          ref.watch(sabnzbdQueueProvider).whenDataKept(sabnzbdOverviewReadouts),
      refresh: _refresh,
      poller: sabnzbdPollingProvider,
      transferActivity: (ref) {
        final queue = ref.watch(sabnzbdQueueProvider).value;
        if (queue == null) return [];
        final downloading = queue.slots
            .where((slot) => slot.status.toLowerCase() == 'downloading')
            .length;
        return [
          if (downloading > 0) '$downloading downloading',
          if (queue.paused) StateWord.stopped.label,
        ];
      },
      lastQueue: const _QueueSection(lastKnown: true),
      sections: (ref) => [
        const _HistoryAttention(),
        const _QueueSection(),
        ServiceOverviewPlaced.side(child: const _HistoryTodaySection()),
        ServiceOverviewPlaced.side(child: const _DiskSection()),
      ],
    );
  }
}

class _HistoryAttention extends ConsumerWidget {
  const _HistoryAttention();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reading = ref.watch(sabnzbdOverviewHistoryProvider);
    // The retained value, as the History section below reads it: a refresh
    // that failed over a read already answered still holds the faults.
    final history = reading.value;
    final count = history?.failed;

    if (count != null && count > 0) {
      final first = history!.rows.where((entry) => entry.failed).firstOrNull;
      final job = count == 1 ? first?.jobId : null;
      final instance = ref
          .watch(activeInstanceProvider(ServiceKey.sabnzbd))
          ?.id;
      final headline = history.dayCovered
          ? '$count ${count == 1 ? 'download' : 'downloads'} failed today'
          : '$count+ downloads failed today';
      return DownloadOverviewNotice(
        title: headline,
        detail: count == 1 ? first?.detail : null,
        onReview: () {
          final router = GoRouter.maybeOf(context);
          if (router == null) return;
          if (job == null || instance == null) {
            goToServiceTab(context, ServiceKey.sabnzbd, ServiceTab.history);
          } else {
            router.go(
              Uri(
                path: ServiceRoutes.sabnzbdHistory,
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
      service: ServiceKey.sabnzbd,
      title: 'Needs you',
      // No count over a question nobody answered, and a word rather than an em
      // dash after a failure, like the History header below: the header is
      // spoken as "Needs you, <subtitle>", and a dash is heard as nothing.
      subtitle: reading.hasError && history == null
          ? _failureWord(reading.error)
          : history == null
          ? '—'
          : '${history.failed}${history.dayCovered ? '' : '+'}',
      // A failed job lives in history, and History is the tab that lists them.
      destination: ServiceTab.history,
      child: AsyncValueWidget<SabnzbdHistorySection>.section(
        value: reading,
        service: ServiceKey.sabnzbd,
        consequence: 'what needs you is not shown',
        loadingLabel: 'Loading what needs you',
        onRetry: () => ref.invalidate(sabnzbdOverviewHistoryPageProvider),
        skeleton: const ServiceOverviewRowsSkeleton(rows: 2),
        isEmpty: (value) => value.failed == 0,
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
  // The two fetches, then the two derivations. Invalidating only the
  // derivations would recompute them over the cached payloads and leave
  // the page showing the same figures after a deliberate pull.
  ref.invalidate(sabnzbdQueueProvider);
  ref.invalidate(sabnzbdOverviewHistoryPageProvider);
  ref.invalidate(sabnzbdOverviewQueueProvider);
  ref.invalidate(sabnzbdOverviewHistoryProvider);
  ref.invalidate(sabnzbdOverviewDiskProvider);
}

// ─── 1. Queue ───────────────────────────────────────────────────────────────

/// A section's failure in the header's words: `did not answer`, `refused
/// the key`, classified, so a refusal is never read as silence.
String _failureWord(Object? error) => Lexicon.inline(
  failureLabel(
    classifyConnectionFailure(error),
    credential: refusedCredentialOf(ServiceKey.sabnzbd),
    gateway: accessGatewayOf(error),
  ),
);

/// What is downloading now.
///
/// The board labels this region `Queue 4 · drag to reorder`. The handle is
/// **not** drawn: SABnzbd can reorder a queue (`mode=switch`), `SabnzbdClient`
/// cannot, and a drag that silently does nothing is the worst of the three
/// options. The words go with it: a caption promising a gesture that is not
/// wired is the same lie one step quieter.
class _QueueSection extends ConsumerWidget {
  const _QueueSection({this.lastKnown = false});

  final bool lastKnown;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final section = ref.watch(sabnzbdOverviewQueueProvider);
    final data = section.value;

    if (lastKnown && !section.hasValue) return const SizedBox.shrink();
    final age = ref.watchQueueReadAge(
      context,
      ServiceKey.sabnzbd,
      underBand: lastKnown || section.hasError,
    );
    return ServiceOverviewSection.queue(
      service: ServiceKey.sabnzbd,
      title: lastKnown ? 'Last known queue' : 'Queue',
      // `4 jobs · 18.6 GB left · paused`. Paused is stated, never coloured: the
      // user pressed it, and it is the one fact the readout band cannot show
      // now that Speed reads a legitimate `0 B/s`.
      //
      // `not answering` rather than an em dash after a failure, and no subtitle
      // at all while it loads, for the reason the History header gives: the
      // header is spoken as "Queue, <subtitle>", and a dash is heard as nothing
      // or as "em dash" (where the job count is simply not known yet, saying
      // nothing is the truthful shape).
      subtitle: section.hasError && data == null
          ? _failureWord(section.error)
          : data == null
          ? null
          : joinDisplayParts([
              data.total == 1 ? '1 job' : '${data.total} jobs',
              data.sizeLeftLabel,
              if (data.paused) StateWord.stopped.inline,
            ]),
      child: AsyncValueWidget<SabnzbdQueueSection>.section(
        value: lastKnown ? AsyncData(section.requireValue) : section,
        service: ServiceKey.sabnzbd,
        consequence: 'its queue is not shown',
        loadingLabel: 'Loading the queue',
        onRetry: () => ref.invalidate(sabnzbdQueueProvider),
        skeleton: const ServiceOverviewRowsSkeleton(rows: 2),
        isEmpty: (value) => value.rows.isEmpty,
        emptyBuilder: const ServiceOverviewEmpty(
          icon: Symbols.download_done_rounded,
          label: 'Nothing in the queue',
        ),
        data: (value) => Column(
          children: [
            for (final row in value.rows.take(2))
              _QueueRow(
                row: row,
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
  const _QueueRow({required this.row, required this.lastKnown, this.age});

  final bool lastKnown;
  final Duration? age;

  final SabnzbdQueueRow row;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tone = statusToneColor(
      colorScheme,
      row.tone,
      surface: colorScheme.surfaceContainerLow,
    );

    final detail = lastKnown
        ? age == null
              ? 'Last known reading'
              : 'Last read ${formatDurationAge(age!)}'
        : row.detail;

    return ServiceOverviewRow(
      spoken: lastKnown
          ? joinSpokenParts([row.name, detail, row.percentLabel])
          : row.spoken,
      leading: Container(
        width: 8,
        height: 8,
        margin: const EdgeInsets.only(top: DesignTokens.sizeDotInset),
        decoration: BoxDecoration(color: tone, shape: BoxShape.circle),
      ),
      title: row.name,
      // A failed job is the reason this section is on the page at all; a queued
      // one, or one par2 is repairing on its way to done, is not, and only the
      // fault takes the ink.
      titleColor: row.isFault ? tone : null,
      detail: detail,
      // The progress figure the board draws on the right of each row. The
      // per-job *rate* beside it on the board is not here: SABnzbd reports one
      // rate for the whole queue, so a per-row one could only be invented.
      trailing: row.percentLabel,
      progress: row.progress,
    );
  }
}

// ─── 2. History today ───────────────────────────────────────────────────────

/// What finished today, failures first.
class _HistoryTodaySection extends ConsumerWidget {
  const _HistoryTodaySection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final section = ref.watch(sabnzbdOverviewHistoryProvider);
    final data = section.value;

    return ServiceOverviewSection(
      service: ServiceKey.sabnzbd,
      title: 'History',
      // `today · 12 completed · 1 failed`, over the whole window rather than
      // over the four rows drawn.
      //
      // The `+` is the honest half: SABnzbd answers a page, and when that page
      // never reached yesterday the counts are a floor rather than the day, so
      // the header reads `today · 100+ completed` instead of a total the fetch
      // cannot stand behind. See `SabnzbdHistorySection.dayCovered`.
      //
      // A word, never an em dash, in the two states with no counts: the header
      // is read out as "History, <subtitle>", and "History, em dash" is what a
      // listener gets where a viewer at least sees a skeleton. `today` is true
      // while it loads, and `not answering` is true after it failed. The
      // failure clause disappears at zero: `0 failed` is the normal state of a
      // healthy day and does not deserve a place in a header.
      subtitle: section.hasError && data == null
          ? _failureWord(section.error)
          : data == null
          ? 'today'
          : joinDisplayParts([
              'today',
              '${data.completed}${data.dayCovered ? '' : '+'} completed',
              if (data.failed > 0)
                '${data.failed}${data.dayCovered ? '' : '+'} failed',
            ]),
      destination: ServiceTab.history,
      child: AsyncValueWidget<SabnzbdHistorySection>.section(
        value: section,
        service: ServiceKey.sabnzbd,
        consequence: "today's downloads are not shown",
        loadingLabel: "Loading today's downloads",
        onRetry: () => ref.invalidate(sabnzbdOverviewHistoryPageProvider),
        skeleton: const ServiceOverviewRowsSkeleton(rows: 2),
        isEmpty: (value) => value.rows.isEmpty,
        // Nothing failed and nothing is missing: the day has simply been quiet,
        // and saying so is not an error state.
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

  final SabnzbdHistoryEntry entry;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // Through the tone rule, never a raw `AppColors.*`: the walk is what keeps
    // amber legible on the light theme's paper, where the raw token sits at
    // 2.4:1.
    final tone = statusToneColor(
      colorScheme,
      entry.tone,
      surface: colorScheme.surfaceContainerLow,
    );

    return ServiceOverviewRow(
      spoken: entry.spoken,
      // A dot rather than a glyph per state. SABnzbd's status vocabulary is
      // open-ended (it gains words between releases), and an icon table that
      // has to guess for an unknown one draws a picture that is wrong rather
      // than absent. The state is in the detail line as a word, so the colour
      // is a scan marker and not the only channel.
      leading: Container(
        width: 8,
        height: 8,
        margin: const EdgeInsets.only(top: DesignTokens.sizeDotInset),
        decoration: BoxDecoration(color: tone, shape: BoxShape.circle),
      ),
      title: '${entry.name}\u00A0· ${entry.event}',
      // Only a fault colours its title. A completed row is the resting state of
      // this section and wearing green ink would make a quiet day look like an
      // announcement.
      titleColor: entry.failed ? tone : null,
      detail: entry.detail,
    );
  }
}

// ─── 3. Disk ────────────────────────────────────────────────────────────────

/// How much room is left where the next download lands.
///
/// The row every torrent Overview has had from the start, and the one figure a
/// usenet user reads before starting a 40 GB grab. It was already in the
/// payload the Queue section reads (it is what tells a paused queue apart from
/// one the disk stopped), so drawing it costs no request.
///
/// No link: SABnzbd's bar has no Disk tab, and a heading over nothing is a
/// promise the app cannot keep.
class _DiskSection extends ConsumerWidget {
  const _DiskSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final disk = ref.watch(sabnzbdOverviewDiskProvider);
    // Folded from the queue's own answer, so a queue that failed is said once,
    // by the Queue section above this one: a second line naming the same cause
    // in the same page is the page repeating itself.
    if (disk.hasError) return const SizedBox.shrink();

    return ServiceOverviewSection(
      service: ServiceKey.sabnzbd,
      title: 'Disk',
      child: AsyncValueWidget<SabnzbdDiskFact>.section(
        value: disk,
        service: ServiceKey.sabnzbd,
        consequence: 'the free space is not shown',
        loadingLabel: 'Loading free space',
        onRetry: () => ref.invalidate(sabnzbdQueueProvider),
        skeleton: const ServiceOverviewRowsSkeleton(rows: 1),
        data: (fact) => _DiskRow(fact: fact),
      ),
    );
  }
}

class _DiskRow extends StatelessWidget {
  const _DiskRow({required this.fact});

  final SabnzbdDiskFact fact;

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
