import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/service_theme.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/import/domain/manual_import_edition.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// Asks which edition of the album the files are, and returns the one chosen,
/// or null when the sheet is closed. Choosing imports nothing: the caller
/// re-checks the files against the release, and Lidarr answers.
Future<ManualImportRelease?> showManualImportEditionSheet({
  required BuildContext context,
  required ServiceKey service,
  required String albumTitle,
  required List<ManualImportRelease> releases,
  required int? comparedId,
  required int fileCount,
}) {
  return AppBottomSheet.show<ManualImportRelease>(
    context: context,
    title: 'Which edition is this?',
    icon: Symbols.album_rounded,
    accent: service.accent,
    builder: (_) => ManualImportEditionSheet(
      service: service,
      albumTitle: albumTitle,
      releases: releases,
      comparedId: comparedId,
      fileCount: fileCount,
    ),
  );
}

/// The edition sheet's body: one radio row per release, and the one button
/// that checks the files against the release picked.
class ManualImportEditionSheet extends StatefulWidget {
  const ManualImportEditionSheet({
    super.key,
    required this.service,
    required this.albumTitle,
    required this.releases,
    required this.comparedId,
    required this.fileCount,
  });

  final ServiceKey service;
  final String albumTitle;
  final List<ManualImportRelease> releases;

  /// The release Lidarr compared the files with, marked `Compared now`.
  final int? comparedId;

  /// The download's file count. A release with as many tracks is marked as
  /// matching the download.
  final int fileCount;

  @override
  State<ManualImportEditionSheet> createState() =>
      _ManualImportEditionSheetState();
}

class _ManualImportEditionSheetState extends State<ManualImportEditionSheet> {
  late ManualImportRelease? _selected = manualImportEditionPreselect(
    releases: widget.releases,
    comparedId: widget.comparedId,
    fileCount: widget.fileCount,
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final room = CupolaThemeColors.of(context);
    final count = widget.releases.length;
    final summary = [
      widget.albumTitle,
      '$count ${count == 1 ? 'edition' : 'editions'} in ${widget.service.title}',
    ].join(dotSeparator);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.gutter,
            0,
            AppSpacing.gutter,
            AppSpacing.l,
          ),
          child: Text(
            '$summary. Lidarr checks the files again against the one you '
            'choose. Nothing is imported until you say so.',
            style: theme.textTheme.bodyMedium!.copyWith(color: room.dimText),
          ),
        ),
        for (final release in widget.releases)
          _EditionRow(
            release: release,
            accent: widget.service.accent,
            selected: _selected?.id == release.id,
            compared: release.id == widget.comparedId,
            likeDownload: release.trackCount == widget.fileCount,
            onTap: () => setState(() => _selected = release),
          ),
        Padding(
          padding: const EdgeInsets.all(AppSpacing.gutter),
          child: FilledButton(
            onPressed: _selected == null
                ? null
                : () =>
                      Navigator.of(context).pop<ManualImportRelease>(_selected),
            child: const Text('Check against this edition'),
          ),
        ),
      ],
    );
  }
}

/// One release: a radio, its title, its facts, and the two marks.
class _EditionRow extends StatelessWidget {
  const _EditionRow({
    required this.release,
    required this.accent,
    required this.selected,
    required this.compared,
    required this.likeDownload,
    required this.onTap,
  });

  final ManualImportRelease release;
  final Color accent;
  final bool selected;
  final bool compared;
  final bool likeDownload;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final room = CupolaThemeColors.of(context);
    final ink = ServiceTheme.onTint(
      accent,
      surface: colorScheme.surfaceContainer,
      tintAlpha: 0,
    );
    final likeText = '${release.trackCount} tracks, like the download';
    final detail = release.detailLine;
    final dimStyle = theme.textTheme.bodySmall!.copyWith(color: room.dimText);

    return PressableScale(
      onTap: onTap,
      semanticLabel: [
        release.fullTitle,
        if (detail.isNotEmpty) detail,
        if (compared) 'Compared now',
        if (likeDownload) likeText,
      ].join(', '),
      semanticValue: selected ? 'Selected' : null,
      excludeChildSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minHeight: HeaderActionRow.buttonHeight,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.gutter,
            vertical: AppSpacing.m,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                selected
                    ? Symbols.radio_button_checked_rounded
                    : Symbols.radio_button_unchecked_rounded,
                size: DesignTokens.sizeIconS,
                color: selected ? ink : colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: AppSpacing.l),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      release.fullTitle,
                      style: selected
                          ? theme.textTheme.bodyLarge!
                                .weight(FontWeight.w600)
                                .copyWith(color: ink)
                          : theme.textTheme.bodyLarge!.weight(FontWeight.w500),
                    ),
                    if (detail.isNotEmpty) Text(detail, style: dimStyle),
                    if (compared || likeDownload)
                      Wrap(
                        spacing: AppSpacing.l,
                        children: [
                          if (compared) Text('Compared now', style: dimStyle),
                          if (likeDownload)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Symbols.check_rounded,
                                  size: DesignTokens.sizeIconXxs,
                                  color: ink,
                                ),
                                const SizedBox(width: AppSpacing.xs),
                                Flexible(
                                  child: Text(
                                    likeText,
                                    style: dimStyle.copyWith(color: ink),
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
