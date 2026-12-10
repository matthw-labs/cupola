# TrueNasInterface

The page of one network interface, opened from the Network page's interface rows: its address (DHCP or the first IPv4 address), the settings TrueNAS keeps read only, and the trial a change goes through before it is kept.

Rendered from `lib/features/truenas/presentation/system/truenas_interface_page.dart` (the page, the review sheet and the other-services sheet) by `test/design_catalog/true_nas_interface_catalog_test.dart`, over the network world in `test/design_catalog/truenas_system_world.dart` (`trueNasNetworkWorld`). The rules are pure functions in `lib/features/truenas/domain/truenas_interface.dart`, tested in `test/features/truenas/truenas_interface_test.dart`. The trial is `lib/features/truenas/presentation/system/truenas_interface_trial.dart`, held by `test/features/truenas/truenas_network_checkin_test.dart`.

## The page

- **Title and sub line**: the interface's name in the page title; under it the link state and the mode, `Up · fixed address`, `Up · DHCP`, or `No address` for a fixed interface that holds no address.
- **Address**: `Get an address by DHCP` (a switch) and, when DHCP is off, `Address` as `192.168.1.20/24`: an IPv4 address and a prefix from 1 to 32. `Review changes` appears only for a valid change.
- **Other settings**: IPv6 addresses, further IPv4 addresses, MTU, VLAN, bridge members and LAG ports, read only, with one `Change in TrueNAS` link under them. An interface whose addresses TrueNAS did not send cannot be written, and says so.

## The trial, frame by frame

1. **Review** (sheet, `Try the new settings on enp3s0?`): the address struck through to the new one, the gateway and name server line on 25.10 when TrueNAS keeps some, then the blue line with its info icon, and `Try for 60 seconds` / `Keep editing`. While the review reads what TrueNAS keeps (two reads, about 3 seconds on 25.10), and while the confirmed start stages and commits, `Review changes` shows a small spinner and stays disabled, and the form fields hold still. The blue line has three forms, by what the change does to the address Cupola reaches TrueNAS at: a change to another interface, a name, or an address away from home says `Cupola reaches it at <host>, which this change does not touch` (the host stays); DHCP on the interface that carries that address says `Cupola tries <old host>, where DHCP may put it again`; a new fixed address on that interface says `Cupola reconnects at <new host>`.
2. **Trying**: neutral. The first answer has not come; the countdown is this machine's clock. The page is locked.
3. **Not reached**: amber, `Cupola can't reach TrueNAS at <host>`, the countdown from this machine's clock, nothing to press.
4. **Reached**: `Cupola reached TrueNAS at <host>`, the countdown on TrueNAS's own seconds, `Keep these settings` and `Go back now`.
5. **Returning**: `TrueNAS is going back to the old settings`, Cupola reconnects at the old address.
6. **Outcome**: `TrueNAS went back to the old settings.` in blue on the page. The form then takes the settings TrueNAS holds again (the DHCP switch and the address as they are, `Review changes` off), once, when the trial ends. When kept, the page shows the new settings, and the other-services sheet opens when a service shares the old address; the form reseeds from the kept settings as before.
7. **Unreachable after two minutes**: amber, with the sentence that says to open TrueNAS from a computer at home.

A change TrueNAS already holds (from the web UI or an earlier run) reads `TrueNAS has changes waiting`, and offers only `Change in TrueNAS`.

## Semantics

The page's rows speak one sentence each: a read-only row its label and value, an interface row its name and its state. The countdown speaks `<n> seconds left`. The review's info icon is hidden from the screen reader, and its sentence is read as one line. The page cannot be left during the trial: back is refused, with the reason.

## Do / don't

- Do move an address only through the connection editor's path (`copyWithoutUnusedCertificatesOf`, `copyWithTrustedCertificate`). The trial does, and carries the pin to the new address.
- Do take the old host from the connection's reach, never from the saved address.
- Don't poll while the page is covered: the gate stops the trial's reads, and no read runs past the probe timeout.
- Don't paint the trying or reached frames amber: amber is the fault of a host Cupola cannot reach.

## States in the catalog

- The interface page on a phone, with its address and the read-only rows.
- The review of a new address, the old address struck through, the blue line.
- The review of a change on another interface (enp2s0): the blue line says the host stays and the change does not touch it.
- Reached, with `Keep these settings` and `Go back now`, the countdown at 42 seconds.
- After `Go back now`: the old settings, the switch back as TrueNAS holds it, and the blue line.
- Not reached, amber, the countdown at 60 seconds.
- The other services sheet, every service ticked.
- Text at 200%: the address and the read-only rows wrap.
