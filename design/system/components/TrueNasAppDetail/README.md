# TrueNasAppDetail

The app page of the TrueNAS console: one installed app, its state and what it is made of (containers, ports, folders), its notes, and the two things it can do to its version (an update, going back).

Rendered from `lib/features/truenas/presentation/apps/truenas_app_detail_screen.dart` by `test/design_catalog/true_nas_app_detail_catalog_test.dart`, with its world in `test/design_catalog/truenas_apps_world.dart`. The parsing is pure, in `lib/features/truenas/domain/models/app.dart` (workloads) and `lib/features/truenas/domain/app_plain_text.dart` (notes and changelog), tested in `test/features/truenas/domain/`.

## Order

Each section appears only when it has something to show.

1. **Header**: the icon, the app's name (the page title is the same name, never the id), then its state line: the word with its tone dot, the app's own version (`1.37.5`, the package's `_1.6.58` left out), and `up to date` when no update waits. A running app adds one line under it, the resource line: `CPU 3% · Memory 612 MB · Network 1.2 MB/s`, in the dim data voice, from the `app.stats` event (receive plus transmit, summed over the app's interfaces). Until the first frame it is a shimmer of the line's height. A figure the event lacks reads `—`. A failed or refused stream draws no line at all: it is extra information, not a fault.
2. **Actions**: Start or Stop (Stop asks first), `Open <app>` when the app has one web page, and a `More` menu holding Delete app.
3. **Update card**, when an update waits (see below).
4. **Earlier versions**, when the app can go back and is not stopped.
5. **Containers**, **Ports**, **Folders**, **Notes**, each a flush title over one outlined card.

Several web pages (portals) replace the single `Open` button with a **Portals** list.

## What each section reads

- Containers: `active_workloads.container_details`. The service name, the state word with its dot (`Running`, `Starting`, `Created`, `Stopped`, `Crashed` in amber), and the image in the mono face. A row with the container's id ends in a chevron and opens its Logs page (`…/apps/app/<name>/logs?container=<id>`, see `TrueNasAppLogs`); a row with no id has no chevron.
- Ports: `active_workloads.used_ports`, one row per host port: `8096` host port, an arrow, then `8096 · TCP` container side. A published port with no host binding has no row.
- Folders: `active_workloads.volumes`. The host path in the mono face, then `as /container/path`, `read only` when mounted so. Paths wrap onto as many lines as they need and never end in an ellipsis, since the end of a path is what tells two folders apart. A volume TrueNAS manages (under `/mnt/.ix-apps/app_mounts`) reads `App data`, `as /config · kept by TrueNAS`. A Docker volume under `/mnt/.ix-apps/docker/volumes/<name>/_data` reads `Docker volume <name>`, or `Docker volume` for an anonymous one (its 64-character id tells the reader nothing), then `as /container/path · kept by Docker`, with `read only` before it when mounted so. In an app of more than one container, each line starts with the container that mounts it (`postgres · as /var/lib/postgresql`, the service name the Containers section shows); a folder two containers mount at the same path names both (`postgres and permissions`, then `a, b and c`). The names come from `container_details[].volume_mounts`, matched on source and destination; when any container row lacks its mounts, no line names an owner and the subtitle is the one above.
- Notes: `notes`, markup stripped. The first line shows; a tap shows all of it.
- Update card: `Update available` (blue dot), then the versions. The app's own version moving reads `6.0.4 to 6.1.0` with `Update to 6.1.0`. Only TrueNAS's package moving reads `Package 1.6.58 to 1.6.59`, a dim line `Plex itself stays at 1.37.5.`, and `Update package to 1.6.59`. Both come from `upgrade_summary`, and the app's version is `human_version` without its `_<package>` suffix (`appVersionOf`). Then `From the changelog` with the changelog stripped to plain text (four lines, then `Show more`), `<app> stops while it updates, usually under a minute.`, and the action. While the summary loads, the versions are a shimmer and the action reads `Update`: never a provisional version. When the summary fails, the card names the package versions the app row knows (`app.version` to `app.latestVersion`), `Package 1.6.58 to 1.6.59`, with `Update package to 1.6.59`, and no changelog. The action sends no version: it upgrades the app as TrueNAS offers it.
- Earlier versions: `app.rollback_versions`, the newest one, as `Go back to package 6.0.3`: TrueNAS lists rollbacks by package (see `Package` in `words.md`), and the question says so too (`Go back to package 6.0.3?`). Its subtitle reads `Now 2.4.1 · the app's data stays as it is` (the package it runs now) when the app's catalog `version` is known (the rollback list speaks in that number, not the header's `<upstream>_<catalog>`), else `The app's data stays as it is`. It asks first: `Go back to 6.0.3?`, a neutral confirmation.

## States in the catalog

- Two containers on one folder (Vaultwarden): `postgres · as /var/lib/postgresql` and `permissions · as /mnt/permission/postgres_postgres_data · read only`, both under the same host folder.
- Running: a container, a port, five folders (two long paths that differ only at the end, an anonymous Docker volume) and notes, with an earlier version (`Go back to package 1.12.3`, `Now 1.12.4 · …`).
- Running, live figures: the resource line under the state, `CPU 3% · Memory 612 MB · Network 1.2 MB/s`.
- Running, a figure missing: the resource line reads `CPU 3% · Memory — · Network —`; a figure the event lacks is a dash, never `0 B`.
- Update available, the app moves: 6.0.4 to 6.1.0 with its package (2.4.1 to 2.5.0) under the changelog, the stop sentence, and an earlier package to go back to.
- Update available, package only: `Package 1.6.58 to 1.6.59`, the line that Plex itself stays at 1.37.5, and `Update package to 1.6.59`.
- Update available, summary loading: a shimmer where the versions go, and `Update`, never a version that can still change.
- Changelog unreadable: the card keeps the update, naming the package versions the app row knows, with no text.
- Text at 200%: the running app at twice the reading size; the long folder paths wrap line by line.

## Do / don't

- Do keep a row's parts in one `MergeSemantics`, so a container, a port or a folder speaks as one sentence.
- Do show a failed changelog as the absence of text, never as an error or a zero.
- Don't show more live figures here than the resource line. Container logs open on their own page; the resource line is not a graph.
- Don't draw the resource line for a stopped app: its figures are zeros the server made up for a stopped app.
- Don't render notes or changelogs as markdown or HTML: they arrive as text and leave as text.
- Don't offer Go back on a stopped app: the middleware refuses it.
