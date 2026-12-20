import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/activity/domain/activity_history.dart'
    show activityDayLabel;
import 'package:cupola/features/services/domain/services_semantics.dart';
import 'package:cupola/features/services/presentation/service_tab_well.dart';

/// One recorded playback, as Activity's History view draws it on any of the
/// three servers: what was played, who or what it belonged to, when, and the
/// glyph and tone the server's own answer suggests.
///
/// Each server maps its answer into this (Jellyfin's and Emby's activity log,
/// Plex's `/status/sessions/history/all`); the list below never asks which
/// server it came from.
class StreamHistoryItem {
  const StreamHistoryItem({
    required this.title,
    required this.detail,
    required this.at,
    required this.icon,
    required this.tone,
  });

  final String title;

  /// The line under the title, already worded; empty leaves it out.
  final String detail;

  /// When it happened, on this device's calendar: the day heading and the
  /// clock time both come from it. Null is a record the server did not date.
  final DateTime? at;

  final IconData icon;
  final StatusTone tone;
}

/// A server's recorded history, a section a day, newest first: the list the
/// Activity tab's History pill draws.
///
/// Grouped by running along the list rather than by sorting it: the server
/// already ordered the answer (Plex is asked for `viewedAt:desc`; the
/// MediaBrowser log answers newest first), and a second sort would disagree
/// with the order the first row claims. A record with no date never borrows
/// a day: it takes its own "Date unavailable" heading, because claiming
/// today for it would invent a date the server did not give.
class StreamHistoryList extends StatelessWidget {
  const StreamHistoryList({
    super.key,
    required this.items,
    this.totalCount,
    this.onRefresh,
  });

  final List<StreamHistoryItem> items;

  /// How many records the server holds in all, when it said. A total past
  /// the rows drawn means this list is a capped first page: the foot reads
  /// a floor (`50+ recorded`), never the drawn count as the whole history.
  final int? totalCount;

  /// Pull-to-refresh; null for a list that cannot ask again.
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final rows = _grouped(now);
    final well = ServiceTabWell.insetOf(context);
    final capped = totalCount != null && totalCount! > items.length;
    final list = ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        AppSpacing.gutter + well,
        AppSpacing.l,
        AppSpacing.gutter + well,
        FloatingNavBarMetrics.getScrollViewBottomPadding(context),
      ),
      itemCount: rows.length + (capped ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == rows.length) {
          return Padding(
            padding: const EdgeInsets.only(top: AppSpacing.l),
            child: Center(
              child: Text(
                '${items.length}+ recorded',
                style: AppType.meta.copyWith(
                  color: CupolaThemeColors.of(context).dimText,
                ),
              ),
            ),
          );
        }
        return switch (rows[index]) {
          _Day(:final label) => _DayHeading(label: label),
          _Record(:final item) => Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.m),
            child: _HistoryRow(item: item),
          ),
        };
      },
    );
    final refresh = onRefresh;
    if (refresh == null) return list;
    return RefreshIndicator(onRefresh: refresh, child: list);
  }

  List<_Row> _grouped(DateTime now) {
    final rows = <_Row>[];
    Object? current;
    for (final item in items) {
      final day = item.at == null ? null : _dayOf(item.at!);
      // The undated records share one key of their own, distinct from every
      // real day, so they group together without borrowing one.
      final key = day ?? 'undated';
      if (key != current) {
        current = key;
        rows.add(
          _Day(
            day == null ? 'Date unavailable' : activityDayLabel(day, now: now),
          ),
        );
      }
      rows.add(_Record(item));
    }
    return rows;
  }

  static DateTime _dayOf(DateTime at) {
    final local = at.toLocal();
    return DateTime(local.year, local.month, local.day);
  }
}

sealed class _Row {
  const _Row();
}

final class _Day extends _Row {
  const _Day(this.label);

  final String label;
}

final class _Record extends _Row {
  const _Record(this.item);

  final StreamHistoryItem item;
}

class _DayHeading extends StatelessWidget {
  const _DayHeading({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Padding(
      padding: const EdgeInsets.only(top: AppSpacing.m, bottom: AppSpacing.m),
      child: Text(
        label,
        style: AppType.section.copyWith(
          color: Theme.of(context).colorScheme.onSurface,
        ),
      ),
    ),
  );
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({required this.item});

  final StreamHistoryItem item;

  @override
  Widget build(BuildContext context) {
    final time = item.at == null
        ? 'Time unavailable'
        : formatClockTime(item.at!);
    final title = item.title.trim().isEmpty ? 'Untitled' : item.title.trim();
    return ServiceRecordRow(
      icon: item.icon,
      tone: item.tone,
      title: title,
      detail: item.detail,
      trailing: item.at == null ? '—' : time,
      semanticLabel: joinSpokenParts([
        title,
        if (item.detail.isNotEmpty) spokenFromDotted(item.detail),
        time,
      ]),
    );
  }
}
