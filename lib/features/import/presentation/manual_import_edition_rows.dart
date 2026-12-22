import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/import/domain/manual_import_edition.dart';
import 'package:cupola/features/import/domain/manual_import_models.dart';
import 'package:cupola/features/import/presentation/manual_import_edition_sheet.dart';
import 'package:cupola/features/import/presentation/manual_import_widgets.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// The edition lines of one album inside the Review, above its files: the
/// re-check while it runs, its failure with Retry, the edition the album was
/// checked against with its result, and the offer for files Lidarr refused.
///
/// [albumFiles] is the album's files the scan holds that can still be handed
/// over, whatever the filter shows. Renders nothing when there is nothing to
/// say about them.
class ManualImportEditionRows extends StatelessWidget {
  const ManualImportEditionRows({
    super.key,
    required this.service,
    required this.instanceId,
    required this.albumFiles,
    required this.selectedPaths,
    required this.check,
    required this.chosenId,
    required this.onCheck,
    required this.onCancelCheck,
  });

  final ServiceKey service;

  /// The connection the Review reads from, when it is not the lens's.
  final String? instanceId;
  final List<ManualImportItem> albumFiles;
  final Set<String> selectedPaths;

  /// The re-check of this album, in flight or failed; null when none is.
  final ManualImportEditionCheck? check;

  /// The release this album was last checked against, if any.
  final int? chosenId;

  /// Checks the album's files against [release]. Also the Retry of a failure.
  final ValueChanged<ManualImportRelease> onCheck;
  final VoidCallback onCancelCheck;

  @override
  Widget build(BuildContext context) {
    final files = albumFiles;
    if (files.isEmpty) return const SizedBox.shrink();

    final current = check;
    if (current != null && current.isRunning) {
      final noun = current.fileCount == 1 ? 'file' : 'files';
      return ImportReadingWait(
        sentence:
            'Checking ${current.fileCount} $noun against the '
            '${current.release.displayName}…',
        note:
            'Lidarr checks every file before it answers. A large download can '
            'take a few minutes.',
        onCancel: onCancelCheck,
      );
    }
    if (current != null) {
      return InlineErrorRetry(
        message: current.message!,
        error: current.error,
        service: service,
        instanceId: instanceId,
        onRetry: () => onCheck(current.release),
      );
    }

    final theme = Theme.of(context);
    final room = CupolaThemeColors.of(context);
    final refused = files
        .where(manualImportRefusedByLidarr)
        .toList(growable: false);
    final dimStyle = theme.textTheme.bodySmall!.copyWith(color: room.dimText);
    final chosen = _releaseNamed(files.first, chosenId);

    final children = <Widget>[];
    if (chosen != null) {
      final name = chosen.displayName;
      final matched = files.length - refused.length;
      children.add(
        Text(
          refused.isEmpty
              ? 'All ${files.length} files match the $name.'
              : '$matched ${matched == 1 ? 'file matches' : 'files match'} '
                    'the $name. Lidarr still refuses ${refused.length}.',
          style: theme.textTheme.bodyMedium!.weight(FontWeight.w600),
        ),
      );
      final selected = files
          .where((item) => selectedPaths.contains(item.path))
          .length;
      children.add(
        Row(
          children: [
            Expanded(
              child: Text(
                [
                  name,
                  ?chosen.formatWords,
                  '$selected of ${files.length} selected',
                ].join(dotSeparator),
                style: dimStyle,
              ),
            ),
            TextButton(
              onPressed: () => _chooseEdition(context, files),
              child: const Text('Change'),
            ),
          ],
        ),
      );
      if (refused.isNotEmpty) {
        children.add(Text(refused.first.firstRejectionReason, style: dimStyle));
        children.add(
          TextButton.icon(
            onPressed: () => _chooseEdition(context, files),
            icon: const Icon(
              Symbols.album_rounded,
              size: DesignTokens.sizeIconS,
            ),
            label: const Text('Choose another edition'),
          ),
        );
      }
    } else if (refused.isNotEmpty) {
      final offer = manualImportEditionOffer(files);
      if (offer != null) {
        final compared = offer.compared;
        children.add(Text(refused.first.firstRejectionReason, style: dimStyle));
        children.add(
          Text(
            'Lidarr compared them with ${compared.title}, '
            '${compared.trackCount} tracks. The download has '
            '${offer.fileCount} files: another edition of the album may fit.',
            style: theme.textTheme.bodyMedium!,
          ),
        );
        children.add(
          TextButton.icon(
            onPressed: () => _chooseEdition(context, files),
            icon: const Icon(
              Symbols.album_rounded,
              size: DesignTokens.sizeIconS,
            ),
            label: const Text('Choose the edition'),
          ),
        );
      }
    }
    if (children.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        AppSpacing.xs,
        AppSpacing.gutter,
        AppSpacing.m,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    );
  }

  Future<void> _chooseEdition(
    BuildContext context,
    List<ManualImportItem> files,
  ) async {
    final first = files.first;
    final picked = await showManualImportEditionSheet(
      context: context,
      service: service,
      albumTitle: stringOrNull(first.album?['title']) ?? '',
      releases: first.albumReleases,
      comparedId: first.albumReleaseId,
      fileCount: files.length,
    );
    if (picked != null) onCheck(picked);
  }

  static ManualImportRelease? _releaseNamed(
    ManualImportItem item,
    int? releaseId,
  ) {
    if (releaseId == null) return null;
    for (final release in item.albumReleases) {
      if (release.id == releaseId) return release;
    }
    return null;
  }
}
