# ProxmoxRooms

The room of a Proxmox VE: a node or a whole cluster behind one address. Six tabs (Overview, Guests, Storage, Backups, Tasks, System), the page of a guest, a node, a storage and a task, the pages of the administration, and two consoles. Everything the API gives to a token can be done here, so the two locks in front of it are part of the room.

Rendered from `lib/features/proxmox/presentation/` (`rooms/` for the tabs, `pages/` for what they open, `console/` for the consoles, `pve_form_page.dart` and `pve_collection_page.dart` for the administration, `pve_allowance_page.dart` for the locks), its words from `lib/features/proxmox/domain/pve_words.dart`, `pve_task_words.dart` and `specs/`, by `test/design_catalog/proxmox_rooms_catalog_test.dart`. The scenes read the demo world's cluster of two nodes.

## Values

- **Two locks.** Proxmox's is the token: its privileges are read back from the server and always have the last word. Cupola's is *What Cupola may do*, one of three levels per connection: `Look only`, where every new connection starts, `Everyday commands` (start and stop guests, take snapshots, run backups, stop tasks) and `Full control`. The level is held by the client, so a page that forgot to ask is refused too. It lives on this device: a backup of the settings, a paired phone and an invitation do not carry it, and a new token starts from `Look only`.
- **A control behind a closed lock is dimmed and still takes the tap.** The tap says which of the two holds it, and its button opens the page where that changes. Nothing is hidden: a room that changes shape with the token would not say what is missing.
- **The Overview** is built on [`ServiceOverview`](../ServiceOverview/README.md). **Needs you** comes first: a cluster without quorum, a node out of reach (the one red), a guest high availability gave up on, a storage out of reach or almost full, and the last backup of a guest when it failed. Each opens the page that explains it. A guest somebody stopped is not there.
- **A guest** is a VM or a container, in one list and in one word when both are meant. Its row is the container's row of [`ContainerRooms`](../ContainerRooms/README.md): the plate in the state's tone, the name, `VM 100 · pve · 3% CPU · 2.4 of 4.0 GB`, one command with a 44pt target. A template has no command, because it cannot start. The node is named only where there are several.
- **States.** `Running` green; `Stopped`, `Frozen` and `Hibernated` neutral, since somebody asked for each; a lock left behind by something that broke off, amber. `Frozen` is what Proxmox calls paused.
- **Tasks.** `In progress` blue, `Succeeded` green, `Warnings` and `Failed` amber, `Stopped` neutral. A write that Proxmox carries out in a task is followed to its end before Cupola says that it went through: the server answers yes to a task that then fails.
- **Forms** show a setting by its name and keep Proxmox's own key under it where the two differ. Only what changed is sent. Before that, a sheet lists each change with the old value struck and the new beside it, and says what it does beyond the setting (`It starts by itself the next time.`). Its button counts them: `Apply 2 changes`.
- **What only root can do** is drawn all the same, dimmed or on a page of its own, with the command to run in the node's shell. Proxmox gives these to no token, so a control for them would only fail.
- **A question before anything that is lost.** Stopping and resetting a guest ask. Deleting a guest or a storage's contents, rolling back to a snapshot, initializing a disk and anything that can cut the way back to a node (its network, its power) take the name typed. A backup that also deletes older ones says so and needs `Full control`.
- **A backup is named by what it says of itself**: the first line of its notes, or `VM 102` when it has none, never the guest that has that number now, since Proxmox gives the number of a deleted guest to the next one. Notes that are not that guest's name keep the number on the line. Its page says both, `Made of` and `VM 102 now`, and `Restore over docker` says first that the notes name another guest, or that without notes Cupola cannot tell (`domain/pve_backup_origin.dart`).
- **A command inside a VM** (and one for the QEMU monitor) offers `Retry` only when it certainly did not run. Sent and not answered, it reads `The command may have run`; taken on and then lost sight of, `The command started`, with its process. Both amber, neither offered again (`data/pve_command_fate.dart`).
- **Consoles.** A container and a node open on text, a VM on its screen. Both need `Full control`. They are drawn in the dark on either theme, stay out of the system's picture of the app, and end with the page: nothing of them is kept. The row of keys holds what a phone's keyboard does not have, and a held `Ctrl` or `Alt` goes with the next key.
- An open room reads again every 10 seconds, an open guest every 5 and a running task every 2.

## Semantics

A row is one sentence with the hint of where it leads, and its command is a node of its own named by the verb and the guest (`Shut down home-assistant`). A dimmed control is read as a button, not as a disabled one, because it answers. A usage bar is one node with its figure in words. A text console reads back what is on its screen; the screen of a VM is a picture and says so.

## States in the catalog

Each sheet is drawn in the dark and the light room, on a phone.

- Overview, Guests, Backups, Tasks and System, with a failed backup.
- A VM with every command, and the same while Cupola only looks.
- Hardware, and the sheet of what is about to change.
- What Cupola may do, at `Everyday commands`.
- A replication that failed, with its log one line away.
- A storage whose number 102 was used again, the page of such a backup, and the question before it is restored, with other notes and with none.
- A command nobody answered for, and one that started and was lost sight of.
- A node; a container's console; a VM's screen.
- Text at 200%: a guest's line wraps and its command keeps its place.

## Do / don't

- Do add a setting by adding its field to the form in `specs/`: the page, the review and the check of its values come from there.
- Do name the privilege a control needs beside its route, so that the lock can say what is missing.
- Don't send a new kind of write without asking which level it belongs to. A route that nobody listed needs `Full control`.
- Don't say `done` on the answer of the server alone where a task follows.
- Don't name a backup after the guest that has its number now.
- Don't put a token, a ticket or a console's text in a log, an error or a report.
- Don't draw Proxmox's logo. The room wears Cupola's own glyph.
