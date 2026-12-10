# TrueNasSettingsForm

The settings form of the TrueNAS console: a pushed page of declared sections and fields, where edits stay local until one bottom action reviews them, and a save reads the config back before it says what TrueNAS kept.

Rendered from `lib/features/truenas/presentation/widgets/truenas_settings_form.dart`, with the field model in `lib/features/truenas/domain/truenas_settings_form.dart` and the General sections from `lib/features/truenas/presentation/system/truenas_system_config_screens.dart`, by `test/design_catalog/true_nas_settings_form_catalog_test.dart`. The page's bar is `lib/core/widgets/glass_app_bar.dart`; the review's rows and the dialogs are drawn as they are shown.

## Values

- Title and summary: the page name (`GlassAppBar.inPage`) and `TrueNAS · System` in the body. `Cancel` is the one text button in the bar.
- Sections: a `SectionHeader` over a surface card; rows inside it.
- Text: optional and clearable (a clear icon, `Clear`, sends `null`); required text cannot be emptied and says `Required` under it. A text whose server takes the empty string and refuses `null` (the network's domain and second and third name servers) clears to `''`, and reads `Not set` the same way, in the rows and in the review (`Not set` struck through, then the new value).
- Integer: digits only, in its range; outside it says `Enter a whole number from 1 to 65535`.
- Switch: the platform switch on its row.
- Text kinds set the keyboard: an address (an IP or a host name) takes the URL keyboard, an email the email keyboard, both with no autocorrect or suggestions; a message is up to five lines and keeps suggestions.
- Choice: the row's value on the right. Seven or fewer options open a menu; a longer list opens a searchable sheet, and the option the field holds carries a check. Past 130% text the value stacks under the label, whole, with the chevron beside it; below it the value wraps to a second line and is never cut. While the list is read, a spinner sits beside the value. If the read fails, the row keeps its value read-only, with `Could not read the choices from TrueNAS.` and `Retry` under it.
- Read-only: the value, and `Change in TrueNAS` (the open-in-new icon) to TrueNAS's own page. Past 130% text the label, the value and the link stack, left-aligned, so no label breaks mid-word; below it the link sits beside the value.
- Bottom action: `Review 2 changes` (`Review 1 change`), enabled only with a change and no problem; `Review changes` and dim while there is none. While a save is out it reads `Saving…` with a small spinner in its foreground, and stays off.
- Footnotes under a row: a refusal in amber, a kept value in blue (`TrueNAS kept Europe/Rome`), a problem in the dim ink.

## Review

The sheet is the app's `AppBottomSheet`, titled `Apply 2 changes?`. One row per changed field: its label, the old value struck through in the dim ink, then the new one. The consequences of the changed fields follow, one per line, each named once. When the form carries a review warning, it sits under the consequences as one line with the amber warning icon: the sentence in the meta text colour, one sentence to a screen reader. Two actions, both full width: `Apply 2 changes` (primary), with `Keep editing` under it as the quiet action.

## Review warning

Use it only for a change TrueNAS applies at once and cannot take back from the app, where a wrong value cuts the way Cupola or the apps reach the network. It is the form's, not the field's: it shows whenever the review opens, so a form with a warning says it on every review. The Network forms carry two: `This machine` (`TrueNAS applies this at once and keeps no way back.`, with a second sentence when Cupola reaches TrueNAS by the name being changed) and `The way out` (`TrueNAS applies this at once and keeps no way back. If a value is wrong, the apps lose the internet, and Cupola may lose TrueNAS away from home until it is fixed from a computer at home.`). It is amber, the fault tone, never red and never a block: `Apply 2 changes` and `Keep editing` stay as they are.

## Anatomy

- The General form: `Place and language` (Time zone, Language where the config carries it, Console keyboard) and `Web UI` (HTTPS port and HTTP port read only, Certificate, Send HTTP to HTTPS).
- The Network forms (`TrueNasNetwork` card): This machine (Name, Domain) and The way out (Gateway, IPv6 gateway, and the three name servers), each with its review warning.
- A certificate or redirect change names the restart in its review: `TrueNAS restarts its web UI. Cupola reconnects in a few seconds.`
- Advanced (`Console`, `Logging`, `Message of the day`) and Email (`Sender`, `Server`) use the form too. The syslog server has two shapes: on 25.04 one editable text field (`Syslog server`); on 25.10 a read-only `Syslog servers` row listing the hosts, each with its transport after it when it is not UDP, changed in TrueNAS. The Email password is read only: the row says `Set` or `Not set`, never the value, and it is changed only in TrueNAS. The message of the day is a message field, up to five lines tall.

## States in the catalog

- General · the form on a phone: the rows, the ports read only, the action dim.
- General · review of two changes: the zone and the certificate, with the certificate's consequences, inside the sheet frame.
- General · a refusal: the keyboard layout refused under its field in amber; the attribute no field claims in the banner.
- General · saving: while the save is out the fields, Cancel and the back route hold still, and the bottom action reads `Saving…`.
- General · the zone list did not read: the zone keeps its value on the row, read-only, with the reason and `Retry` under it.
- Text at 200%: the same page at twice the reading size; the rows wrap and the action keeps its width.

## Semantics

Each row speaks its label and its value as one sentence. The read-only link keeps its own label, `Change in TrueNAS`, and is not announced as a field. A refusal reads with its field's row. The review's buttons are ordinary buttons in the sheet's order.

## Do / don't

- Do send only the changed keys, and read the config back after a save before the page closes. A save that landed closes on its toast even when the read-back fails, and the provider it names is invalidated, so the screen below reads again.
- Do map a refusal onto its field with the matcher (`fieldErrorFor`), and say what is left in one banner. The network's attributes (`network_configuration_update.ipv4gateway`, `global_configuration_update.nameserver1`) match their bare field as they are.
- Don't use the review warning for a change that can be undone from the app, or for a line that merely informs: the consequence sentences already say what a change does.
- Don't write the ports from this form: the app talks to the NAS through them.
- Don't paint a refusal red: it is a fault, amber.
