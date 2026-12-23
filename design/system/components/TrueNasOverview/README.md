# TrueNasOverview

The Overview tab of TrueNAS: what needs you first, then the notices, the pools, what runs, and the machine.

Rendered from `lib/features/truenas/presentation/overview/truenas_overview_screen.dart` (over `lib/core/widgets/service_overview.dart`), by `test/design_catalog/true_nas_overview_catalog_test.dart`. Its words come from the pure folds in `lib/features/truenas/domain/truenas_overview.dart`.

## Values

- **Needs you** (only with an alert that needs somebody): a `StorageAlertCard` per alert, in TrueNAS's order, with `Dismiss` and no `Open alert`. A disk's pool shows its scrub as the fill; any other alert shows its headline and Why?, with no fill.
- **Notices** (only with one): a dot in its tone, a line of words. Updates are blue and open the Apps tab; news alerts are neutral and have no door.
- **Pools**: the headline `3 healthy` or `2 of 3 healthy`, then one row per pool, each opening its page.
- **Running**: apps (`14 of 14 apps`, a crash first, then the updates), virtual machines and containers (only when the kind has any; when one of the server's subsystems did not answer, the count is a floor, `1+ virtual machines running`, with `Some could not be read` in amber), and services (the running ones by their names, `SMB, NFS and 1 other`, with `2 on · 1 off`). Each line loads and fails on its own.
- **Machine**: CPU, Memory and Uptime, each only when TrueNAS gave the figure, then the Graphs row.

On a desktop window (from 960) the Overview takes the Home's two columns: Needs you, Pools and Running on the left, Notices and Machine on the right, the capability banner across the top. Below 960 it is one column in the reading well.

## Where it departs from the board

No `Warmest disk` line (no read of disk temperatures yet), no replication notice and no `Clear all` (lot B), and the alert card's ghost button is `Dismiss`, not `Open disk`, because there is no disk page.

## Semantics

Each line is one sentence. A door is the whole row and says where it leads.

## States in the catalog

Drawn in the dark and the light room, on a phone.

- A healthy NAS: three pools, 14 apps with 4 updates, one VM off, SMB, NFS and SSH on.
- A disk with uncorrectable errors on pool `other`: the card first, the pool drawn amber.
- A certificate that expires: a non-disk alert with its Why?.
- TrueNAS not answering.
- A healthy NAS on a desktop window at 1280: the two columns.
