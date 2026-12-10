@Tags(['catalog'])
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/widgets/service_overview.dart';
import 'package:cupola/features/jellyfin/presentation/jellyfin_tab_screens.dart';
import 'package:cupola/features/plex/presentation/plex_tab_screens.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/stream/domain/stream_view.dart';
import 'package:cupola/features/stream/presentation/stream_libraries_screen.dart';
import 'package:cupola/features/stream/presentation/stream_playlist_screen.dart';

import '../test_helpers/profiles/profiles.dart';
import 'catalog.dart';
import 'stream_world.dart';

/// The views bar a media server's Libraries tab draws on every server:
/// Libraries | Playlists, and what each view holds.
void main() {
  Widget plexPlaylists() => const StreamWorldScope(
    // The screen's own name, as the router mounts it under the tab bands.
    child: PlexPlaylistsScreen(
      topPadding: ServiceOverviewPage.hostedTopPadding,
    ),
  );

  Widget libraries() => const StreamWorldScope(
    child: StreamLibrariesScreen(
      service: ServiceKey.plex,
      showAppBar: false,
      topPadding: ServiceOverviewPage.hostedTopPadding,
      view: StreamView.libraries,
    ),
  );

  Widget plexPlaylist() => const StreamWorldScope(
    child: StreamPlaylistScreen(
      service: ServiceKey.plex,
      playlistId: '900',
      playlistTitle: 'Film night',
    ),
  );

  Widget embyPlaylist() => const StreamWorldScope(
    child: StreamPlaylistScreen(
      service: ServiceKey.emby,
      playlistId: '900',
      playlistTitle: 'Film night',
    ),
  );

  Widget embyPlaylists() => const StreamWorldScope(
    child: JellyfinPlaylistsScreen(
      service: ServiceKey.emby,
      topPadding: ServiceOverviewPage.hostedTopPadding,
      view: StreamView.playlists,
    ),
  );

  catalogCard(
    'StreamTabViews',
    overrides: () => startStreamWorld(
      Profiles.p1
          .withConnection(WorldConnections.plex)
          .withConnection(WorldConnections.emby),
    ),
    scenes: [
      CatalogScene(
        'Libraries tab · view Playlists on Plex: the views bar with Playlists '
        'selected, then the server\'s playlists with their date',
        (_) => plexPlaylists(),
        width: 390,
        height: 844,
        id: 'playlists-view',
      ),
      CatalogScene(
        'Libraries tab · view Libraries: the same bar with Libraries selected, '
        'then the rooms',
        (_) => libraries(),
        width: 390,
        height: 844,
        id: 'libraries-view',
      ),
      CatalogScene(
        'Libraries tab · view Playlists on Emby: the same view drawn from the '
        'item query, the same row without a date the endpoint does not carry',
        (_) => embyPlaylists(),
        width: 390,
        height: 844,
        id: 'emby-playlists-view',
      ),
      CatalogScene(
        'Libraries tab · a playlist on Plex: Film night with its entries in '
        'order, numbered',
        (_) => plexPlaylist(),
        width: 390,
        height: 844,
        id: 'playlist-plex',
      ),
      CatalogScene(
        'Libraries tab · a playlist on Emby: the same page over the item '
        'query, the entries in the same order',
        (_) => embyPlaylist(),
        width: 390,
        height: 844,
        id: 'playlist-emby',
      ),
      CatalogScene(
        'Libraries tab · view Playlists at 200%: the bar keeps both words whole '
        'and the row keeps its figure',
        (_) => plexPlaylists(),
        width: 390,
        height: 844,
        textScale: catalogTextScale,
        id: 'playlists-200',
      ),
    ],
  );
}
