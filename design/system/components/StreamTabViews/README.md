# StreamTabViews

The views bar a media server's Libraries tab draws above its page, on all three servers: Libraries |
Playlists, and what each view holds.

Rendered from `lib/features/stream/presentation/widgets/stream_tab_views.dart` (which draws
`PageTabs` over `StreamView.of(tab, service)`), with the real `StreamLibrariesScreen`,
`PlexPlaylistsScreen` and `JellyfinPlaylistsScreen` under it, by
`test/design_catalog/stream_tab_views_catalog_test.dart`. The bar's own widget is
`lib/core/widgets/page_tabs.dart`; the vocabulary is `lib/features/stream/domain/stream_view.dart`;
the playlist row is `lib/features/stream/presentation/widgets/stream_playlist_row.dart`.

## Values

- A view is a query value of its tab's root: `?view=playlists` on `/stack/plex/libraries`. The tab's
  first view is the tab root alone, and the address a tab shipped under still redirects in one hop
  (`/stack/plex/playlists`).
- The bar is `PageTabs`, the same pill row TrueNAS's Storage and Apps roots use: the selected view is
  the filled pill, the others quiet.
- Its labels come from `StreamView.label`, and its `semanticLabel` from the tab: `Libraries views`.
- It sits under the bands the tab bar floats above the page, in the tab's reading well, and above the
  list's states so it stays reachable when the list is empty or did not answer.

## The playlists view

One row for all three servers (`StreamPlaylistRow`): a glyph, the name, what it holds and how long,
and how many entries at the end. Plex reads `/playlists`, whose answer carries an update date and a
smart flag, so its row says `Updated 4 days ago` and a smart playlist is blue. Jellyfin and Emby read
`GET /Items?includeItemTypes=Playlist` (Jellyfin's OpenAPI, `paths./Items.get`), whose answer carries
no update date, so their rows say the two facts they have and stop there.

## A playlist, opened

Tapping a playlist row opens the playlist's entries (`StreamPlaylistScreen`, at
`libraries/playlist/:id` inside the Libraries branch): the name, the server's count
(a floor while paged, an em dash when nobody could read one), and the entries in the
playlist's own order, each row numbered and each opening its title through
`openStreamItem`. Plex reads `/playlists/{ratingKey}/items`; Jellyfin and Emby read
their entries as the children of the playlist through the item query they already
read an album's tracks through. A read that fails is the failure state with its
remedy, never an empty playlist.

## What the caller provides

The service, the tab and the view in view. The screen passes the connection it reads (`?i=`) so a
switch keeps the visit on the same server.

## Where it departs from the board

Nothing departs. Playlists used to be a tab of Plex's own bar; the three servers now share one shape
for Libraries, so it is that tab's second view and the bar has one entry for the rooms.

## States in the catalog

Drawn in the dark and the light room, on a phone.

- Libraries tab, view Playlists on Plex: the bar with Playlists selected, then the server's playlists
  with their date.
- Libraries tab, view Libraries: the same bar with Libraries selected, then the rooms.
- View Playlists on Emby: the same view from the item query, the same row without a date the endpoint
  does not carry.
- View Playlists at 200%: both words stay whole in the bar, and the playlist row keeps its figure.
- A playlist on Plex: Film night with its entries in order, numbered.
- A playlist on Emby: the same page over the item query, the entries in the same order.
