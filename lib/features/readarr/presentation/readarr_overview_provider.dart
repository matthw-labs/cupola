/// What the Readarr Overview reads, and the pure functions that shape it.
///
/// **This is what the client can actually ask Readarr, not the whole board.**
/// Each region is derived from a call the client really makes:
/// `getAuthors()` (already loading for the KPI rail), `getQueue()`,
/// `getHistory()` and `getCutoffPage()` from `ArrActivityMixin`. Two regions
/// live elsewhere:
///
///  * **Coming up** is the calendar's (`arr_coming_up.dart`): `GET
///    /api/v1/calendar` is the read behind the Calendar tab, and a book's
///    release date is the book's, never the author's the library lists.
///  * **Root folders** is the shared section (`ArrRootFoldersSection`), which
///    reads `fetchRootFolders()` for all four \*arrs.
///
/// **Recently added** is the author list the rail above already reads: a
/// `ReadarrAuthor` carries `added` and `images`, so the rail is one
/// granularity coarser than the board's (authors, where it draws books) for
/// the same reason Lidarr's is (there is no library-wide book read here).
///
/// Every windowing rule lives in a top-level pure function taking an explicit
/// `now`, so the boundaries are unit-testable without a clock or a container,
/// the same shape `radarr_overview_provider.dart` established.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/utils/parallel_reads.dart';
import 'package:cupola/core/api/base_arr_service.dart';
import 'package:cupola/core/providers/provider_retry.dart';
import 'package:cupola/core/status/lexicon.dart';
import 'package:cupola/core/status/media_status.dart';
import 'package:cupola/core/utils/arr_activity_display.dart';
import 'package:cupola/core/utils/arr_overview.dart';
import 'package:cupola/core/utils/date_format.dart' show formatRelativeDateTime;
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/features/readarr/domain/models/readarr_models.dart';
import 'package:cupola/features/readarr/presentation/readarr_provider.dart';
import 'package:cupola/features/services/domain/arr_health.dart';
import 'package:cupola/features/services/domain/attention_door.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/services/domain/wanted_view.dart';
import 'package:cupola/features/services/presentation/arr_health_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// One page of history, and deliberately only one.
///
/// `getAllHistory()` walks up to fifty pages of two hundred and fifty records
/// to answer a question about the last few hours.
const int readarrHistoryPageSize = 20;

/// Rows the History today section draws.
const int readarrHistoryTodayLimit = 3;

/// Authors on the Recently added rail.
const int readarrRecentlyAddedLimit = 6;

/// One page of a backlog endpoint.
///
/// Nothing here reads a backlog *record*: the row prints the envelope's
/// `totalRecords` and the rows are discarded. The default page rather than a
/// page of one, because the size is what every other \*arr caller in the app
/// asks for and a one-row page is the kind of request a fork answers oddly.
const int readarrBacklogPageSize = 20;

// ─── Titles ─────────────────────────────────────────────────────────────────

/// The name of the thing a Readarr queue or history record is about.
///
/// `arrPrimaryMediaTitle` has a book arm and would answer the same thing; this
/// stays as the name the Overview's own functions read, so their callers do not
/// depend on which shared helper happens to have grown which arm.
///
/// Book before author because the book is the subject: `Import failed ·
/// Orbital` is the sentence the board writes, and "Import failed · Samantha
/// Harvey" would name the wrong noun. `sourceTitle`/`title` last, because the
/// raw release name (`Orbital.2023.RETAIL.EPUB-XYZ`) is what the record carries
/// when the server could not match it to anything: true, and the least
/// readable of the three.
String readarrRecordTitle(Map<String, dynamic> record) {
  return stringOrNull(mapOrNull(record['book'])?['title']) ??
      stringOrNull(mapOrNull(record['author'])?['authorName']) ??
      arrReleaseTitle(record) ??
      'Unknown release';
}

// ─── Recently added ─────────────────────────────────────────────────────────

/// The newest [limit] authors added, newest first.
///
/// **Authors, where the board draws books**, and the substitution is the honest
/// half of a blocked section rather than a shortcut: the board's rail is six
/// book covers, which needs a library-wide `GET /api/v1/book` this client has
/// no method for (and Readarr's metadata host no longer answers to caption
/// one). The author list is already loaded for the KPI rail, carries `added`,
/// and captions with a fact the model really holds (the book counts
/// `readarrAuthorCaption` prints).
///
/// An author with no parseable `added` is dropped rather than sorted to one
/// end: the rail claims to be ordered by when things arrived, and an entry with
/// no arrival time cannot honour that claim in either direction.
List<ReadarrAuthor> readarrRecentlyAdded(
  List<ReadarrAuthor> authors, {
  int limit = readarrRecentlyAddedLimit,
}) {
  final dated = <(DateTime, ReadarrAuthor)>[];
  for (final author in authors) {
    final added = parseLocalInstant(author.added);
    if (added != null) dated.add((added, author));
  }
  dated.sort((a, b) => b.$1.compareTo(a.$1));
  return List.unmodifiable(dated.take(limit).map((entry) => entry.$2));
}

