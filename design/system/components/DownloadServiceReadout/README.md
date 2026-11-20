# DownloadServiceReadout

Rendered from `lib/core/widgets/download_service_readout.dart` by `test/design_catalog/download_service_readout_catalog_test.dart`.

The download services lead with a download rate. Torrent rooms pair it with the upload rate. Usenet rooms pair it with the size left in the queue. One line under the figures carries activity from that service's own sources.

While the figures load, the labels and the card stay in place. An unavailable rate or size reads `—`. The queue can keep its last known sample, with its age and without old estimates.

The catalog includes the four service rooms and NZBGet at 200% text size.
The fault notice puts its action below the message when the two need more room.
