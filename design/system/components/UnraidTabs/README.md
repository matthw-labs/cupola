# UnraidTabs

Unraid's five section tabs, as the service shell mounts them: the Array and its parity check, the containers, the virtual machines, and the notifications. The Overview is [`ServiceOverview`](../ServiceOverview/README.md).

Rendered from `lib/features/unraid/presentation/unraid_screen.dart`, its words from `lib/features/unraid/domain/unraid_array_words.dart`, its writes from `lib/features/unraid/presentation/unraid_actions.dart`, by `test/design_catalog/unraid_tabs_catalog_test.dart`, against the catalog's own fake Unraid 7.3.5 server (`test/design_catalog/unraid_world.dart`; the app's real client talks to it over HTTP).

## Values

- **No tab root prints its own heading.** The tab bar names the place, as on TrueNAS: no "Containers" under **Docker**, no "Array disks" under **Array**.
- **Rows.** A container and a disk are their own outlined plate: a 34pt glyph plate in the condition's tone at 12%, the name in `bodyMedium` at 600, the clauses under it in `bodySmall`, the reading at the row's end.
- **A disk row reads `Healthy · 18.0 TB · sdb`**, and `reported 3 errors` after it in amber when the drive has logged any. Only that clause takes the tone: a big drive is not a fault. The size goes through the shared byte ladder (`formatBytes`), the same one TrueNAS's disk rows use.
- **The parity card** is drawn like TrueNAS's scrub card on a pool page: the title (`Checking parity 42%`, `Parity check stopped at 42%`, `Parity check`), a 6pt progress bar while it runs, the figure line (`146.5 MB/s · 2 errors so far`; `Sat 5 Dec · 4 h 52 min · 3 errors found` once it has), then its controls. `no errors so far` keeps the metadata ink; any error count is amber.
- **Controls.** `Start check`, `Pause`/`Resume`, `Cancel check` are `OutlinedButton`s at a 44pt minimum with `VisualDensity.standard`. A running check is read again every 5 s while the tab is on screen. Start asks first, with one switch, *Write corrections to parity*, off by default; Cancel asks because the next check starts over.
- **The Update badge** (`lib/core/widgets/update_badge.dart`) sits beside a container's name when the server says an image is waiting. There is no update button: `updateContainer` is not in the API at the floor (4.25.3), and a control whose document the server rejects is worse than a badge that only says so.
- **The Notifications tab** is two lists behind `Unread` and `Archived` pills, with `Archive all` at the header row's end while the unread list holds something (never over the archive, never over nothing). The archived list is read only when its pill is chosen, and an archived row offers nothing.
- **Empty lists** are `AppEmptyState` with a glyph, a title and a sentence, as TrueNAS's Pools and Apps are.

## Semantics

A container row is one node (`immich, running · Up 3 days`) with its start or stop button outside that node, so the control keeps its own name. A disk row is one sentence, clauses in reading order (`Disk 1, Healthy, 18.0 TB · sdb, reported 3 errors, 38 degrees`). A dimmed control keeps its 44pt target, its name and a hint naming the scope (`requires a key that can write Docker`), and answers a tap with the reason and a way to fix it.

## States in the catalog

Drawn in the dark and the light room, on a phone.

- Array, a check 42% through: the card with its progress bar, speed and the 2 errors found so far, then the slots.
- Docker: running rows, a stopped one, and `radarr` with an update waiting.
- VMs: a running instance, a paused one and a stopped one.
- Notifications: the two pills with their counts, `Archive all`, and two unread rows.
- Notifications with **Archived** chosen: the other document, one row, and nothing to act on.
- Stopping Plex: the question a container's Stop asks, the same copy TrueNAS's app Stop uses.
- Text at 200%: the Array tab. The parity card's two controls stack rather than clip their labels, each slot's clauses wrap under its name, and the temperature drops under them instead of squeezing the words into a column three words wide.
