import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/arr_activity_display.dart';
import 'package:cupola/core/utils/episode_code.dart';
import 'package:cupola/core/utils/string_utils.dart';
import 'package:cupola/core/widgets/app_bottom_sheet.dart';
import 'package:cupola/core/widgets/app_card.dart';
import 'package:cupola/core/widgets/machine_name.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/features/activity/domain/service_history.dart';
import 'package:cupola/features/activity/domain/service_type.dart';
import 'package:cupola/features/activity/presentation/widgets/activity_formatters.dart';

const _historyExcludedKeys = {
  'age',
  'ageHours',
  'ageMinutes',
  'protocol',
  'movieMatchType',
};

class DetailSheets {
  DetailSheets._();

  static Future<void> showQueueDetail(
    BuildContext context,
    Map<String, dynamic> item, {
    Widget? actions,
  }) {
    final title =
        arrPrimaryMediaTitle(item, includeMovieYear: true) ??
        arrReleaseTitle(item) ??
        'Queue item';
    return _show(
      context: context,
      title: title,
      subtitle: _detailHeaderSubtitle(title, arrReleaseTitle(item)),
      sections: _buildQueueSections(item),
      actions: actions,
    );
  }

  static Future<void> showHistoryDetail(
    BuildContext context,
    Map<String, dynamic> item,
  ) {
    final title =
        arrPrimaryMediaTitle(item, includeMovieYear: true) ??
        arrReleaseTitle(item) ??
        'History item';
    return _show(
      context: context,
      title: title,
      subtitle: _detailHeaderSubtitle(title, arrReleaseTitle(item)),
      sections: _buildHistorySections(item),
    );
  }

  static Future<void> showBlocklistDetail(
    BuildContext context,
    Map<String, dynamic> item,
  ) {
    final title =
        arrPrimaryMediaTitle(item, includeMovieYear: true) ??
        arrReleaseTitle(item) ??
        'Blocklist item';
    return _show(
      context: context,
      title: title,
      subtitle: _detailHeaderSubtitle(title, arrReleaseTitle(item)),
      sections: _buildBlocklistSections(item),
    );
  }

  static Future<void> showWantedDetail(
    BuildContext context,
    Map<String, dynamic> item,
    ServiceType serviceType,
  ) {
    return _show(
      context: context,
      title: stringOrNull(item['title']) ?? 'Wanted item',
      sections: _buildWantedSections(item, serviceType),
    );
  }

  /// The records of one folded History row: the sheet of [showHistoryDetail]
  /// with a row per record, each opening that record's own sheet.
  static Future<void> showHistoryGroup(
    BuildContext context,
    ServiceHistoryItem item,
  ) {
    return _show(
      context: context,
      title: item.heading,
      subtitle: item.eventLine,
      sections: [
        _DetailSection(
          rows: [
            for (final (index, record) in item.records.indexed)
              _HistoryFileRow(record: record, divided: index > 0),
          ],
        ),
      ],
    );
  }

  static Future<void> _show({
    required BuildContext context,
    required String title,
    required List<_DetailSection> sections,
    String? subtitle,

    /// Write actions for this record, pinned as the first item.
    ///
    /// The sheet was a read-only field dump with a close button, so drilling
    /// into a stalled download told you more about it and still left you unable
    /// to do anything.
    Widget? actions,
  }) {
    final hasActions = actions != null;
    final itemCount = sections.length + (hasActions ? 1 : 0);

    return AppBottomSheet.showScrollable<void>(
      context: context,
      title: title,
      subtitle: subtitle,
      showClose: true,
      initialSize: 0.5,
      minSize: 0.3,
      maxSize: 0.9,
      builder: (context, scrollController) {
        return ListView.separated(
          controller: scrollController,
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.gutter,
            AppSpacing.gutter,
            AppSpacing.gutter,
            AppSpacing.x4l,
          ),
          itemBuilder: (context, index) {
            if (hasActions && index == 0) return actions;
            final section = sections[index - (hasActions ? 1 : 0)];
            return AppCard.outlined(
              padding: EdgeInsets.zero,
              child: _SectionContent(section: section),
            );
          },
          separatorBuilder: (context, index) =>
              const SizedBox(height: AppSpacing.gutter),
          itemCount: itemCount,
        );
      },
    );
  }
}

