import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/features/services/presentation/service_band_ink.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/deluge/presentation/deluge_actions.dart';
import 'package:cupola/features/deluge/presentation/deluge_provider.dart';
import 'package:cupola/features/deluge/presentation/widgets/add_deluge_torrent.dart';

/// Deluge's band action: the tools that belong to the connection rather than to
/// one tab, drawn on every tab of its bar exactly as the other torrent clients'
/// are.
///
/// The menu beside Add holds the two global limits. The others keep their slow
/// mode there; Deluge has one set of limits and no switch, so what it offers is
/// the limits themselves.
class DelugeActionsBar extends ConsumerWidget {
  const DelugeActionsBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: const [_AddTorrentButton(), _DelugeOverflowMenu()],
    );
  }
}

class _AddTorrentButton extends ConsumerWidget {
  const _AddTorrentButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return IconButton(
      icon: Icon(
        Symbols.add_rounded,
        color: serviceBandInk(context, ServiceKey.deluge),
      ),
      onPressed: () => showDelugeAddTorrent(context, ref),
      tooltip: 'Add torrent',
    );
  }
}

class _DelugeOverflowMenu extends ConsumerWidget {
  const _DelugeOverflowMenu();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The configured gate comes first: a service provider that throws is a
    // provider Riverpod retries, and a header drawn over an unconfigured
    // connection would ask a question the placeholder already answers.
    final configured = ref
        .watch(currentSettingsProvider)
        .isServiceConfigured(ServiceKey.deluge);
    final session = configured
        ? ref.watch(delugeSessionProvider).asData?.value
        : null;
    return PopupMenuButton<bool>(
      icon: Icon(
        Symbols.more_vert_rounded,
        color: serviceBandInk(context, ServiceKey.deluge),
      ),
      tooltip: 'Queue options',
      onSelected: (isDownload) => setDelugeGlobalLimit(
        context,
        ref,
        isDownload: isDownload,
        currentKb: isDownload
            ? session?.downloadLimitKb
            : session?.uploadLimitKb,
      ),
      itemBuilder: (context) => [
        for (final isDownload in const [true, false])
          PopupMenuItem(
            value: isDownload,
            // The dialog starts from the limit in force. Until that is known,
            // it would start empty over a limit nobody can see.
            enabled: session != null,
            child: Text(
              isDownload ? 'Global download limit' : 'Global upload limit',
            ),
          ),
      ],
    );
  }
}
