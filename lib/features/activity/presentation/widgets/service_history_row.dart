import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/core/widgets/machine_name.dart';
import 'package:cupola/features/activity/domain/service_history.dart';
import 'package:cupola/features/activity/domain/service_type.dart';
import 'package:cupola/features/activity/presentation/widgets/activity_download_row.dart';
import 'package:cupola/features/activity/presentation/widgets/detail_sheets.dart';
import 'package:cupola/features/home/presentation/widgets/home_module_parts.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// One row of a service's History: a download's import, grab or failure, with
/// its release, its count and what it weighs. Several records of one download
/// and one event are one row (see [foldServiceHistory]); a tap opens the one
/// record, or the list of the records of the group.
class ServiceHistoryRow extends StatelessWidget {
  const ServiceHistoryRow({
    super.key,
    required this.item,
    required this.posterUrl,
    required this.service,
    required this.instanceId,
    this.divided = false,
  });

  final ServiceHistoryItem item;

  /// The art of the row, or '' for none.
  final String posterUrl;

  final ServiceKey service;

  /// The connection the record came off, so a title opens on it ('' for the
  /// default).
  final String instanceId;

  /// Whether a hairline separates it from the row above.
  final bool divided;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final room = CupolaRoom.of(context);
    final tone = item.tone;
    // Import and warning carry their colour; every other event is the
    // neutral dot, and its words stay in the secondary ink.
    final coloured = tone == StatusTone.success || tone == StatusTone.warning;
    final dotColor = statusToneColor(
      scheme,
      coloured ? tone : StatusTone.neutral,
      surface: room.slab,
    );
    final wordColor = coloured ? dotColor : room.inkSecondary;
    final release = item.release;
    final reason = item.reason;
    final meta = item.metaLine;

    return ActivityRowFrame(
      divided: divided,
      label: item.spokenLabel,
      value: item.spokenValue,
      onTap: () => _open(context),
      art: HomeRowArt.large(
        posterUrl: posterUrl.isEmpty ? null : posterUrl,
        icon: service.icon,
      ),
      actions: [
        if (item.mediaId case final mediaId?)
          (
            label: _openLabel(item.type),
            icon: Symbols.open_in_new_rounded,
            onSelected: () => openArrTitle(
              context,
              service: service,
              mediaId: mediaId,
              instanceId: instanceId,
            ),
          ),
      ],
      children: [
        Text(
          item.heading,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppType.row.copyWith(color: room.ink),
        ),
        if (release != null) MachineName.release(release),
        ActivityEventLine(
          event: item.eventLine,
          dotColor: dotColor,
          wordColor: wordColor,
        ),
        if (reason != null && reason.isNotEmpty)
          Text(
            reason,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppType.meta.copyWith(color: room.inkSecondary),
          ),
        if (meta.isNotEmpty)
          Text(
            meta,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppType.meta.copyWith(color: room.inkSecondary),
          ),
      ],
    );
  }

  void _open(BuildContext context) {
    final records = item.records;
    if (records.length == 1) {
      DetailSheets.showHistoryDetail(context, records.first);
    } else {
      DetailSheets.showHistoryGroup(context, item);
    }
  }
}

String _openLabel(ServiceType type) => switch (type) {
  ServiceType.movies => 'Open movie',
  ServiceType.series => 'Open series',
  ServiceType.music => 'Open artist',
  ServiceType.books => 'Open author',
  ServiceType.discover => 'Open',
};
