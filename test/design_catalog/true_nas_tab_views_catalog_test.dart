@Tags(['catalog'])
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/widgets/app_dialog.dart';
import 'package:cupola/core/widgets/service_overview.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/truenas/domain/truenas_view.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_app_actions.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_apps_providers.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_apps_screen.dart';
import 'package:cupola/features/truenas/presentation/datasets/truenas_dataset_detail_screen.dart';
import 'package:cupola/features/truenas/presentation/storage/truenas_storage_screen.dart';
import 'package:cupola/features/truenas/presentation/virt/truenas_virt_screen.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_section_scaffold.dart';

import 'catalog.dart';
import 'truenas_apps_world.dart';
import 'truenas_world.dart';

/// A tab root as the router mounts it: the real page under [TrueNasTabHost],
/// which draws the views bar of [tab] with [view] selected above the page.
Widget _tabRoot(ServiceTab tab, TrueNasView view, Widget screen) => Scaffold(
  backgroundColor: Colors.transparent,
  body: TrueNasTabHost(
    tab: tab,
    view: view,
    topPadding: ServiceOverviewPage.hostedTopPadding,
    child: screen,
  ),
);

/// Opens an app action's question in the scene, the way the list does when
/// its Stop is tapped: the same copy from [appActionQuestion], on the scene's
/// own navigator so the dialog is drawn in the sheet.
class _OpenedAppQuestion extends StatefulWidget {
  const _OpenedAppQuestion(this.action, this.title);

  final AppAction action;
  final String title;

  @override
  State<_OpenedAppQuestion> createState() => _OpenedAppQuestionState();
}

class _OpenedAppQuestionState extends State<_OpenedAppQuestion> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final question = appActionQuestion(widget.action, widget.title)!;
      showAppConfirmDialog(
        context: context,
        useRootNavigator: false,
        title: question.title,
        message: question.message,
        confirmLabel: question.confirmLabel,
      );
    });
  }

  @override
  Widget build(BuildContext context) =>
      ColoredBox(color: Theme.of(context).colorScheme.surface);
}

void main() {
  catalogCard(
    'TrueNasTabViews',
    width: 1328,
    overrides: trueNasCatalogOverrides,
    scenes: [
      CatalogScene(
        'Storage root, view Pools · the views bar with Pools selected, then the '
        'pools',
        (_) => trueNasPhone(
          _tabRoot(
            ServiceTab.storage,
            TrueNasView.pools,
            const TrueNasStorageScreen(),
          ),
        ),
        width: 390,
        height: 844,
      ),
      CatalogScene(
        'Apps root, view VMs · the views bar with VMs selected, then the '
        'virtual machines',
        (_) => trueNasPhone(
          _tabRoot(
            ServiceTab.apps,
            TrueNasView.vms,
            const TrueNasVirtScreen(type: 'VM'),
          ),
        ),
        width: 390,
        height: 844,
      ),
      CatalogScene(
        'Apps root, view Apps · the views bar with Apps selected, the '
        'Update all action beside it, then the apps with updates',
        (_) => trueNasPhone(
          _tabRoot(
            ServiceTab.apps,
            TrueNasView.apps,
            const TrueNasAppsScreen(),
          ),
        ),
        width: 390,
        height: 844,
        id: 'apps-hosted-update-all',
        overrides: [
          truenasAppsProvider.overrideWith(
            (ref) async => [radarrApp, plexApp, jellyfinApp],
          ),
        ],
      ),
      // A page pushed over the tabs has no views bar: its name is in the page,
      // and once the list has scrolled the bar says it, small, once.
      CatalogScene(
        'Dataset pushed and scrolled · the heading has gone under the bar, and '
        'the bar names the page once',
        (_) => trueNasPhone(
          trueNasShell(
            const TrueNasDatasetDetailScreen(datasetId: 'tank/media'),
          ),
        ),
        width: 390,
        height: 844,
        act: (tester, scene) async {
          await tester.drag(
            find.descendant(of: scene, matching: find.byType(CustomScrollView)),
            const Offset(0, -400),
          );
          await tester.pumpAndSettle();
        },
      ),
      CatalogScene(
        'Text at 200% · Storage, view Pools: the views bar keeps its four '
        'labels whole at twice the reading size, laid two by two',
        (_) => trueNasPhone(
          _tabRoot(
            ServiceTab.storage,
            TrueNasView.pools,
            const TrueNasStorageScreen(),
          ),
        ),
        width: 390,
        height: 844,
        textScale: catalogTextScale,
      ),
      CatalogScene(
        'Apps, stopping Plex · the question names it, and Cancel is the safe '
        'default: nothing stops until Stop app is pressed',
        (_) => ClipRect(
          child: Navigator(
            onGenerateRoute: (_) => PageRouteBuilder<void>(
              pageBuilder: (_, _, _) =>
                  const _OpenedAppQuestion(AppAction.stop, 'Plex'),
            ),
          ),
        ),
        width: 390,
        height: 360,
      ),
      // The rows read in the 720 reading well on a wide window, and stand at
      // the gutter on a tablet's (`ServiceTabWell`), not across the page.
      CatalogScene(
        'Apps root, view VMs on a desktop window: the rows read in the 720 well',
        (_) => trueNasWindowTab(
          ServiceTab.apps,
          TrueNasView.vms,
          const TrueNasVirtScreen(type: 'VM'),
        ),
        width: 1280,
        height: 900,
        platform: CatalogPlatform.desktop,
        id: 'vms-desktop-1280',
      ),
      CatalogScene(
        'Apps root, view VMs on a tablet window: the rows read in the 720 well',
        (_) => trueNasWindowTab(
          ServiceTab.apps,
          TrueNasView.vms,
          const TrueNasVirtScreen(type: 'VM'),
        ),
        width: 1180,
        height: 900,
        id: 'vms-tablet-1180',
      ),
    ],
  );
}
