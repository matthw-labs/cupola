# UnraidTabs

Unraid's six tabs as the service shell mounts them, and the pages they push: Storage (its Array and Shares views), the containers, the virtual machines, the notifications, and the System tab. The Overview is [`ServiceOverview`](../ServiceOverview/README.md).

Rendered from `lib/features/unraid/presentation/unraid_screen.dart`, `unraid_disk_screen.dart`, `unraid_container_screen.dart`, `unraid_share_screen.dart` and `unraid_system_screen.dart`, its words from `lib/features/unraid/domain/unraid_array_words.dart`, `unraid_container_words.dart` and `unraid_system_words.dart`, its writes from `lib/features/unraid/presentation/unraid_actions.dart`, by `test/design_catalog/unraid_tabs_catalog_test.dart`, against the catalog's own fake Unraid 7.3.5 server (`test/design_catalog/unraid_world.dart`; the app's real client talks to it over HTTP).

## Values

- **No tab root prints its own heading.** The tab bar names the place, as on TrueNAS: no "Containers" under **Docker**, no "Array disks" under **Storage**.
- **Storage holds two views** behind a `PageTabs` bar, exactly as TrueNAS's Storage holds Pools, Datasets, Shares and Disks: **Array** (the tab's own root) and **Shares** (`?view=shares`). The old `/stack/unraid/array` and `/stack/unraid/shares` rewrite to them in one hop, query intact.
- **Rows.** A container and a disk are their own outlined plate: a 34pt glyph plate in the condition's tone at 12%, the name in `bodyMedium` at 600, the clauses under it in `bodySmall`, the reading at the row's end. A slot row and a share row are doors: a tap opens their page, and the row speaks one sentence with its hint.
- **A disk row reads `Healthy · 18.0 TB · sdb`**, and `reported 3 errors` after it in amber when the drive has logged any. Only that clause takes the tone: a big drive is not a fault. The size goes through the shared byte ladder (`formatBytes`), the same one TrueNAS's disk rows use.
- **The parity card** is drawn like TrueNAS's scrub card on a pool page: the title (`Checking parity 42%`, `Parity check stopped at 42%`, `Parity check`), a 6pt progress bar while it runs, the figure line (`146.5 MB/s · 2 errors so far`; `Sat 5 Dec · 4 h 52 min · 3 errors found` once it has), then its controls. `no errors so far` keeps the metadata ink; any error count is amber.
- **Controls.** `Start check`, `Pause`/`Resume`, `Cancel check` are `OutlinedButton`s at a 44pt minimum with `VisualDensity.standard`. A running check is read again every 5 s while the tab is on screen. Start asks first, with one switch, *Write corrections to parity*, off by default; Cancel asks because the next check starts over.
- **The Update badge** (`lib/core/widgets/update_badge.dart`) sits beside a container's name, on the row and on the container's page. There is no update button: `updateContainer` is not in the API at the floor (4.25.3), and a control whose document the server rejects is worse than a badge that only says so.
- **A slot's page** opens from its row and reads both `array` (the slot) and `Query.disk(id)` (the drive): what Unraid says about the slot (state, capacity, filesystem use, temperature, reported errors), then the drive's own model, vendor, serial, type and interface, and SMART's verdict. Errors, a flagged slot and a temperature at or above 45 °C open the page as one amber card. A parity slot has no filesystem, so those rows read `—` rather than zero.
- **A container's page** shows the image, the space it takes, its published ports (`8080 → 80 · TCP`, host side first, as TrueNAS's container page draws them) and the one start or stop the row already offered. An unhealthy container is still up, so it offers Stop; a paused one offers no verb, because the floor API has no unpause. **No mounts**: the SDL types them `[JSON!]` without a shape and no capture proves one, so the page does not guess at one.
- **VM states.** A suspended VM (`PMSUSPENDED`) takes Resume and Force stop through its menu, like a paused one, and an idle one (`IDLE`, running but blocked) takes the running verbs: neither is offered Start, which libvirt refuses a suspended domain.
- **A share's page** shows size, used, free, cache use, allocator, split level, floor, the disks it includes and excludes, and its comment. It is read only and says so: no share mutation exists at the floor or at 4.37.11. `cow` and `color` are left out, because both are bare strings whose meaning the capture does not establish.
- **The System tab** is TrueNAS's hub row shape: the release `info` already answers, one row per service Unraid runs (`Query.services`: state, version, when it started), then the box's own settings from `vars` (hostname, time zone, time servers, start array, HTTP and HTTPS ports, SSL, SSH, Telnet). Every row carries `read only` under its value, because neither capture declares a service or a `vars` mutation, and one `Open in Unraid` row opens the box's web UI at the origin the connection reaches.
- **The Notifications tab** is two lists behind `Unread` and `Archived` pills, with `Archive all` at the header row's end while the unread list holds something (never over the archive, never over nothing). The archived list is read only when its pill is chosen, and an archived row offers nothing. A list that reached the read's limit while the server holds more states the cap at its head (`Showing 100 of 250 unread notifications`), with both numbers the server gave.
- **Empty lists** are `AppEmptyState` with a glyph, a title and a sentence, as TrueNAS's Pools and Apps are.

## Semantics

A container row is one node (`immich, running · Up 3 days`) with its start or stop button outside that node, so the control keeps its own name. A disk row is one sentence, clauses in reading order (`Disk 1, Healthy, 18.0 TB · sdb, reported 3 errors, 38 degrees`), and so is a share row. A row that opens a page carries the hint (`opens Disk 1`, `opens media`) on that one node. A dimmed control keeps its 44pt target, its name and a hint naming the scope (`requires a key that can write Docker`), and answers a tap with the reason and a way to fix it.

## States in the catalog

Drawn in the dark and the light room, on a phone.

- Array, a check 42% through: the card with its progress bar, speed and the 2 errors found so far, then the slots.
- Storage with **Shares** chosen: the two views, with size, used and the comment per share, each row a door to its page.
- System: the release, three services (one stopped), the box's settings from `vars`, every row read only, and the web UI door.
- A slot's page: a flagged drive at 47 °C with 3 reported errors, the amber card, the slot facts, then the drive's model, serial, SMART verdict and interface.
- A container's page: an update waiting, the one verb it offers, the image, the space it takes and its two published ports.
- A share's page: capacity, cache use, allocator, split level, floor, the included disks and the comment.
- Docker: running rows, a stopped one, and `radarr` with an update waiting.
- Docker with an unhealthy and a paused container: the sick one offers Stop, the paused one no verb. The same two on their pages: Stop offered, and no verb at all.
- VMs: a running instance, a paused one and a stopped one.
- VMs with a suspended and an idle instance: both take their actions through the menu, and neither wears Start.
- Notifications: the two pills with their counts, `Archive all`, and two unread rows.
- Notifications, capped: the head note stating 100 shown of 250 unread.
- Notifications with **Archived** chosen: the other document, one row, and nothing to act on.
- Stopping Plex: the question a container's Stop asks, the same copy TrueNAS's app Stop uses.
- Text at 200%: the Array tab. The parity card's two controls stack rather than clip their labels, each slot's clauses wrap under its name, and the temperature drops under them instead of squeezing the words into a column three words wide.
