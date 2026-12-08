# TrueNasDisks

The Disks view of the TrueNAS Storage tab: every disk the server holds, in two sections, the disks in a pool and the disks in none. Each row opens the disk's own page.

Rendered from `lib/features/truenas/presentation/storage/truenas_disks_screen.dart`, over the shell's `lib/core/widgets/floating_bottom_nav_bar.dart`, by `test/design_catalog/true_nas_disks_catalog_test.dart`. The words come from `lib/features/truenas/domain/truenas_disk_words.dart`.

## Values

- Two section headers, `In pools` and `Not in a pool`, each with its count on the right in the data role.
- Row: the device name in mono (`sdb`), then `4.0 TB · HDD · pool tank`, or `2.0 TB · SSD · unused` for a disk in no pool. A disk that reported uncorrectable errors appends `reported 1 error` (or `N errors`), and only that clause is amber.
- Trailing: the current temperature (`34 °C`), or the em dash when the disk reported none. A chevron.
- Order within a section is by name as a person counts (`sdb` before `sdc`, `nvme0n1` before `nvme10n1`).

## Tone

A disk in no pool is backlog: neutral, never amber. The amber clause is the only amber on the row, and it is the fault the server reported.

## Semantics

Each row is one tappable card that opens the disk's page; the name, the summary and the temperature are read in order.

## States in the catalog

Drawn in the dark and the light room, on a phone, and on a desktop window:

- Disks: two disks in `tank` and two in no pool, each with its temperature.
- A disk reporting an uncorrectable error: its clause alone is amber.
- Text at 200%: the rows at twice the reading size.
- On a desktop window the rows read in the 720 reading well.
