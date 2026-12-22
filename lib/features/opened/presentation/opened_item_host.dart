import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/capability/audience.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/deluge/presentation/widgets/add_deluge_torrent.dart';
import 'package:cupola/features/nzbget/presentation/widgets/add_nzb_button.dart'
    as nzbget;
import 'package:cupola/features/opened/data/opened_items.dart';
import 'package:cupola/features/opened/domain/opened_item.dart';
import 'package:cupola/features/opened/presentation/add_to_sheet.dart';
import 'package:cupola/features/qbittorrent/domain/picked_torrent_file.dart';
import 'package:cupola/features/qbittorrent/presentation/widgets/add_torrent_button.dart';
import 'package:cupola/features/sabnzbd/presentation/widgets/add_nzb_button.dart'
    as sabnzbd;
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/shell/domain/shell_audience.dart';
import 'package:cupola/features/transmission/presentation/widgets/add_transmission_torrent.dart';

/// Shows what the system opened Cupola with, over the page the user is on: the
/// add form of the client that takes it, filled in.
///
/// Around the shell, so a link tapped before the first run is over is shown
/// once there is an app to show it in. One at a time: a second link waits for
/// the first one's form to close.
class OpenedItemHost extends ConsumerStatefulWidget {
  const OpenedItemHost({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<OpenedItemHost> createState() => _OpenedItemHostState();
}

class _OpenedItemHostState extends ConsumerState<OpenedItemHost> {
  bool _showing = false;

  @override
  void initState() {
    super.initState();
    // Whatever arrived before the shell did.
    WidgetsBinding.instance.addPostFrameCallback((_) => _showWaiting());
  }

  Future<void> _showWaiting() async {
    if (_showing) return;
    _showing = true;
    try {
      while (mounted) {
        final item = ref.read(openedItemsProvider.notifier).take();
        if (item == null) return;
        await _show(item);
      }
    } finally {
      _showing = false;
    }
  }

  Future<void> _show(OpenedItem item) async {
    switch (item) {
      case OpenedRefusal(:final reason):
        SnackBarHelper.error(context, reason.sentence);
      case OpenedDownload():
        // A household member has no download client, and never reads the name
        // of one.
        if (ref.read(shellAudienceProvider) == Audience.requester) {
          SnackBarHelper.info(
            context,
            'Whoever runs the server adds the downloads. Ask for a movie or a '
            'series in Discover.',
          );
          return;
        }
        final connection = await _connectionFor(item);
        if (connection == null || !mounted) return;
        // The forms read the connection in view (its categories, its folder),
        // so the one chosen is put in view, as the lens badge would: the
        // download is then found in the room it was added to.
        // Not when it is in view already: naming it would rebuild its client
        // under whatever is being read through it.
        final inView = ref.read(activeInstanceProvider(connection.service));
        if (inView?.id != connection.id) {
          await ref
              .read(activeInstancesProvider.notifier)
              .select(connection.service, connection.id);
          if (!mounted) return;
        }
        await openAddForm(context, ref, connection.service, item);
    }
  }

  /// The connection to add [item] to: the only one there is, or the one the
  /// user picks. Null when they pick none, or go to set one up.
  Future<ServiceInstance?> _connectionFor(OpenedDownload item) async {
    final connections = connectionsFor(
      item.kind,
      ref.read(currentSettingsProvider),
    );
    if (connections.length == 1) return connections.single;
    final choice = await AppBottomSheet.show<AddToChoice>(
      context: context,
      title: addToTitle(item.kind),
      subtitle: connections.isEmpty
          ? nothingToAddTo(item.kind)
          : item.name ?? 'Pick the connection to add it to',
      icon: Symbols.add_link_rounded,
      builder: (_) => AddToSheet(kind: item.kind),
    );
    if (!mounted) return null;
    switch (choice) {
      case AddToConnection(:final connection):
        return connection;
      case AddToSetUp(:final service):
        unawaited(context.push(ServiceRoutes.setUp(service)));
        return null;
      case null:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(openedItemsProvider, (_, waiting) {
      // Off this notification: showing takes the item, which writes the
      // provider being heard.
      if (waiting.isNotEmpty) scheduleMicrotask(_showWaiting);
    });
    return widget.child;
  }
}

/// The title the picker shares with the form it leads to.
String addToTitle(DownloadKind kind) => switch (kind) {
  DownloadKind.torrent => 'Add torrent',
  DownloadKind.nzb => 'Add NZB',
};

/// What the picker says when no client is set up. The link is not kept while
/// the user sets one up, so it says to open it again.
String nothingToAddTo(DownloadKind kind) => switch (kind) {
  DownloadKind.torrent =>
    'Set up a torrent client, then open the torrent again',
  DownloadKind.nzb => 'Set up a Usenet client, then open the file again',
};

/// Opens [service]'s own add form with [item] filled in.
Future<void> openAddForm(
  BuildContext context,
  WidgetRef ref,
  ServiceKey service,
  OpenedDownload item,
) => switch ((service, item)) {
  (ServiceKey.qbittorrent, OpenedMagnet(:final link, :final name)) =>
    showAddTorrentSheet(context, link: link, name: name),
  (ServiceKey.qbittorrent, OpenedFile(:final name, :final bytes)) =>
    showAddTorrentSheet(
      context,
      files: [PickedTorrentFile(name: name, bytes: bytes)],
    ),
  (ServiceKey.transmission, OpenedMagnet(:final link, :final name)) =>
    showTransmissionAddTorrent(context, ref, link: link, name: name),
  (ServiceKey.transmission, OpenedFile(:final name, :final bytes)) =>
    showTransmissionAddTorrent(context, ref, file: bytes, name: name),
  (ServiceKey.deluge, OpenedMagnet(:final link, :final name)) =>
    showDelugeAddTorrent(context, ref, link: link, name: name),
  (ServiceKey.deluge, OpenedFile(:final name, :final bytes)) =>
    showDelugeAddTorrent(context, ref, file: bytes, name: name),
  (ServiceKey.sabnzbd, OpenedFile(:final name, :final bytes)) =>
    sabnzbd.showAddNzbSheet(
      context,
      ref,
      opened: PickedNzbFile(name: name, bytes: bytes),
    ),
  (ServiceKey.nzbget, OpenedFile(:final name, :final bytes)) =>
    nzbget.showAddNzbSheet(
      context,
      ref,
      opened: PickedNzbFile(name: name, bytes: bytes),
    ),
  _ => throw StateError('${service.name} adds no ${item.kind.name}'),
};
