# DownloadSelectionBar

The bar that stands up while download rows are selected.

Rendered from `lib/core/widgets/download_selection_bar.dart` by `test/design_catalog/download_selection_bar_catalog_test.dart`.

A caller supplies the count, the way out and two to four actions; the widget decides the arrangement. The count and Cancel share a line, and the actions sit under them in equal cells, each a glyph over the word that names it. A wide frame puts Cancel, the count and every action on one row, from a measure rather than from the platform: the width and the reader's text size decide when there is room. The action cells reflow to two, three or one column by what divides the action count evenly, so no row ever carries a placeholder cell and no action label is ellipsised. Every action keeps a 44pt target with `VisualDensity.standard` pinned, and the bar clears the floating bottom nav bar by its own measured height.

The remove action takes the low-emphasis fill, never a tone: the confirmation carries the weight, in words. Its accessible name is the whole sentence (*Remove selected torrents*), so the short label is never what a screen reader hears alone. Nothing selected draws nothing at all.

The catalog draws four actions (qBittorrent's Stop, Resume, Force resume and Remove) and three (the two usenet clients' Stop, Resume and Remove), each on a phone, the three at 200% reading size where the cells fall to one column, and the four in a wide window on one row. qBittorrent's own `TorrentSelectionBar` is the same arrangement, kept beside this one until that feature's screen is next touched; the four torrent commands are torrent-only.
