import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/providers/provider_retry.dart';
import 'package:cupola/core/widgets/async_value_widget.dart';
import 'package:cupola/core/widgets/service_overview.dart';
import 'package:cupola/features/discover/domain/library_calendar.dart';
import 'package:cupola/features/discover/presentation/library_calendar_provider.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';

/// Rows the Coming up section draws: five, like Radarr's and Sonarr's.
const int arrComingUpPreviewLimit = 5;

/// The days the section looks ahead: seven, the window Radarr's and Sonarr's
/// sections draw, so the same section says the same window on all four.
const int arrComingUpDays = 7;

/// The [events] dated in the next [arrComingUpDays] days from [now]: today
/// through the sixth day after it, the window Radarr's section keeps. A thing
/// dated exactly seven days out belongs to next week's window.
///
/// The end is built with `DateTime(y, m, d + days)`, not a `Duration`, for the
/// reason `radarrUpcomingReleases` gives: across a DST change an added
/// `Duration` lands an hour off midnight and moves the boundary day.
List<CalendarEvent> arrComingUpWithin(
  Iterable<CalendarEvent> events, {
  required DateTime now,
}) {
  final local = now.toLocal();
  final start = DateTime(local.year, local.month, local.day);
  final end = DateTime(local.year, local.month, local.day + arrComingUpDays);
  return [
    for (final event in events)
      if (!event.day.isBefore(start) && event.day.isBefore(end)) event,
  ];
}

/// One kind's next dated things, from the calendar the app already reads.
///
/// Radarr's and Sonarr's Overviews derive their window from the library row
/// (a film's three release dates, a series' next airing). A Lidarr album and a
/// Readarr book keep their release date on the album or the book, not on the
/// artist or the author the library lists, so those two cannot be derived from
/// what the library read. The calendar is the read that already answers the
/// question: `GET /api/v1/calendar` for all four, the same one the Calendar
/// tab and the Home's Coming up draw.
///
/// The active connection's alone, from the calendar's own read narrowed to
/// [arrComingUpDays] ([arrComingUpWithin]), so the dates on a service's page
/// are its connection's and match the tab one tap away. The source carries
/// `noProviderRetry`, so this does.
final arrComingUpProvider = FutureProvider.autoDispose
    .family<List<CalendarEvent>, CalendarKind>((ref, kind) async {
      final instance = ref.watch(activeInstanceProvider(kind.service));
      if (instance == null || !instance.isConfigured) return const [];
      final from = ref.watch(calendarDayProvider);
      final reading = await ref.watch(
        calendarSourceProvider((
          service: kind.service,
          connectionId: instance.id,
          from: from,
        )).future,
      );
      final now = ref.read(calendarClockProvider)();
      return arrComingUpWithin([
        for (final event in libraryCalendarEvents(
          [reading],
          CalendarWindow.from(from),
          now,
        ))
          if (event.kind == kind) event,
      ], now: now);
    }, retry: noProviderRetry);

/// The Coming up section of Lidarr's and Readarr's Overviews: the next dated
/// things of [kind]'s service, each a day column, its art, its name and where
/// it stands. The same furniture Radarr's and Sonarr's sections draw, in the
/// same first place on the page, with the tab's link on the header.
///
/// **No slab light here.** A section about titles glows with its first title's
/// light read from a public picture; a calendar row's art travels through the
/// connection (it may sit behind its key), and the light reads public pictures
/// only, so this one has none rather than a request that mostly fails.
class ArrComingUpSection extends ConsumerWidget {
  const ArrComingUpSection({super.key, required this.kind});

  final CalendarKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final releases = ref.watch(arrComingUpProvider(kind));
    // `hasValue`, never `asData`: see [ArrRootFoldersSection].
    final count = releases.hasValue ? releases.requireValue.length : null;

    return ServiceOverviewSection(
      service: kind.service,
      title: 'Coming up',
      // "—" while the calendar is loading or after it failed: a "0 releases"
      // printed over an unanswered question is a claim nobody made.
      subtitle:
          'next $arrComingUpDays days\u00A0· '
          '${count == null ? '—' : _countLabel(count, kind)}',
      destination: ServiceTab.calendar,
      child: AsyncValueWidget<List<CalendarEvent>>.section(
        value: releases,
        service: kind.service,
        consequence: 'what is coming up is not shown',
        loadingLabel: 'Loading what is coming up',
        onRetry: () => ref.invalidate(arrComingUpProvider(kind)),
        skeleton: const ServiceOverviewRowsSkeleton(rows: 2),
        isEmpty: (items) => items.isEmpty,
        emptyBuilder: const ServiceOverviewEmpty(
          icon: Symbols.event_available_rounded,
          label: 'Nothing releasing this week',
        ),
        data: (items) => Column(
          children: [
            for (final event in items.take(arrComingUpPreviewLimit))
              _ComingUpRow(event: event),
          ],
        ),
      ),
    );
  }
}

/// `1 album`, `3 albums`: the count in the kind's own noun.
String _countLabel(int count, CalendarKind kind) {
  if (count != 1) return '$count ${kind.plural}';
  return '1 ${switch (kind) {
    CalendarKind.movie => 'movie',
    CalendarKind.episode => 'episode',
    CalendarKind.album => 'album',
    CalendarKind.book => 'book',
  }}';
}

class _ComingUpRow extends StatelessWidget {
  const _ComingUpRow({required this.event});

  final CalendarEvent event;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final poster = event.poster;

    return ServiceOverviewRow(
      spoken: event.spoken(now),
      leading: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ServiceOverviewDay(day: event.day, now: now),
          const SizedBox(width: AppSpacing.m),
          ServiceOverviewArt(
            posterUrl: poster?.url,
            httpHeaders: poster?.headers,
            title: event.title,
          ),
        ],
      ),
      title: event.title,
      detail: event.statusLine(now),
    );
  }
}