/// The newest arrivals, off [readarrAuthorsProvider].
final readarrRecentlyAddedProvider =
    FutureProvider.autoDispose<List<ReadarrAuthor>>((ref) async {
      final authors = await ref.watch(readarrAuthorsProvider.future);
      return readarrRecentlyAdded(authors);
      // Its source carries the flag, so this does.
    }, retry: noProviderRetry);

// ─── Needs you ──────────────────────────────────────────────────────────────

/// The four conditions this screen can derive today, and their tones.
///
/// The tones are the point of the enum. Two of these are faults and two are
/// backlog, and the five-arm rule paints the pairs differently: collapsing them
/// into a single "attention" colour is how a pile of missing books ends up
/// wearing the same amber as a broken import.
enum ReadarrAttentionKind implements ArrAttentionKind {
  /// One of Readarr's own health checks, at the error level: something stops it
  /// working (no indexer, a folder gone). A fault, and first: what it stops is
  /// everything below.
  health(StatusTone.warning, Symbols.monitor_heart_rounded),

  /// Readarr grabbed the release and could not move it into the library.
  importFailed(StatusTone.warning, Symbols.file_download_off_rounded),

  /// The transfer is not moving. A fault: the user did not ask for this.
  stalled(StatusTone.warning, Symbols.sync_problem_rounded),

  /// Monitored books with no file on disk. Backlog, so neutral: nothing is
  /// broken, there is simply work outstanding.
  missingBooks(StatusTone.neutral, Symbols.menu_book_rounded),

  /// Books on disk in a format below the quality cutoff. Backlog again: the
  /// book is readable today and Readarr is merely still looking for a better
  /// copy.
  belowCutoff(StatusTone.neutral, Symbols.upgrade_rounded);

  const ReadarrAttentionKind(this.tone, this.icon);

  @override
  final StatusTone tone;

  @override
  final IconData icon;
}

/// One row of Needs you or Wanted (`ArrAttentionItem`).
typedef ReadarrAttentionItem = ArrAttentionItem<ReadarrAttentionKind>;

// There is no standing "upstream is archived" row here, and its absence is
// deliberate. It was a constant: derived from nothing, confirmed by no request
// and clearable by none, pushed onto the head of this list on every load, so
// the section's count could never read below 1 and the resting state
// ("Nothing needs you") was unreachable by construction. A permanent,
// undismissable row inside a section named for things that need you teaches the
// user to stop reading the count, which is the one part of the section visible
// without scrolling. The board (`HomeReadarr.dc.html`) draws no such row. The
// fact itself is true and is stated where a fact about the service belongs:
// `readarr_service.dart` and `service_tab.dart`, not in the fault list.

/// Reads the faults out of a page of **raw** `/queue` records.
///
/// Raw, because `ArrQueueSnapshot` folds a queue down to one entry per media id
/// and keeps neither the release title nor `added`, and these rows are
/// entirely made of those two.
///
/// Stalled is tested before import: a transfer that is not moving has not
/// reached the import stage at all, and Readarr marks both with the same
/// `trackedDownloadStatus: warning`.
///
/// Several downloads in one of the two states are one row (`3 downloads
/// stuck`, the titles in the detail) whose door is the Queue tab, which lists
/// them all; one of a kind keeps its own row and opens its own page. The
/// records of one download count once. [instanceId] is the connection the
/// records were read from, which a download's page is addressed by, and
/// [cutShort] says the walk stopped on a full page, so a count taken in it is
/// a floor.
List<ReadarrAttentionItem> readarrQueueFaults(
  List<Map<String, dynamic>> records, {
  required DateTime now,
  String instanceId = '',
  bool cutShort = false,
}) {
  final items = <ReadarrAttentionItem>[];
  for (final record in records) {
    final title = readarrRecordTitle(record);
    final when = parseLocalInstant(stringOrNull(record['added']));
    final age = when == null ? null : formatRelativeDateTime(when, now: now);
    final message =
        stringOrNull(record['errorMessage']) ?? arrQueueWarningMessage(record);
    final door = arrQueueRecordDoor(record, instanceId: instanceId);

    if (isStalledRecord(record)) {
      items.add(
        ReadarrAttentionItem(
          kind: ReadarrAttentionKind.stalled,
          headline: '${StateWord.stuck.label}\u00A0· $title',
          detail: joinDisplayParts([
            stringOrNull(record['downloadClient']),
            message,
            age,
          ]),
          door: door,
          subject: title,
        ),
      );
      continue;
    }

    if (isImportFaultRecord(record)) {
      items.add(
        ReadarrAttentionItem(
          kind: ReadarrAttentionKind.importFailed,
          headline: 'Import failed\u00A0· $title',
          detail: joinDisplayParts([message, age]),
          door: door,
          subject: title,
        ),
      );
    }
  }
  return foldAttention<ReadarrAttentionItem, ReadarrAttentionKind>(
    items,
    kindOf: (item) => item.kind,
    // The download a row is: the books of one torrent are one fault.
    identityOf: (item) => item.door ?? item,
    merge: (kind, members) {
      final words = kind == ReadarrAttentionKind.stalled
          ? stuckDownloadsWords(members.length, floor: cutShort)
          : failedImportsWords(members.length, floor: cutShort);
      return ReadarrAttentionItem(
        kind: kind,
        headline: words.headline,
        spokenHeadline: words.spoken,
        detail: attentionNames(members.map((member) => member.subject ?? '')),
        door: const AttentionDoor.tab(ServiceTab.queue),
        count: members.length,
      );
    },
  );
}

