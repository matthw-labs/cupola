import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/features/qbittorrent/presentation/qbittorrent_actions.dart';
import 'package:cupola/features/qbittorrent/presentation/qbittorrent_provider.dart';
import 'package:cupola/features/qbittorrent/presentation/widgets/add_torrent_button.dart';

class QbittorrentActionsBar extends ConsumerWidget {
  const QbittorrentActionsBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: const [AddTorrentButton(), QbittorrentOverflowMenu()],
    );
  }
}

class QbittorrentOverflowMenu extends ConsumerWidget {
  const QbittorrentOverflowMenu({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PopupMenuButton<_QbOverflowAction>(
      icon: Icon(Symbols.more_vert_rounded, color: qbittorrentBarInk(context)),
      tooltip: 'More',
      onSelected: (action) => _handle(context, ref, action),
      itemBuilder: (ctx) => const [
        PopupMenuItem(
          value: _QbOverflowAction.pauseAll,
          child: ListTile(
            leading: Icon(Symbols.pause_rounded, size: DesignTokens.sizeIcon),
            title: Text('Stop all'),
            contentPadding: EdgeInsets.zero,
          ),
        ),
        PopupMenuItem(
          value: _QbOverflowAction.resumeAll,
          child: ListTile(
            leading: Icon(
              Symbols.play_arrow_rounded,
              fill: 1,
              size: DesignTokens.sizeIcon,
            ),
            title: Text('Resume all'),
            contentPadding: EdgeInsets.zero,
          ),
        ),
        PopupMenuDivider(),
        PopupMenuItem(
          value: _QbOverflowAction.toggleAltSpeed,
          child: ListTile(
            leading: Icon(
              Symbols.shield_moon_rounded,
              size: DesignTokens.sizeIcon,
            ),
            title: Text('Toggle alternative speeds'),
            contentPadding: EdgeInsets.zero,
          ),
        ),
      ],
    );
  }

  Future<void> _handle(
    BuildContext context,
    WidgetRef ref,
    _QbOverflowAction action,
  ) {
    switch (action) {
      case _QbOverflowAction.pauseAll:
        return runTorrentAction(
          context,
          ref,
          action: (service) => service.pauseTorrents(const ['all']),
          successMessage: 'All torrents stopped',
          failureMessage: 'Could not stop all torrents',
          invalidate: [torrentsProvider, allTorrentsProvider],
        );
      case _QbOverflowAction.resumeAll:
        return runTorrentAction(
          context,
          ref,
          action: (service) => service.resumeTorrents(const ['all']),
          successMessage: 'All torrents resumed',
          failureMessage: 'Could not resume all torrents',
          invalidate: [torrentsProvider, allTorrentsProvider],
        );
      case _QbOverflowAction.toggleAltSpeed:
        return runTorrentAction(
          context,
          ref,
          action: (service) => service.toggleAlternativeSpeedLimits(),
          successMessage: 'Alternative speed limits toggled',
          failureMessage: 'Could not switch the speed limits',
          invalidate: [transferInfoProvider],
        );
    }
  }
}

enum _QbOverflowAction { pauseAll, resumeAll, toggleAltSpeed }
