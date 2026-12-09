import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/media_search_popup_menu.dart';
import 'package:cupola/features/activity/domain/service_wanted.dart';
import 'package:cupola/features/activity/presentation/widgets/activity_download_row.dart';
import 'package:cupola/features/activity/presentation/widgets/detail_sheets.dart';
import 'package:cupola/features/home/presentation/widgets/home_module_parts.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// One title of a service's Wanted list: its art, its name, and what is known
/// of its release (or of its file, for a cutoff). The search menu sits at the
/// row's end; the same choices are among the row's actions.
class ServiceWantedRow extends StatelessWidget {
  const ServiceWantedRow({
    super.key,
    required this.item,
    required this.posterUrl,
    required this.service,
    required this.instanceId,
    this.onAutoSearch,
    this.onInteractiveSearch,
    this.divided = false,
  });

  final ServiceWantedItem item;

  /// The art of the row, or '' for none.
  final String posterUrl;

  final ServiceKey service;

  /// The connection the title lives on, so its page opens on it ('' for the
  /// default).
  final String instanceId;

  /// Searches the indexers for the title, now. Null when the title cannot be
  /// searched, or when the service has no automatic search.
  final VoidCallback? onAutoSearch;

  /// Opens the release sheet for the title. Null when the title cannot be
  /// searched, or when the service has no interactive release search (Readarr).
  final VoidCallback? onInteractiveSearch;

  /// Whether a hairline separates it from the row above.
  final bool divided;

  /// Whether the row offers a search at all: either mechanism, since a service
  /// that has only one still offers that one.
  bool get _canSearch => onAutoSearch != null || onInteractiveSearch != null;

  /// Whether tapping opens something: a row whose record names no id and
  /// belongs to no [ServiceType] has no page and no sheet to fall back on.
  bool get _opens => item.mediaId != null || item.type != null;

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    final line = item.line;
    final canSearch = _canSearch;
    final auto = onAutoSearch;
    final interactive = onInteractiveSearch;

    return ActivityRowFrame(
      divided: divided,
      label: item.spokenLabel,
      value: line,
      onTap: _opens ? () => _open(context) : null,
      art: HomeRowArt.large(
        posterUrl: posterUrl.isEmpty ? null : posterUrl,
        icon: service.icon,
      ),
      actions: [
        if (auto case final auto?)
          (
            label: 'Automatic search',
            icon: Icons.search_rounded,
            onSelected: auto,
          ),
        if (interactive case final interactive?)
          (
            label: 'Choose a release',
            icon: Icons.manage_search_rounded,
            onSelected: interactive,
          ),
      ],
      trailing: canSearch
          ? SizedBox(
              width: 44,
              height: 44,
              child: Center(
                child: MediaSearchPopupMenu(
                  onAutoSearch: auto,
                  onInteractiveSearch: interactive,
                  iconSize: DesignTokens.sizeIcon,
                ),
              ),
            )
          : null,
      children: [
        Text(
          item.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppType.row.copyWith(color: room.ink),
        ),
        if (line.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xxs),
            child: Text(
              line,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppType.meta.copyWith(color: room.inkSecondary),
            ),
          ),
      ],
    );
  }

  /// Opens the title's page. A title with no id to open falls back to its
  /// sheet, so a tap always answers where there is one; a record that names
  /// neither is not tappable at all ([_opens]).
  Future<void> _open(BuildContext context) async {
    final opened = await openArrTitle(
      context,
      service: service,
      mediaId: item.mediaId,
      instanceId: instanceId,
    );
    if (!opened && context.mounted) {
      if (item.type case final type?) {
        DetailSheets.showWantedDetail(context, item.record, type);
      }
    }
  }
}