/// The backlog row (books with no file), or null when there is none.
///
/// **Derived from the author list, not from `wanted/missing`, and that is a
/// deliberate choice about agreement rather than about accuracy.** The KPI rail
/// two inches above this row prints `Missing` from exactly this arithmetic
/// (`service_kpi_provider.dart`, `_readarrKpis`); asking `wanted/missing` for
/// its envelope total would put a second, differently-derived figure under the
/// same word on the same screen: monitored-filtered on one side and not on the
/// other, and two numbers that disagree teach the user to trust neither.
///
/// The sums are taken before the clamp, not after, for the same reason: it is
/// the rail's arithmetic character for character, so the two figures cannot
/// drift apart on a server whose statistics are odd.
///
/// "across N authors" counts the authors carrying a gap, which is the one part
/// of the board's phrasing only the author list can answer at all.
ReadarrAttentionItem? readarrMissingBooksItem(List<ReadarrAuthor> authors) {
  var books = 0;
  var files = 0;
  var authorsWithGaps = 0;
  for (final author in authors) {
    books += author.bookCount;
    files += author.bookFileCount;
    if (author.bookCount > author.bookFileCount) authorsWithGaps++;
  }
  final missing = (books - files).clamp(0, books);
  if (missing <= 0) return null;

  return ReadarrAttentionItem(
    kind: ReadarrAttentionKind.missingBooks,
    headline: missing == 1
        ? '1 book missing a file'
        : '$missing books missing a file',
    // "across N authors", not "monitored": the figure above is not filtered by
    // `monitored`, and a word in the headline that the arithmetic does not
    // honour is the same lie as a wrong number.
    detail: authorsWithGaps == 1
        ? 'across 1 author'
        : 'across $authorsWithGaps authors',
    door: const AttentionDoor.tab(ServiceTab.wanted),
  );
}

/// The upgrade backlog row (books on disk below the quality cutoff), or null
/// when there is none.
///
/// Takes the **envelope total**, never `records.length`: `wanted/cutoff`
/// answers twenty rows by default, so a count taken from the page said "20
/// books below cutoff" for every library with more than twenty. A null total is
/// a server that did not say, and says nothing: `getCutoffPage` already
/// degrades a fork that does not serve the endpoint to a null total for exactly
/// this reason, so "no answer" and "none" cannot come out as the same row.
///
/// Neutral, like the missing row. Nothing is broken: the book is on disk and
/// readable today, Readarr is merely still looking for a better copy. The
/// board's detail names the formats (`epub wanted, have azw3`), which needs a
/// per-book read the envelope cannot give without claiming one row's formats
/// speak for the rest, so the row states the standing fact instead.
///
/// Its door is the Wanted tab on Cutoff unmet, as the other three take it:
/// Readarr's Wanted tab reads `getAllCutoff()` for that list, so the row opens
/// exactly the books it counted.
ReadarrAttentionItem? readarrBelowCutoffItem(int? total) {
  if (total == null || total <= 0) return null;
  return ReadarrAttentionItem(
    kind: ReadarrAttentionKind.belowCutoff,
    headline: total == 1
        ? '1 book below your quality cutoff'
        : '$total books below your quality cutoff',
    detail: 'Readarr keeps searching for an upgrade',
    door: const AttentionDoor.tab(ServiceTab.wanted, view: WantedView.cutoff),
  );
}

