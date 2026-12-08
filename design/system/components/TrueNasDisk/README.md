# TrueNasDisk

One disk's page under the Storage tab: what the disk reported, its temperature over the last seven days, and the facts the server keeps about it. Pushed from the Disks view and from a pool's topology.

Rendered from `lib/features/truenas/presentation/storage/truenas_disk_screen.dart`, over the shell's `lib/core/widgets/floating_bottom_nav_bar.dart`, by `test/design_catalog/true_nas_disk_catalog_test.dart`. The words come from `lib/features/truenas/domain/truenas_disk_words.dart`.

## Values

- Heading: the device name. Subtitle: the model, then the size, type and pool, `WDC WD40EFRX · 3.6 TB · HDD · pool tank`, or `… · unused`.
- Fault card, first, only when the disk reported uncorrectable errors. Its amber sentence is one of two: when ZFS counted none on the disk, `The disk reported 1 uncorrectable error. ZFS has counted none on it, so no data is damaged. A scrub checks every block.`; when ZFS counted some, `The disk reported 2 uncorrectable errors and ZFS counted 2 on it. A scrub checks every block and repairs what it can from the other disks.` Beneath it: `Disk reports`, `ZFS errors` (the em dash when the topology carried no counters), `Last scrub` (the pool's last finished scan as a date, or `Never`). A disk in a pool carries the remedy `Scrub pool tank`, the single amber fill, hidden while a scrub runs.
- `Temperature`: three rows like the rest of the page: `Now` `34 °C`, `Last 7 days` `29 to 38 °C`, `Average` `33 °C`. Each unknown value reads the em dash in its own row.
- `Disk`: `Serial` in mono, `Size`, `Spin down` (`Never` for an always-on disk, else `After 30 min`), `Description` (`None` when empty). Read only.

## Sources

- `disk.query` with `extra.pools` for the model, size, type, pool and spin-down.
- `disk.temperatures` (one positional list of names, valid on 25.04 and 25.10) for the current reading; `disk.temperature_agg` for the range. Both are `REPORTING_READ` reads.
- `alert.list` for the reported errors.
- `pool.query` for the ZFS counters on the disk's vdev entry and the pool's last scan.

## Semantics

Each section header is a heading; each row speaks one sentence. The remedy is a button of at least 44pt, its label the whole sentence.

## States in the catalog

Drawn in the dark and the light room, on a phone:

- Errors reported, ZFS none: `sdb`, with the first sentence and the remedy.
- Healthy SSD: `nvme0n1`, unused, no errors, never spins down; no ZFS rows and no remedy.
- Temperature unknown: `sdc` with no reading now and no range; the em dash throughout.
- Text at 200%: `sdb` with its fault card at twice the reading size.
