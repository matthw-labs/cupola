# WhatsNew

The release's notes in a bottom sheet: the title `What's new in <release>`, one line per change, and one button, Done. The Home offers it once per release, on its first frame (an upgrade with no record yet shows it once; a fresh install records the build silently); Settings › About opens it on demand.

Rendered from `lib/features/settings/presentation/widgets/whats_new_sheet.dart` (`WhatsNewBody`, the sheet's content) and `lib/features/settings/domain/whats_new.dart` (`whatsNewLines`, the notes as lines) by `test/design_catalog/whats_new_catalog_test.dart`. The lines are the store's own `fastlane/metadata/android/en-US/changelogs/<kAppBuild>.txt`, read as the app reads them.

## Anatomy

- The app's `AppBottomSheet`, with the title and the `icon` (`Icons.auto_awesome_rounded`, a mark that is not a warning), body padding as a sheet has it.
- One row per line: a dot in `onSurfaceVariant`, centred on the first line. The line is `MediaQuery.textScalerOf` of `textTheme.bodyMedium`'s font size × its height, so it scales with the reading size; the dot is about 0.3 of the scaled font, never under 5pt. Then the words in `bodyMedium` and `onSurface`. Words wrap under the text, not under the dot.
- `AppSpacing.md` above one `FilledButton`, *Done*, which closes the sheet.

## The consumer provides

The lines (`List<String>`, non-empty: a build without notes shows no sheet). `showWhatsNewSheet(context, lines)` is the one way to open it.

## Semantics

The title is the sheet's heading. Each line is read as its own sentence; the dot is decorative. *Done* is the only control.

## States in the catalog

- The sheet at 390pt with this build's notes, in both themes.
- At 200% text size, the lines wrap and *Done* stays whole.

## What not to do

- Do not show it over another sheet or dialog. The Home waits until it is the route on top (`WhatsNewOnHome`).