/// The raw `/queue` walk, with its envelope.
///
/// Its own rather than `readarrQueueProvider`, which the KPI rail awaits
/// inside a `catch` and keeps for the life of the app under `noProviderRetry`;
/// this one goes with the section, and a section that cannot read the queue
/// has to *say so* rather than claim nothing is wrong. The page and not its
/// bare rows, for the reason `radarrQueueRecordsProvider` gives: faults
/// counted in a walk that stopped short are a floor.
final readarrQueueRecordsProvider = FutureProvider.autoDispose<ArrRecordPage>((
  ref,
) {
  return ref.watch(readarrServiceProvider).getQueuePage();
}, retry: noProviderRetry);

/// The upgrade backlog, on its own so it cannot take the faults down with it.
///
/// `getCutoffPage` swallows a fork that does not serve `wanted/cutoff` into a
/// null total, but a server that answers with a 500 still throws, and the
/// faults above are the subject of this section, so a cutoff endpoint that
/// failed reports no row rather than replacing a broken import with an error
/// slot.
final readarrBelowCutoffProvider =
    FutureProvider.autoDispose<ReadarrAttentionItem?>((ref) async {
      try {
        final page = await ref
            .watch(readarrServiceProvider)
            .getCutoffPage(page: 1, pageSize: readarrBacklogPageSize);
        return readarrBelowCutoffItem(page.total);
      } catch (_) {
        return null;
      }
    }, retry: noProviderRetry);

/// Faults, then backlog.
///
/// The order is the board's, and it is an order of decision: what needs a
/// decision before what is merely outstanding. Within the backlog, missing
/// before below-cutoff: a book with no file at all outranks one that is merely
/// the wrong format, which is the order the board draws too.
///
/// `retry: noProviderRetry` because [readarrAuthorsProvider] carries it: a
/// derivation that dropped it would re-run a dark library ten times behind a
/// backoff that its source had declined.
final readarrNeedsAttentionProvider =
    FutureProvider.autoDispose<List<ReadarrAttentionItem>>((ref) async {
      // The reads start together (see radarrNeedsAttentionProvider).
      final (page, authors, cutoff, health) = await readTogether4(
        ref.watch(readarrQueueRecordsProvider.future),
        ref.watch(readarrAuthorsProvider.future),
        ref.watch(readarrBelowCutoffProvider.future),
        ref.watch(arrHealthFaultsProvider(ServiceKey.readarr).future),
      );
      final backlog = readarrMissingBooksItem(authors);
      final instanceId =
          ref.watch(activeInstanceProvider(ServiceKey.readarr))?.id ?? '';
      return [
        ...arrHealthAttention(
          health,
          kind: ReadarrAttentionKind.health,
          service: ServiceKey.readarr,
          instanceId: instanceId,
        ),
        ...readarrQueueFaults(
          page.recordMaps,
          now: DateTime.now(),
          // The connection the queue was read from: a download's page is
          // addressed by it.
          instanceId: instanceId,
          cutShort: page.cutShort,
        ),
        ?backlog,
        ?cutoff,
      ];
    }, retry: noProviderRetry);

// ─── History today ──────────────────────────────────────────────────────────

/// One history record, resolved into the two lines the row draws.
typedef ReadarrHistoryEntry = OverviewHistoryEntry;

/// The records from today, newest first, capped at [limit].
///
/// "Today" is the local calendar day of [now]. A record from 23:50 yesterday is
/// out even though it is twenty minutes old. The section is headed `today`,
/// and a heading is a promise.
///
/// Takes raw records rather than `ReadarrHistoryItem`, which
/// `ReadarrService.getRecentHistory` maps: that model keeps id, eventType,
/// sourceTitle, date and author and drops the book title, the quality and the
/// size, which is three of the four things a row on this board prints.
List<ReadarrHistoryEntry> readarrHistoryToday(
  List<dynamic> records, {
  required DateTime now,
  int limit = readarrHistoryTodayLimit,
}) => overviewHistoryToday(
  records,
  now: now,
  limit: limit,
  subjectOf: (record) => readarrRecordTitle(record),
);

/// Today's history, from one page of twenty.
final readarrHistoryTodayProvider =
    FutureProvider.autoDispose<List<ReadarrHistoryEntry>>((ref) async {
      final records = await ref
          .watch(readarrServiceProvider)
          .getHistory(page: 1, pageSize: readarrHistoryPageSize);
      return readarrHistoryToday(records, now: DateTime.now());
    }, retry: noProviderRetry);

// ─── Shared parsing ─────────────────────────────────────────────────────────