List<_DetailSection> _buildQueueSections(Map<String, dynamic> item) {
  final displayStatus = queueDisplayLabel(resolveQueueDisplayStatus(item));
  final statusMessages = extractStatusMessages(item['statusMessages']);

  return [
    _DetailSection(
      title: 'Summary',
      fields: _compactFields([
        _detailField('Display status', displayStatus),
        _detailField('Status', item['status']),
        _detailField('Tracked status', item['trackedDownloadStatus']),
        _detailField('Tracked state', item['trackedDownloadState']),
        _detailField('Quality', extractQualityName(item)),
      ]),
    ),
    _DetailSection(
      title: 'Transfer',
      fields: _compactFields([
        _detailField('Protocol', item['protocol']),
        _detailField('Download client', item['downloadClient']),
        _detailField('Indexer', item['indexer']),
        _detailField('Size', formatActivityBytes(item['size'])),
        _detailField('Remaining', formatActivityBytes(item['sizeleft'])),
        _detailField(
          'ETA',
          formatActivityDuration(stringOrNull(item['timeleft'])),
        ),
        _detailField(
          'Estimated completion',
          formatActivityDateTime(stringOrNull(item['estimatedCompletionTime'])),
        ),
        _detailField('Output path', item['outputPath']),
      ]),
    ),
    if (statusMessages.isNotEmpty)
      _DetailSection(title: 'Status messages', messages: statusMessages),
  ];
}

List<_DetailSection> _buildHistorySections(Map<String, dynamic> item) {
  final dataFields = _mapEntriesToFields(
    asActivityMap(item['data']),
    excludedKeys: _historyExcludedKeys,
  );

  return [
    _DetailSection(
      title: 'Event',
      fields: _compactFields([
        _detailField(
          'Event type',
          humanizeEventType(item['eventType']?.toString() ?? 'Unknown'),
        ),
        _detailField('Date', formatDateOnly(stringOrNull(item['date']))),
        _detailField(
          'Relative time',
          formatRelativeActivityDate(stringOrNull(item['date'])),
        ),
        _detailField(
          'Size',
          formatActivitySize(
            asActivityMap(item['data'])?['size'] ?? item['size'],
          ),
        ),
        _detailField('Quality', extractQualityName(item)),
      ]),
    ),
    if (dataFields.isNotEmpty)
      _DetailSection(title: 'Additional data', fields: dataFields),
  ];
}

List<_DetailSection> _buildBlocklistSections(Map<String, dynamic> item) {
  final statusMessages = extractStatusMessages(item['statusMessages']);

  return [
    _DetailSection(
      title: 'Blocked release',
      fields: _compactFields([
        _detailField(
          'Date',
          formatActivityDateTime(stringOrNull(item['date'])),
        ),
        _detailField(
          'Relative time',
          formatRelativeActivityDate(stringOrNull(item['date'])),
        ),
        _detailField('Protocol', item['protocol']),
        _detailField('Indexer', item['indexer']),
        _detailField('Reason', item['message']),
      ]),
    ),
    if (statusMessages.isNotEmpty)
      _DetailSection(title: 'Status messages', messages: statusMessages),
  ];
}

List<_DetailSection> _buildWantedSections(
  Map<String, dynamic> item,
  ServiceType serviceType,
) {
  return [
    _DetailSection(
      title: 'Wanted item',
      fields: _buildWantedFields(item, serviceType),
    ),
  ];
}

List<_DetailField> _buildWantedFields(
  Map<String, dynamic> item,
  ServiceType serviceType,
) {
  return switch (serviceType) {
    ServiceType.series => _compactFields([
      _detailField('Series', asActivityMap(item['series'])?['title']),
      _detailField('Status', wantedStatusText(item, serviceType)),
      _detailField(
        'Episode code',
        formatArrEpisodeCode(
          intOrNull(item['seasonNumber']),
          intOrNull(item['episodeNumber']),
        ),
      ),
      _detailField('Episode title', item['title']),
      _detailField(
        'Air date',
        formatActivityDateTime(stringOrNull(item['airDateUtc'])),
      ),
      _detailField('Monitored', item['monitored']),
      _detailField(
        'Current quality',
        extractQualityName(item, fileKey: 'episodeFile'),
      ),
    ]),
    ServiceType.movies => _compactFields([
      _detailField('Movie', item['title']),
      _detailField('Status', wantedStatusText(item, serviceType)),
      _detailField('Year', item['year']),
      _detailField(
        'Release date',
        formatStatedDate(
          stringOrNull(
            item['airDateUtc'] ?? item['digitalRelease'] ?? item['inCinemas'],
          ),
        ),
      ),
      _detailField('Monitored', item['monitored']),
      _detailField(
        'Current quality',
        extractQualityName(item, fileKey: 'movieFile'),
      ),
    ]),
    ServiceType.music => _compactFields([
      _detailField('Release', item['title']),
      _detailField('Status', wantedStatusText(item, serviceType)),
      _detailField('Artist', asActivityMap(item['artist'])?['artistName']),
      _detailField('Album', asActivityMap(item['album'])?['title']),
      _detailField(
        'Release date',
        formatStatedDate(stringOrNull(item['releaseDate'])),
      ),
      _detailField('Monitored', item['monitored']),
    ]),
    ServiceType.books => _compactFields([
      _detailField('Book', item['title']),
      _detailField('Author', asActivityMap(item['author'])?['authorName']),
      _detailField(
        'Release date',
        formatStatedDate(stringOrNull(item['releaseDate'])),
      ),
      _detailField('Monitored', item['monitored']),
    ]),
    ServiceType.discover => const <_DetailField>[],
  };
}

