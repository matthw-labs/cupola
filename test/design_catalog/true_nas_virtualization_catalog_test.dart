@Tags(['catalog'])
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/capability/capability_scope.dart';
import 'package:cupola/core/widgets/service_overview.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/domain/truenas_view.dart';
import 'package:cupola/features/truenas/presentation/virt/truenas_virt_detail_screen.dart';
import 'package:cupola/features/truenas/presentation/virt/truenas_virt_screen.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_section_scaffold.dart';

import '../test_helpers/tooltip_finders.dart';
import 'catalog.dart';
import 'truenas_virt_world.dart';
import 'truenas_world.dart';

/// The VMs or the Containers view, under the Apps tab as the router mounts it.
Widget _view(TrueNasView view) => trueNasPhone(
  Scaffold(
    backgroundColor: Colors.transparent,
    body: TrueNasTabHost(
      tab: ServiceTab.apps,
      view: view,
      topPadding: ServiceOverviewPage.hostedTopPadding,
      child: TrueNasVirtScreen(
        type: view == TrueNasView.vms ? 'VM' : 'CONTAINER',
      ),
    ),
  ),
);

Widget _page(String id, String type) =>
    trueNasPhone(trueNasShell(TrueNasVirtDetailScreen(id: id, type: type)));

void main() {
  catalogCard(
    'TrueNasVirtualization',
    width: 1328,
    overrides: virtSceneBase,
    scenes: [
      CatalogScene(
        'VMs on 25.10, classic ones only · HAOS runs, win11 is off, and Incus '
        'has no pool, which is no concern of theirs',
        (_) => _view(TrueNasView.vms),
        id: 'vms-classic',
        width: 390,
        height: 600,
        overrides: virtSceneWorld(classicVmsWorld()),
      ),
      CatalogScene(
        'VMs on 25.10, both kinds · one list, and the one Incus runs says so',
        (_) => _view(TrueNasView.vms),
        id: 'vms-mixed',
        width: 390,
        height: 600,
        overrides: virtSceneWorld(mixedVmsWorld()),
      ),
      CatalogScene(
        'VMs on 25.04.0, Incus only · as it always was, New VM included',
        (_) => _view(TrueNasView.vms),
        id: 'vms-incus',
        width: 390,
        height: 600,
        overrides: virtSceneWorld(incusWorld()),
      ),
      CatalogScene(
        'VMs, a start under way · the blue dot, the word, and the wait in '
        'place of the button',
        (_) => _view(TrueNasView.vms),
        id: 'vms-starting',
        width: 390,
        height: 600,
        overrides: virtSceneWorld({
          ...classicVmsWorld(),
          'vm.start': Completer<Object?>(),
        }),
        act: (tester, scene) async {
          final start = find.descendant(
            of: scene,
            matching: find.byUiTooltip('Start win11'),
          );
          if (start.evaluate().isEmpty) return;
          await tester.tap(start);
          await tester.pump();
        },
      ),
      CatalogScene(
        'VMs, one kind unread · the Incus one stays, and a line says some are '
        'missing',
        (_) => _view(TrueNasView.vms),
        id: 'vms-partial',
        width: 390,
        height: 600,
        overrides: virtSceneWorld({
          ...mixedVmsWorld(),
          'vm.query': const TrueNasRpcException('Internal error'),
        }),
      ),
      CatalogScene(
        'VMs, a key that can only read · the banner, and the commands dimmed',
        (_) => _view(TrueNasView.vms),
        id: 'vms-read-only',
        width: 390,
        height: 600,
        overrides: virtSceneWorld(
          classicVmsWorld(),
          grant: const CapabilityGrant.readOnly(),
        ),
      ),
      CatalogScene(
        'VMs on 25.10, none yet · where one is made, and no New VM, which '
        'TrueNAS would refuse',
        (_) => _view(TrueNasView.vms),
        id: 'vms-none',
        width: 390,
        height: 600,
        overrides: virtSceneWorld({
          ...classicVmsWorld(),
          'virt.global.config': const {'pool': 'tank', 'state': 'INITIALIZED'},
          'vm.query': <Object>[],
        }),
      ),
      CatalogScene(
        'A classic VM · CPUs, memory and what of it is in use, disks, other '
        'devices',
        (_) => _page('vm.1', 'VM'),
        id: 'vm-page',
        width: 390,
        height: 844,
        overrides: virtSceneWorld(classicVmsWorld()),
      ),
      CatalogScene(
        'Containers on 27 · listed from container.*, with no experimental '
        'note',
        (_) => _view(TrueNasView.containers),
        id: 'containers-27',
        width: 390,
        height: 600,
        overrides: virtSceneWorld(world27()),
      ),
      CatalogScene(
        'Containers on 25.10 · Incus, as it always was',
        (_) => _view(TrueNasView.containers),
        id: 'containers-incus',
        width: 390,
        height: 600,
        overrides: virtSceneWorld(mixedVmsWorld()),
      ),
      CatalogScene(
        'A container of 27 · its memory limit, its devices, and Delete',
        (_) => _page('container.1', 'CONTAINER'),
        id: 'container-page-27',
        width: 390,
        height: 844,
        overrides: virtSceneWorld(world27()),
      ),
      CatalogScene(
        'Text at 200% · a classic VM at twice the reading size',
        (_) => _page('vm.1', 'VM'),
        id: 'vm-page-200',
        width: 390,
        height: 1200,
        textScale: 2,
        overrides: virtSceneWorld(classicVmsWorld()),
      ),
      CatalogScene(
        'VMs, both kinds, on a desktop window · the rows in the 720 well',
        (_) => trueNasWindowTab(
          ServiceTab.apps,
          TrueNasView.vms,
          const TrueNasVirtScreen(type: 'VM'),
        ),
        id: 'vms-desktop',
        width: 1280,
        height: 700,
        platform: CatalogPlatform.desktop,
        overrides: virtSceneWorld(mixedVmsWorld()),
      ),
    ],
  );
}
