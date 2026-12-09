# DownloadClientQueue

Rendered from `lib/features/services/presentation/client_queue_browser.dart` and `lib/features/qbittorrent/presentation/widgets/torrent_selection_bar.dart` by `test/design_catalog/download_client_queue_catalog_test.dart`.

The four download clients open on All. Torrents group as Needs you, Downloading, Waiting, Seeding and Stopped. Usenet clients show Processing for jobs being repaired or unpacked. Unfamiliar states go under Other. A single surface, divided into lazy rows, holds each section. The heading carries the shared status, and a row shows its own status when it adds information.

Search and status filters narrow the view. Sort reorders rows within each section. The chosen field and direction are visible beneath the filters. Missing values follow known values in either direction. Stale speeds and estimates do not provide sort keys.

qBittorrent also offers its category, tag, tracker and completed views. SABnzbd can sort by reported time left. NZBGet offers queue order, name, progress and size. Usenet clients report rates for the whole queue.

Every row carries a ⋯ menu on all four clients. On qBittorrent it offers Stop or Resume, Force recheck, Look for peers again and Remove…, and that torrent's speed limits stay on its own page. On Transmission it offers the same commands plus Download limit and Upload limit, beside Stop or Resume, Move to top and Remove…. On the two usenet clients it offers Stop or Resume and Remove job, and the menu asks before a job leaves the queue. Remove is the lexicon's verb on every client and on Activity; only the files choice keeps the word Delete.

Long-press a torrent to start a selection, then tap another to add or remove it. On a phone, the bar shows the count and Cancel above four equally wide actions. Resume, Force resume, Stop and Remove torrents each have a visible label below their icon. The action cells reflow to two or one per row as the reading size grows. A wide frame fits the count, Cancel and all four actions on a single row. Remove torrents uses a neutral surface and opens the confirmation dialog.

The catalog covers all four clients, Sort, and the queue at 200% reading size. The qBittorrent selection scenes use a long press and a second pick on a phone at both reading sizes and in a wide window. On a wide window the queue's rows read in the 720 reading well, not across the page, and the catalog draws it at 1280 wide and at a tablet's 1180.