class _SectionContent extends StatelessWidget {
  final _DetailSection section;

  const _SectionContent({required this.section});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = section.title;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.gutter,
              AppSpacing.gutter,
              AppSpacing.gutter,
              AppSpacing.l,
            ),
            child: Text(
              title,
              style: theme.textTheme.titleMedium?.weight(FontWeight.w600),
            ),
          ),
        if (section.fields.isNotEmpty || section.messages.isNotEmpty)
          const Divider(height: 1),
        ...section.fields.map((field) => _SectionFieldContent(field: field)),
        ...section.messages.map(
          (message) => _SectionMessageContent(message: message),
        ),
        ...section.rows,
        const SizedBox(height: AppSpacing.gutter),
      ],
    );
  }
}

/// One record of a folded History row, in its group sheet: the file it names
/// and what it weighs. A tap opens that record's own sheet.
class _HistoryFileRow extends StatelessWidget {
  const _HistoryFileRow({required this.record, required this.divided});

  final Map<String, dynamic> record;

  /// Whether a hairline separates it from the row above.
  final bool divided;

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    final source = stringOrNull(record['sourceTitle'])?.trim();
    final name = source == null || source.isEmpty ? 'Unknown file' : source;
    final rawSize = asActivityMap(record['data'])?['size'] ?? record['size'];
    final size = rawSize == null ? null : formatActivitySize(rawSize);
    void open() => DetailSheets.showHistoryDetail(context, record);

    return DecoratedBox(
      decoration: BoxDecoration(
        border: divided ? Border(top: BorderSide(color: room.hair)) : null,
      ),
      child: Semantics(
        container: true,
        button: true,
        label: name,
        value: size,
        onTap: open,
        excludeSemantics: true,
        child: InkWell(
          onTap: open,
          excludeFromSemantics: true,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.gutter,
                vertical: AppSpacing.m,
              ),
              child: Row(
                children: [
                  Expanded(child: MachineName.fileTitle(name)),
                  if (size != null) ...[
                    const SizedBox(width: AppSpacing.m),
                    Text(
                      size,
                      style: AppType.meta.tabular.copyWith(
                        color: room.inkSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionFieldContent extends StatelessWidget {
  const _SectionFieldContent({required this.field});

  final _DetailField field;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        AppSpacing.l,
        AppSpacing.gutter,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Deliberately *not* the eyebrow style. A detail sheet is twenty-odd
          // field labels in a scrolling list, and uppercase tracking on all of
          // them is the "eyebrow everywhere" noise the eyebrow exists to avoid:
          // it earns its emphasis by being rare. The eyebrow belongs on a KPI
          // value or a section kicker, not on every row of a data dump.
          Text(
            field.label,
            style: theme.textTheme.labelMedium
                ?.weight(FontWeight.w600)
                .copyWith(color: colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(field.value, style: theme.textTheme.bodyMedium),
        ],
      ),
    );
  }
}

class _SectionMessageContent extends StatelessWidget {
  const _SectionMessageContent({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        AppSpacing.l,
        AppSpacing.gutter,
        0,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // A status message is the *arr explaining what went wrong with a
          // record it read perfectly well: a fault, so amber, walked against
          // the sheet the transparent card sits on.
          Icon(
            Symbols.warning_amber_rounded,
            size: DesignTokens.sizeIcon,
            color: statusToneColor(
              colorScheme,
              StatusTone.warning,
              surface: colorScheme.surfaceContainer,
            ),
          ),
          const SizedBox(width: AppSpacing.m),
          Expanded(child: Text(message, style: theme.textTheme.bodyMedium)),
        ],
      ),
    );
  }
}

class _DetailSection {
  /// Null for a card with no heading of its own.
  final String? title;
  final List<_DetailField> fields;
  final List<String> messages;

  /// Rows drawn after the fields and messages, each one a whole line of the card.
  final List<Widget> rows;

  const _DetailSection({
    this.title,
    this.fields = const [],
    this.messages = const [],
    this.rows = const [],
  });
}

class _DetailField {
  final String label;
  final String value;

  const _DetailField({required this.label, required this.value});
}

_DetailField? _detailField(String label, dynamic value) {
  final formatted = formatActivityValue(value);
  if (formatted == '—') return null;
  return _DetailField(label: label, value: formatted);
}

List<_DetailField> _compactFields(List<_DetailField?> fields) {
  return fields.whereType<_DetailField>().toList(growable: false);
}

List<_DetailField> _mapEntriesToFields(
  Map<String, dynamic>? map, {
  Set<String> excludedKeys = const {},
}) {
  if (map == null || map.isEmpty) return const [];

  return map.entries
      .where((entry) => !excludedKeys.contains(entry.key))
      .map((entry) => _detailField(humanizeCamelCase(entry.key), entry.value))
      .whereType<_DetailField>()
      .toList(growable: false);
}

String? _detailHeaderSubtitle(String title, String? releaseTitle) {
  if (releaseTitle == null || releaseTitle == title) return null;
  return releaseTitle;
}
