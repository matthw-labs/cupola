# DownloadClientQueue

Rendered from `lib/features/services/presentation/client_queue_browser.dart` by `test/design_catalog/download_client_queue_catalog_test.dart`.

The four download clients open on All. Torrents group as Needs attention, Downloading, Waiting, Seeding and Stopped. Usenet clients show Processing for jobs being repaired or unpacked. Unfamiliar states go under Other. A single surface, divided into lazy rows, holds each section. The heading carries the shared status, and a row shows its own status when it adds information.

Search and status filters narrow the view. Sort reorders rows within each section. The chosen field and direction are visible beneath the filters. Missing values follow known values in either direction. Stale speeds and estimates do not provide sort keys.

qBittorrent also offers its category, tag, tracker and completed views. SABnzbd can sort by reported time left. NZBGet offers queue order, name, progress and size. Usenet clients report rates for the whole queue.

The catalog covers all four clients, Sort, and the queue at 200% reading size.
