# TrueNasDataset

The dataset page of the TrueNAS Storage section: who uses the dataset, who owns it and who may write to it, and how it is kept. Pushed from the Datasets list; its snapshots sit at the foot.

Rendered from `lib/features/truenas/presentation/datasets/truenas_dataset_detail_screen.dart`, over the shell's `lib/core/widgets/floating_bottom_nav_bar.dart`, by `test/design_catalog/true_nas_dataset_catalog_test.dart` (the `TrueNasDataset` card). The words come from `lib/features/truenas/domain/truenas_dataset_words.dart`.

## Values

- Header: the dataset's short name, and under it the used and available space: `1.80 TiB used · 4.10 TiB available`.
- `Used by`: one row per share, app, VM or task on the dataset, in words: `SMB share media`, `NFS share /mnt/tank/media`, `App Jellyfin`, `VM win11`. An app reads its title from the apps list once that list has loaded, and its id until then. The pool's container and VM disks read once, as `Containers and VMs keep their disks here`. An app row is a chevron row and opens the app's page; every other row is plain text. When nothing uses it, one line: `Nothing uses this dataset`.
- `Permissions`: `Owner` in mono as `user · group` (a machine string), `Access` in words from the mode bits (execute left out: `770` reads `Owner and group read and write; others none`), or `Set by an access list` when the mountpoint has one. A last row, `Edit permissions in TrueNAS`, opens the dataset's permissions editor in the browser, with the external-link glyph: the ACL editor on the mountpoint when an access list is set, the simple editor otherwise.
- `Dataset`: `Quota` (only when set), `Encryption` (`Not encrypted`, `Encrypted · unlocked`, `Encrypted · locked`, where locked is neutral), `Compression` with the ratio on the same line (`LZ4 · 1.02×`), `Record size`, `Dedup`, `Comment`, `Path`, `Type`.
- `Snapshots`: newest first, one row per snapshot. The name shows at once; the second line, `used <size> · <date>`, fills in per row as it is read. While it is read a skeleton line of the text's height holds the place; a failed read reads `used —`, never 0.

## Sources

- `Used by`: `pool.dataset.attachments` (the same reply on 25.04 and 25.10: `[{type, service, attachments: [names]}]`). App titles: `app.query`, read beside the page; an app shows its id until the list lands.
- `Permissions`: `filesystem.stat` of the mountpoint: `user`, `group`, `mode`, `acl`. A volume has no mountpoint, so no section; a failed read leaves the section out.
- `Encryption`: `pool.dataset.query` `encrypted` and `locked` (derived from `key_loaded`).
- `Snapshots`: a list of names, ordered by name with the newest name first, as TrueNAS's own snapshot page orders them (automatic names read newest first); the used space and date come per row, one read by id each.

## Semantics

Each section header is a heading; each row speaks one sentence. An action row is a button of at least 44pt, its label the whole sentence.

## States in the catalog

Drawn in the dark and the light room, on a phone, by `test/design_catalog/true_nas_dataset_catalog_test.dart`:

- Dataset: `tank/media` used by an SMB share and two apps, owner `apps · apps`, mode 770, not encrypted.
- Used by, with the pool and an app: `SMB share media`, `Containers and VMs keep their disks here`, and `App Jellyfin` (its title from the apps list), in the same card.
- Snapshots, scrolled to the list: five snapshots listed by name, newest name first (`pre-upgrade`, `manual-2025-11-30`, then the automatic ones by date). Each row's used space and date read on their own: `used 0 B` for the one that changed nothing, the year only on the 2025 manual snapshot, and the current year's dates without it.
- Text at 200%: the same page at twice the reading size; each used-by sentence and the access words stay whole, and the page scrolls rather than clipping them.
