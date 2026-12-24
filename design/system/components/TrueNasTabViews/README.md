# TrueNasTabViews

The views bar a TrueNAS tab root draws above its page: Storage's Pools, Datasets and Shares, and Apps' Apps, Containers and VMs, with the one in view selected.

Rendered from `lib/features/truenas/presentation/widgets/truenas_section_scaffold.dart` (the `TrueNasTabHost` and the hosted layout of `TrueNasSectionScaffold`, which draws `PageTabs` over `TrueNasView.of(tab)`), with the real `TrueNasStorageScreen`, `TrueNasVirtScreen` and `TrueNasDatasetDetailScreen` under it, by `test/design_catalog/true_nas_tab_views_catalog_test.dart`. The bar's own widget is `lib/core/widgets/page_tabs.dart`.

## Values

- The views bar is `PageTabs`, the same pill row the other tabbed pages use: the selected view is the filled pill, the others quiet.
- Its labels come from `TrueNasView.label`: Pools, Datasets, Shares; Apps, Containers, VMs.
- It sits under the bands the tab bar floats above the page, at the page's horizontal padding, and above the version banner.

## Where it departs from the board

Nothing departs now. The Apps page used to draw its own `Containers | VMs` pills under the views bar; under the tab root it draws none, and the views bar is the one switch. Unhosted, the page keeps its pills, and nothing routes there.

## States in the catalog

Drawn in the dark and the light room, on a phone.

- Storage, view Pools: the bar with Pools selected, then the pools.
- Apps, view VMs: the bar with VMs selected, then the virtual machines.
- Apps, view Apps: the bar with Apps selected, the page's Update all action beside it, then the apps with updates.
- A page pushed over the tabs (no views bar), scrolled: the dataset `tank/media` drawn under the bar with its heading scrolled away. The name is said once, small, in the bar; the heading is not drawn. Unhosted, the page's name is the first thing in its scroll (`TrueNasSectionScaffold` puts the heading in a `NestedScrollView`).
- Apps, stopping Plex: the question an app's Stop asks before it runs (`appActionQuestion` in `lib/features/truenas/presentation/apps/truenas_app_actions.dart`, the same copy the list and the detail draw). Cancel is the safe default; nothing stops until `Stop app` is pressed. Opened in the scene's own navigator, so the sheet draws it.
- Apps, deleting Plex: the same function's other question. It says what goes (the app and its Docker volumes) and what stays (the folders it uses on the pools).

On a wide window the rows read in the 720 reading well, not across the page; the catalog draws it at 1280 wide and at a tablet's 1180.
