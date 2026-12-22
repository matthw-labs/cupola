import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/features/services/presentation/service_band_ink.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/transmission/presentation/transmission_actions.dart';
import 'package:cupola/features/transmission/presentation/transmission_provider.dart';
import 'package:cupola/features/transmission/presentation/widgets/add_transmission_torrent.dart';

/// Transmission's band action: the tools that belong to the connection rather
/// than to one tab, drawn on every tab of its bar exactly as qBittorrent's are.
///
/// Add lives here because it is not a property of the queue: a torrent can be
/// added while reading what is seeding or the session's settings, and the queue
/// header that held it is one tab of four. The turtle is beside it for the same
/// reason: it is the daemon's global speed setting, and the speed it changes is
/// the one every tab is measuring.
class TransmissionActionsBar extends ConsumerWidget {
  const TransmissionActionsBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: const [_AddTorrentButton(), _TransmissionOverflowMenu()],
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
        color: serviceBandInk(context, ServiceKey.transmission),
      ),
      onPressed: () => showTransmissionAddTorrent(context, ref),
      tooltip: 'Add torrent',
    );
  }
}

class _TransmissionOverflowMenu extends ConsumerWidget {
  const _TransmissionOverflowMenu();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The configured gate comes first: a service provider that throws is a
    // provider Riverpod retries, and a header drawn over an unconfigured
    // connection would ask a question the placeholder already answers.
    final configured = ref
        .watch(currentSettingsProvider)
        .isServiceConfigured(ServiceKey.transmission);
    final turtle =
        configured &&
        (ref.watch(transmissionSessionProvider).asData?.value.altSpeedEnabled ??
            false);
    return PopupMenuButton<bool>(
      icon: Icon(
        Symbols.more_vert_rounded,
        color: serviceBandInk(context, ServiceKey.transmission),
      ),
      tooltip: 'Queue options',
      onSelected: (enabled) {
        HapticFeedback.selectionClick();
        runTransmissionAction(
          context,
          ref,
          action: (c) => c.setAltSpeedEnabled(enabled),
          successMessage: enabled
              ? 'Alternative speed limits on'
              : 'Speed limits off',
          failureMessage: enabled
              ? 'Could not turn speed limits on'
              : 'Could not turn speed limits off',
          invalidate: transmissionReadAfterWrite,
        );
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          value: !turtle,
          child: Text(turtle ? 'Full speed' : 'Slow mode'),
        ),
      ],
    );
  }
}
