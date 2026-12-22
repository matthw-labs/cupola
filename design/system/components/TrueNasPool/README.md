# TrueNasPool

The pool's page under the Storage tab, as a scrub runs or is paused: the scrub card with its controls, the pool's facts, and the topology with each disk's size, type, state and temperature.

Rendered from `lib/features/truenas/presentation/storage/truenas_pool_detail_screen.dart`, over the shell's `lib/core/widgets/floating_bottom_nav_bar.dart`, by `test/design_catalog/true_nas_pool_catalog_test.dart`. The scrub actions and their confirmation come from `lib/features/truenas/presentation/storage/truenas_storage_actions.dart`.

## Values

- Scrub card, while a scrub runs: `Scrubbing 42%`, a determinate bar, `About 2 h left · no errors so far` (the error count reads amber once it is above zero), and the controls `Pause` and `Cancel scrub`.
- Scrub card, stopped by a pause: `Scrub stopped at 42%` (`Scrub stopped` when no percentage is known) with the bar where it stopped, the dim line `The scrub waits until you start it again.`, and the controls `Start again` and `Cancel scrub`. START is not verified to resume a paused scrub from where it stopped, so the words promise only that it starts again.
- `Cancel scrub` asks first: `Cancel the scrub of tank?`, `The next scrub starts from the beginning.`, `Cancel scrub` and `Keep scrubbing`. Not red: red means unreachable.
- Snackbars: `Scrub stopped on tank` (pause), `Scrub started again on tank`, `Scrub canceled on tank`. Failures: `Could not stop the scrub`, `Could not start the scrub again`, `Could not cancel the scrub`.
- The info card's `Last scan` row is hidden while the scrub card shows (a running or stopped scan), so the scan is not said twice. Otherwise it reads the scan's state word and the day it ended, `Finished Sun 7 Dec 2025` (the year joins when it is not this year), with no percentage: TrueNAS reports a finished scan above 100, and no percent of a finished scan is drawn anywhere.
- Past 130% text the scrub's two controls stack full width, one under the other, as the app page's actions stack; below it they sit side by side.
- Topology: each vdev reads `RAIDZ2 of 3`, `mirror of 2`, or `1 disk`, with its state. Each member row shows its device name in mono, `3.6 TB · HDD · healthy`, and its temperature (amber at or above the disk's own critical threshold, on 25.10); a row opens the disk's page. A vdev state TrueNAS did not give, or one out of service on purpose, reads neutral; amber is a reported fault.

## Behaviour

While a scan runs and is not paused, the pool is read again every ten seconds, and only while the page is open. A paused scan is not polled.

## Semantics

The scrub controls are buttons of at least 44pt, each labelled with its action. A topology row is one button; its label is the disk's name and state.

## States in the catalog

Drawn in the dark and the light room, on a phone:

- Scrubbing 42%: the running card with its two controls.
- Errors on one disk: `Has errors` over the disk that has them.
- Scrub stopped at 42%: the same bar, the dim start-again line, Start again and Cancel scrub.
- Disks with temperatures: a healthy pool with no scan; each member row names its size, type and state, with its temperature.
- Finished scrub: a scan that ended Sun 7 Dec 2025 and that TrueNAS reports at 101%: the row reads `Finished Sun 7 Dec 2025`, with no percentage.
- State unknown vdev: the vdev carries no status, so it reads `State unknown` in the neutral tone, never amber.
