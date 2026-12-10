# TrueNasProtection

The Protection tab of the TrueNAS console: what protects the data, in one sentence first, then each kind of task with its outcome and its schedule.

Rendered from `lib/features/truenas/presentation/data_protection/truenas_data_protection_screen.dart` by `test/design_catalog/true_nas_protection_catalog_test.dart`, over the service tab's page (`TrueNasTabHost`). The words come from `lib/features/truenas/domain/truenas_protection.dart`: the schedule, the retention, each run's outcome and each pool's scrub.

## What the tab answers first

The summary sentence. Its bold lead comes first: `1 task failed.` names the failure, then `In progress:`, then `Everything ran.` with the last run's time, then `Nothing has run yet.` or `No tasks yet.`. Overdue pools and switched-off tasks follow in the dim rest. No sentence while a read is loading or has failed: each group shows its own failure.

## Values

- Each group is a heading over one card of rows: Replication, Snapshots, Scrub, Cloud sync and rsync.
- A row's outcome is a 7pt dot in its tone and the words: `Succeeded 3 h ago`, `Taken 20 min ago`, `Failed 2 h ago`, `In progress`, `Waiting`, `Stopped 1 day ago`, `Off`, `Not run yet`.
- A pool's scrub reads `Scrubbing · 42%`, `Scrub stopped at 42%` for a paused scrub (neutral, with Run now offered), `Clean 2 days ago` only for a reported 0 errors, `Finished 2 days ago` in the neutral tone when TrueNAS sent no error count, `Found 3 errors`, `Never scrubbed`, or `Not scrubbed for 41 days` when the last finished scrub is older than the threshold (35 days, or the scrub task's own).
- The dim line is the schedule in words (`Every day at 03:00`, `Weekdays at 00:00`), or for a snapshot the schedule, the retention and `with children`. A replication with no schedule reads `After each snapshot` or `Run by hand`.
- Tone: green is a run that finished or a snapshot taken, clean; amber is a fault (a failed run, errors found, a scrub overdue, a pool never scrubbed with no task to scrub it); blue is a run in progress or queued; neutral is off, stopped, or not run yet. Red never appears: the NAS answered.

## Semantics

A row with a task is one button that speaks one sentence: the name, the outcome, the schedule (`flash-to-data, Succeeded 3 h ago, Every day at 03:00`). Run now and the switch stay their own controls. A pool without a scrub task is not a button.

## Why delete lives in the sheet

The row opens a task sheet: the outcome, the failure text in full (selectable), the facts (direction, datasets, naming, retention, path, the scrub's threshold) and the actions. Delete sits there, not in the row, so a row carries only the two controls that run and pause a task. Delete asks first and names what stops: a scrub task's delete says `"data" will no longer be scrubbed on a schedule.`, since the pool stays.

## States in the catalog

Drawn on a phone in the dark and the light room, and on a desktop window.

- All ran: three replications succeeded, two snapshot tasks (one off), two pools scrubbed and scheduled.
- A failure and an overdue pool: one replication failed, one pool not scrubbed for 41 days with no task, one replication running.
- A paused scrub (`Scrub stopped at 42%`, neutral, Run now offered) beside a finished scrub with no reported error count (`Finished`, neutral, not Clean).
- No tasks at all: the pools are present and never scrubbed.
- The task sheet of the failed replication, opened by a tap on its row.
- Text at 200% of the failure scene.
