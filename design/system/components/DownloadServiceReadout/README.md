# DownloadServiceReadout

Rendered from `lib/core/widgets/download_service_readout.dart` by `test/design_catalog/download_service_readout_catalog_test.dart`.

The download services lead with a download rate. Torrent rooms pair it with the upload rate. Usenet rooms pair it with the size left in the queue. One line under the figures carries activity from that service's own sources. A figure keeps the display ceiling and its unit the reading size, so the units of the two are one size.

While the figures load, the labels and the card stay in place. An unavailable rate or size reads `—`. The queue can keep its last known sample, with its age and without old estimates.

The five rooms share one skeleton below the readout, and it opens with Needs you on all five whether or not anything is wrong: a healthy client reads *Nothing stuck or errored*, a fault keeps the amber notice. A torrent client's Session region opens with what this run of the daemon has moved (downloaded, uploaded, the ratio between them), then its own limits and free space; its rail counts Seeding beside Downloading, because a seedbox at rest is not idle. A usenet room's Disk region draws the free space the daemon already reports, in the same row shape and words, naming the folder it measured. A torrent client's Finished today lists what landed today on the local calendar day, newest first, with its size, its age and its ratio; the other three clients' equivalent sections are described in ServiceOverview.

The catalog includes the five service rooms, each also drawn tall enough to show the regions below its readout, and NZBGet at 200% text size. The SABnzbd room with a downloading job SABnzbd gave no percentage for draws no bar and no `0%` label on that row. The Transmission room with a torrent stalled only a moment rests at *Nothing stuck or errored*, as its queue files it under Downloading until the stuck threshold.
The fault notice puts its action below the message when the two need more room.
