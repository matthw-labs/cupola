# NpmAdvancedConfig

The editor of a proxy host's custom Nginx block, and what became of a save. Nginx Proxy Manager writes the text as it is and answers yes even to a block nginx then refuses, which takes the hostname down, so the page says how it ended only after it has read the host again.

Rendered from `lib/features/npm/presentation/npm_advanced_config_screen.dart` (`NpmAdvancedConfigScreen`), its verdict from `lib/features/npm/domain/npm_save_verdict.dart`, by `test/design_catalog/npm_advanced_config_catalog_test.dart`.

## Anatomy

- The page's title, the capability banner when the account may not write, then a list on `AppSpacing.gutter`: the host and how many lines its block has, the text in the mono face, and the line that says nothing here checks the syntax.
- Under them `Revert to the block I opened`, the only undo there is, and `Save changes…`, which asks for the domain typed back.

## What a save says

| The host read again | Toast | On the page |
|---|---|---|
| nginx loaded the block | `Saved · nginx reloaded` | nothing |
| nginx refused it | `Saved, and nginx refused it` | an amber slab: the hostname is not served, then nginx's own line exactly as it came, when it gave one |
| the host is off | `Saved. nginx reads it once the host is enabled.` | nothing: what NPM holds of nginx is from the last time it was on |
| it could not be read | `Saved. Could not check whether nginx took it.` | nothing |

A save that failed is the app's one failure toast.

## Semantics

The slab is one node: that nginx refused the block, that the domain is not being served, then nginx's line.

## States in the catalog

Each sheet is drawn in the dark and the light room, on a phone.

- Saved and loaded; saved and refused, with nginx's line; saved with the host not read again; saved on a host that is off.
- Text at 200%: a refusal, and the buttons under it.

## Do / don't

- Do print nginx's line as it is: it names the directive and the line number.
- Don't say `nginx reloaded` on the answer to the save alone.
- Don't draw the refusal in red. NPM answered.
