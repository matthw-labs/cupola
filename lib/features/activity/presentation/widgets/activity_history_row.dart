// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/features/activity/domain/activity_history.dart';
import 'package:cupola/features/activity/presentation/widgets/activity_download_row.dart';
import 'package:cupola/features/home/presentation/widgets/home_module_parts.dart';
import 'package:cupola/features/services/domain/arr_import.dart';
import 'package:cupola/features/services/presentation/services_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart'
    show serviceWithConnection;

/// One record of what happened: what was imported, in green, with the file
/// it became; a download that failed, in amber, with why. Finished today's
/// row and History's.
class ActivityHistoryRow extends ConsumerWidget {
  const ActivityHistoryRow({
    super.key,
    required this.entry,
    this.divided = false,
  });

  final ArrHistoryEntry entry;

  /// Whether a hairline separates it from the row above.
  final bool divided;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final room = CupolaRoom.of(context);
    final failed = entry.outcome == ArrImportOutcome.failed;
    final tone = statusToneColor(
      scheme,
      failed ? StatusTone.warning : StatusTone.success,
      surface: room.slab,
    );
    final detail = entry.detail;
    final title = detail == null || detail.isEmpty
        ? entry.title
        : '${entry.title}\u00A0· $detail';
    final event = historyEventLine(entry);
    final source = serviceWithConnection(
      entry.service,
      entry.connectionName,
      joiner: ' ',
    );
    final reason = failed ? entry.reason : null;
    // The file it became, in the machine's own spelling.
    final file = switch (entry.fileName?.trim()) {
      final name? when name.isNotEmpty && name != entry.title => name,
      _ => null,
    };

    return ActivityRowFrame(
      divided: divided,
      label: title,
      value: [event, ?file, ?reason, source].join(', '),
      onTap: () => openArrTitle(
        context,
        service: entry.service,
        mediaId: entry.mediaId,
        instanceId: entry.instanceId,
      ),
      art: HomeRowArt.large(
        posterUrl: entry.posterUrl.isEmpty ? null : entry.posterUrl,
        icon: entry.service.icon,
      ),
      children: [
        Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppType.row.copyWith(color: room.ink),
        ),
        if (file != null)
          Text(
            file,
            maxLines: 1,
            overflow: TextOverflow.fade,
            softWrap: false,
            style: AppType.mono.copyWith(color: room.inkSecondary),
          ),
        ActivityEventLine(event: event, dotColor: tone, wordColor: tone),
        if (reason != null && reason.isNotEmpty)
          Text(
            reason,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppType.meta.copyWith(color: room.inkSecondary),
          ),
        Text(
          source,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppType.meta.copyWith(color: room.inkSecondary),
        ),
      ],
    );
  }
}
