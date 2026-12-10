# TrueNasSystem

The System tab of the TrueNAS console: every setting of the server as one line each, in the order TrueNAS's own web UI keeps them, with the machine's power at the top.

Rendered from `lib/features/truenas/presentation/system/truenas_system_hub_screen.dart` (the row) and `lib/features/truenas/presentation/system/truenas_update_page.dart` (the Update page and its restart sheet) by `test/design_catalog/true_nas_system_catalog_test.dart`, with its world in `test/design_catalog/truenas_system_world.dart`. The lines are pure functions in `lib/features/truenas/domain/truenas_system_lines.dart`, tested value by value in `test/features/truenas/domain/truenas_system_lines_test.dart`.

## Order

Three groups, each a flush section title over one outlined list of rows.

1. **This machine**: Update, Services, then Restart and Shut down as the last row (two equal outlined buttons, a caption naming the connection).
2. **Settings**, in the web UI's menu order: General, Network, Users and groups, Certificates, Email, Alert services, Time servers, Advanced.
3. **Only in TrueNAS, for now**: Directory services, Boot environments, Audit log, Shell. These open TrueNAS's web UI at that page, with an open-in-new glyph where the chevron would be.

## What each line says

- Update, one state at a time, read from `update.status` (25.10 and later), or from `update.check_available` on 25.04 when the NAS does not know `update.status`:
  - `Up to date` (green dot);
  - `25.10.1 available` (blue dot: an update is not a fault);
  - `Downloading 25.10.1 · 40%` (blue; no percent until TrueNAS reports one);
  - `Restart to finish the update` (blue: it waits on the person);
  - `Could not check for updates` (amber dot); the server's reason is on the Update page, not on the row.
  - An unknown state shows the description, never its raw code.
- Services: the running ones by name, `SMB, NFS and SSH on · 9 off`; more than three, `SMB, NFS, SSH and 2 more on · 7 off`; none, `All 12 off`.
- General: `Europe/Rome · web UI on port 443`.
- Network: `nas.local · 3 interfaces · 2 name servers`.
- Users and groups: `3 users · 2 groups of yours`; none of the operator's, `Only TrueNAS's own`.
- Certificates: `2 certificates, all valid`; expiring within 30 days, `1 of 2 expires in 21 days` (amber dot); expired, `1 of 2 has expired` (amber dot).
- Email: `Sends through smtp.example.com`, or `Not set up`.
- Alert services: `Mail on · 1 more off`, `Mail and Slack on`, `All 2 off`, `None set up`.
- Time servers: `3 servers`, `1 server`, `None set up`.
- Advanced: no read, always its description.

## Descriptions

A row shows its description while its value loads and when its read fails. A failed read never shows an error on this list; the page behind the row shows it.

Descriptions: Update `Check for a new version`, Services `Start and stop`, General `Time zone and web UI`, Network `Interfaces and name servers`, Users and groups `Who signs in`, Certificates `TLS certificates`, Email `How alerts are sent`, Alert services `Where alerts go`, Time servers `Keeping the clock right`, Advanced `Console, syslog and sign-in banner`.

## States in the catalog

- Settled, on a phone: every line answered, up to date, SMB, NFS and SSH on, two valid certificates.
- Something to see: on 25.10 with an update to 25.10.1, one certificate expiring in 21 days (amber), email not set up.
- Update page, check failed: on 25.10 the check answers ENOPKG; Status reads `Could not check for updates` (amber), Reason the server sentence with its `[ENOPKG]` prefix removed.
- Update page, downloading: on 25.10 the 25.10.1 release is at 40 percent; Status reads `Downloading 25.10.1 · 40%` (blue), with no row under it.
- Update page, available: on 25.10.6 the 25.10.7 release is offered with its notes; the card reads `25.10.7 is available`, `25.10.6 to 25.10.7`, `Release notes`, and `Download and install`.
- Update page, installing: a job the page finds on open, at 62 percent; `Installing 25.10.7 · 62%` over a determinate bar, and `Apps and shares keep running.`
- Update page, restart to finish: the install is applied; `Restart to finish the update`, `25.10.7 is installed`, `TrueNAS runs 25.10.6 until it restarts.`, `Restart now` and `Later`.
- Update page, restart to finish at 200%: the same card at twice the reading size.
- Update page, restart refused: TrueNAS answered the reboot by refusing it, so the card shows the refusal over the restart offer instead of a Restarting wait.
- Update page, restart late: past fifteen minutes without TrueNAS back, the amber line and `Check again` out of the wait.
- Restart sheet: the question before a restart, drawn whole (`Restart TrueNAS now?`, the body naming 25.10.7, `Later` and `Restart now`).
- Reads failed: every value fails, so each row shows its description.
- Text at 200%: the settled page at twice the reading size; the power buttons stack full width past 130%.
- Settled on a desktop window: the rows read in the reading well.

## Do / don't

- Do keep a row's line and its description in one `SettingsCard`, so the row speaks one sentence.
- Don't show an error or a zero for an unanswered value: it is the description, or no line at all.
- Don't add a row for a page the app does not have yet; open it in TrueNAS's web UI instead.
