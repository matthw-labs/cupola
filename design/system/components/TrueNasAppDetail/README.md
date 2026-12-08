# TrueNasAppDetail

The app page of the TrueNAS console: one installed app, its state and what it is made of (containers, ports, folders), its notes, and the two things it can do to its version (an update, going back).

Rendered from `lib/features/truenas/presentation/apps/truenas_app_detail_screen.dart` by `test/design_catalog/true_nas_app_detail_catalog_test.dart`, with its world in `test/design_catalog/truenas_apps_world.dart`. The parsing is pure, in `lib/features/truenas/domain/models/app.dart` (workloads) and `lib/features/truenas/domain/app_plain_text.dart` (notes and changelog), tested in `test/features/truenas/domain/`.

## Order

Each section appears only when it has something to show.

1. **Header**: the icon, the app's name, then its state line: the word with its tone dot, the version, and `up to date` when no update waits.
2. **Actions**: Start or Stop (Stop asks first), `Open <app>` when the app has one web page, and a `More` menu holding Delete app.
3. **Update card**, when an update waits (see below).
4. **Earlier versions**, when the app can go back and is not stopped.
5. **Containers**, **Ports**, **Folders**, **Notes**, each a flush title over one outlined card.

Several web pages (portals) replace the single `Open` button with a **Portals** list.

## What each section reads

- Containers: `active_workloads.container_details`. The service name, the state word with its dot (`Running`, `Starting`, `Created`, `Stopped`, `Crashed` in amber), and the image in the mono face.
- Ports: `active_workloads.used_ports`, one row per host port: `8096` host port, an arrow, then `8096 · TCP` container side. A published port with no host binding has no row.
- Folders: `active_workloads.volumes`. The host path in the mono face, then `as /container/path`, `read only` when mounted so. A volume TrueNAS manages (under `/mnt/.ix-apps/app_mounts`) reads `App data`, `as /config · kept by TrueNAS`.
- Notes: `notes`, markup stripped. The first line shows; a tap shows all of it.
- Update card: `Update available` (blue dot), `6.0.4 to 6.1.0`, `From the changelog` with `upgrade_summary`'s changelog stripped to plain text (four lines, then `Show more`), `<app> stops while it updates, usually under a minute.`, and `Update to 6.1.0`. When the changelog read fails, the card keeps the versions it knows and no text.
- Earlier versions: `app.rollback_versions`, the newest one, as `Go back to 6.0.3` with `The app's data stays as it is`. It asks first: `Go back to 6.0.3?`, a neutral confirmation.

## States in the catalog

- Running: a container, a port, two folders and notes.
- Update available: 6.0.4 to 6.1.0 with the changelog, the stop sentence, and an earlier version to go back to.
- Changelog unreadable: the card keeps the update and its versions, with no text.
- Text at 200%: the running app at twice the reading size.

## Do / don't

- Do keep a row's parts in one `MergeSemantics`, so a container, a port or a folder speaks as one sentence.
- Do show a failed changelog as the absence of text, never as an error or a zero.
- Don't show live CPU, memory, network or container logs here: the WebSocket client has no event subscriptions yet, so those rows are a later lot, not a placeholder.
- Don't render notes or changelogs as markdown or HTML: they arrive as text and leave as text.
- Don't offer Go back on a stopped app: the middleware refuses it.
