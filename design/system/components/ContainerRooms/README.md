# ContainerRooms

The room of a container manager, one for all four: Portainer, Dockhand, Komodo and Arcane share these pages, and what differs between them stays in their clients. Three tabs (Overview, Stacks, Containers), a stack's page, a container's page and its log.

Rendered from `lib/features/containers/presentation/containers_overview_screen.dart`, `container_lists_screen.dart`, `container_stack_screen.dart`, `container_screen.dart`, `container_log_screen.dart` and `container_host_lens_button.dart`, its words from `lib/features/containers/domain/container_words.dart` and the models beside it, its writes from `lib/features/containers/presentation/container_actions.dart`, by `test/design_catalog/container_rooms_catalog_test.dart`. The scenes wear Portainer's name over a sample home of three hosts.

Dockge keeps its own room: it follows a terminal and edits the Compose file, and these four do neither here.

## Values

- **One host at a time.** A manager can look after many Docker hosts, and every figure and row in the room belongs to the one in view. The lens in the app bar names it (`nas`), and appears only from two hosts on. The room opens on the first host that answers and stays on it: a host that goes off is said to be off, and only the lens moves the room. The Stack's card counts the connection whole: over its first 12 hosts, and with one it could not read its counts are floors (`12+`).
- **The Overview** is built on [`ServiceOverview`](../ServiceOverview/README.md). **Needs you** comes first and holds the containers with something wrong, each a door to its page; with none the section is not drawn. **Stacks** previews the faults first, then what runs, then what is down. **Hosts** is a readout from two hosts on: `in view`, and *did not answer* for one the manager cannot reach.
- **Rows** are Unraid's container row: the outlined plate, a 34pt glyph plate in the state's tone at 12%, the name in `bodyMedium` at 600, one line in `bodySmall`, and one command at the row's end with a 44pt target.
- **A stack's line** names its fault by the container: `database unhealthy`, `2 faults`, then `3 of 4 up`. With nothing wrong it reads `running` and the count. A stack the manager did not create ends in `not created here`.
- **Container states** are Unraid's words and tones: `running` green, `starting` blue, `unhealthy`, `restarting`, `exited unexpectedly` and `dead` amber, `stopped`, `paused` and `created` neutral. An exit is a fault only with a code the process chose itself: 0, 137 and 143 are what a stop leaves behind.
- **A command under way takes the place of the state** (`Stopping`, in blue) and holds the button until the host has been read again. An update downloads images first, and a row still reading `running` for those minutes would be tapped twice.
- **Commands.** A stack takes Start, Stop, Restart and Update, a container Start, Stop and Restart. Start asks nothing; the others ask first, and the question names the host when there is more than one (`Stop media on nas?`), because two hosts can each have a `media`. It says what this manager does: on Portainer and Arcane a stop removes the containers and keeps the volumes, on Dockhand and Komodo it leaves them stopped. When the manager itself runs in the thing being stopped, the question says that Cupola cannot start it again.
- **A stack the manager did not create** takes only what the manager can do with it. Dockhand stops and restarts one and cannot update it; the other three take no command for the whole of it, so the page says why, and its containers still start and stop one by one.
- **The Compose file** is behind `Show`, and read only then: most visits are for the containers, and a file can hold a password. It sits in the dark plate of Dockge's log, and long lines scroll sideways, because in YAML the indentation is the meaning.
- **A container's page** goes by its name, never its id: an update recreates a container under a new id, and an open page follows it. It never follows the name to another host: when the room moves, the page says which host it was on. The log's door sits above the facts, because it answers the question the page was opened with.
- **The log** opens on its newest line and holds the last 300, drawn by [`TrueNasAppLogs`](../TrueNasAppLogs/README.md)'s rows. It does not follow; the bar has *Read the log again*. A log the manager could not read is said to have failed: Docker's own error is never drawn as a line of it.
- An open room reads its host again every 10 seconds. When the connection lens moves, the rows of the connection left behind go at once: a Stop on one of them would reach the other manager.

## Semantics

A row is one sentence with the hint of where it leads (`opens media`), and its command is a node of its own named by the verb and the thing (`Stop media`). A fault row on the Overview says that its page holds the log. The host lens is a button named *Docker host*.

## States in the catalog

Each sheet is drawn in the dark and the light room, on a phone.

- Overview: what went wrong first, the stacks, and three hosts, one of them silent.
- Stacks: running, at fault with the container named, being deployed, stopped, and one the manager did not create; the same list with a stop under way.
- Containers: in a stack or alone, a paused one with no command.
- A stack's page, the same with the Compose file shown, and one the manager did not create.
- A container's page, exited by itself, running with an update waiting, and on a host that went off while it was open; its log.
- A host that is off: the manager answered, and it says which host did not. A manager with no host yet.
- Stopping a container where there are several hosts, and the stack the manager itself runs in.
- Text at 200%: the second line wraps and the button keeps its place.

## Do / don't

- Do add a manager by writing its client and its line in `containerManagers`; a room of its own needs a reason these four do not have.
- Do say that a host did not answer, never that the manager did not, when it is the machine behind it that is off.
- Don't offer Update where the manager cannot do it: a stack Portainer follows from git updates in Portainer.
- Don't call a stopped container a fault. Somebody stopped it.
