# TrueNasVirtualization

The VMs and the Containers views of TrueNAS's Apps tab, and the page of one of them.

Rendered from `lib/features/truenas/presentation/virt/truenas_virt_screen.dart` and `lib/features/truenas/presentation/virt/truenas_virt_detail_screen.dart` by `test/design_catalog/true_nas_virtualization_catalog_test.dart`. The models are in `lib/features/truenas/domain/models/virt_instance.dart`, the calls in `lib/features/truenas/data/virt_api.dart`.

## Where the rows come from

TrueNAS has three subsystems for this, and a release has one or two of them. The app asks, and a method the release lacks means that kind is not there: never a failure, and never a word on the page.

| Release | VMs | Containers |
| --- | --- | --- |
| 25.04.0, 25.04.1 | Incus (`virt.instance.*`) | Incus |
| 25.04.2 to 25.10 | classic (`vm.*`), and any Incus one made before | Incus |
| 27 | classic | `container.*` |

## Values

- **Row**: a dot, the name, `Autostart` when it is on, then `4 vCPU · 4.0 GB`. The dot is green for running, neutral for not, blue while a command is under way. A state the dot cannot say is written first: `Frozen`, `Unknown`, `Starting`.
- **Both kinds of VM on one page**: one list, the classic ones first, and an Incus one ends its line with `Incus`. With one kind there is nothing to tell apart, so nothing is said.
- **Commands**: the play glyph on one that is off, a menu with Stop and Restart on one that runs. A frozen classic VM has `Resume`; a frozen container of 27 has none, because TrueNAS has no method for it.
- **The wait**: outside Incus a stop lasts until the guest is down, up to five minutes. The row and the page both say `Stopping` and draw the wait where the button was, so there is no second Stop to press.
- **The outcome**: what happened, not what was asked: `Stopped HAOS`, or `Could not stop HAOS` with `It was asked to shut down and is still running.` When TrueNAS cannot read the state after it, that is not a stop either: `It was asked to shut down, and TrueNAS cannot tell whether it did.`
- **Restart** asks first, and outside Incus the question adds `If it does not shut down in time, it is turned off.`, which is what TrueNAS does.
- **New** is drawn only where TrueNAS takes it: a container for as long as there is Incus, a VM before 25.04.2. Elsewhere an empty view says `New ones are made in the TrueNAS web UI.`
- **Delete** is on the page of an Incus instance and of a 27 container, never of a classic VM. It is never forced.
- **Not set up** (no Incus storage pool) is said only where Incus is what would hold the rows.
- **The experimental note** is over Incus containers alone. TrueNAS supports them fully from 27.

## A page

- A classic VM: `Status`, `Type`, `vCPUs`, `CPU layout` (`1 socket · 2 cores · 2 threads`, left out for a single CPU), `Memory`, `Memory held` while it runs, `Autostart`; then `Disks`, by their dataset's name, and `Other devices`.
- `Memory held` is what the VM takes from the NAS, all of `Memory` unless it may give some back. It is not what the guest uses inside, which TrueNAS does not report. An em dash when the figure did not come.
- A container of 27: `Memory limit` (`None` without one) in place of the CPUs and the memory, then `Devices`.

## Semantics

A row is one button that speaks its name and its line. The command beside it is a target of its own, named with the instance (`Start win11`), and dims with its reason on a key that may not write: `VM_WRITE`, `CONTAINER_WRITE` and `VIRT_INSTANCE_WRITE` are three roles, and the banner is drawn for the kinds the page shows.

## States in the catalog

Drawn in the dark and the light room, on a phone and, for the mixed list, on a desktop window.

- VMs on 25.10: classic only, both kinds, one kind unread, none yet, a key that can only read, a start under way.
- VMs on 25.04.0: Incus only.
- Containers on 25.10 and on 27.
- The page of a classic VM, and of a 27 container.
- Text at 200%: the page of a classic VM at twice the reading size.
