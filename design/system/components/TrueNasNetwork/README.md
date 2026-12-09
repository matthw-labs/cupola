# TrueNasNetwork

The Network page of the TrueNAS System tab: the machine's name and domain, the way out of the network (gateways and name servers), and the interfaces, with the sentence that says which of them Cupola reaches TrueNAS through.

Rendered from `lib/features/truenas/presentation/system/truenas_system_config_screens.dart` (the page) and `lib/features/truenas/presentation/system/truenas_network_forms.dart` (the two forms it opens) by `test/design_catalog/true_nas_network_catalog_test.dart`, with its world in `test/design_catalog/truenas_system_world.dart` (`trueNasNetworkWorld`). The sentences are pure functions in `lib/features/truenas/domain/truenas_network.dart`, tested in `test/features/truenas/domain/truenas_network_test.dart`.

## Order

Three groups, each a flush section title over one outlined card of rows.

1. **This machine**: `Name` and `Domain`, mono, each opens the This machine form.
2. **The way out**: `Gateway`, `Name servers` (the non-empty servers, one per line), and `IPv6 gateway` only when TrueNAS holds one. Each opens The way out form.
3. **Interfaces**, with the count beside the title. One row per interface: its name in mono; under it its addresses and `fixed address` or `DHCP`; at the end its link state, `Up` (green dot) or `No link`, and a chevron. A tap opens the interface's page (`TrueNasInterface`), which edits its address under the trial.

Under the interfaces, in the dim meta voice, only when it holds: `Cupola reaches TrueNAS at 192.168.1.10, through enp3s0.` The address is the one the connection reaches TrueNAS at now (`connectionReachProvider`), and the sentence shows only when one interface carries it as an address.

## Values

- A figure TrueNAS did not send reads the em dash, never `0` and never an empty line. An interface with no address holds none, which is a fact, not an unknown: a DHCP one reads `DHCP` alone, any other `No address`.
- An interface whose DHCP flag the server did not send carries no mode word.
- The page's rows are gated on `network.configuration.update` (the `networkConfig` area, `NETWORK_GENERAL_WRITE`). Without it a row dims and says why; a tap raises the blocked toast and opens no form.

## The forms

- **This machine**: `Name` (required) and `Domain` (cleared sends `''`). Its review carries the warning: `TrueNAS applies this at once and keeps no way back.` When Cupola reaches TrueNAS by a name that is the current name, a second sentence follows: `Cupola reaches TrueNAS by this name, and will not find it under a new one until you change its address in Settings.`
- **The way out**: `Gateway`, `IPv6 gateway` and `Name server 1` to `3`, each of which may be left empty (cleared sends `''`: a NAS on DHCP holds none of them). Its review carries the amber warning: `TrueNAS applies this at once and keeps no way back. If a value is wrong, the apps lose the internet, and Cupola may lose TrueNAS away from home until it is fixed from a computer at home.`

## States in the catalog

- The page on a phone: the three groups, the sentence under the interfaces.
- Text at 200%: the same page at twice the reading size; the addresses wrap and stay whole.
- The way out, the gateway changed, the review open: the old value struck through, the amber warning under it.
- This machine, reached by its name, the name changed, the review open: both warning sentences, the amber icon beside them.

## Semantics

Each row speaks one sentence: its label and its value (`Name, nas`), with `button` and the blocked hint when it dims. Each interface speaks its name, its addresses and mode, and its link state as one sentence. The review's warning reads as one sentence; its icon is hidden from the screen reader.

## Do / don't

- Do take the address from the connection's reach (`connectionReachProvider`), never from the saved address.
- Do send only the changed keys, and clear an optional network text as `''`, which TrueNAS takes; `null` is refused.
- Don't put an interface's edit controls here: they belong to its page (`TrueNasInterface`), where a change is tried before it is kept.
- Don't paint the warning red: it is a fault, amber.
