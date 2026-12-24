import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

import 'package:cupola/core/capability/audience.dart';
import 'package:cupola/core/capability/capability_scope.dart';
import 'package:cupola/core/widgets/app_dialog.dart';
import 'package:cupola/core/widgets/floating_bottom_nav_bar.dart';
import 'package:cupola/core/widgets/service_overview.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/services/presentation/service_home_screen.dart';
import 'package:cupola/features/services/presentation/service_tab_scaffold.dart';
import 'package:cupola/features/settings/domain/nav_tab.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/domain/truenas_view.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_section_scaffold.dart';

import '../test_helpers/capability_overrides.dart';
import '../test_helpers/settings_scope.dart';

/// The id the first TrueNAS connection takes in `settingsScopeOverrides`.
/// The capability grant is keyed by it.
const trueNasConnectionId = 'truenas';

/// The small server the TrueNAS section cards draw: two pools, one sound and
/// one degraded, the three share services, two SMB shares, an NFS export, a
/// user and a group.
///
/// It is the capability screens' world reduced to what the sheets read: every
/// method a section asks for while it draws, and nothing a write would reach.
const trueNasWorld = <String, Object?>{
  'system.version': 'TrueNAS-SCALE-25.04.1',
  'system.info': {'hostname': 'nas', 'version': '25.04.1'},
  'pool.query': [
    {
      'id': 1,
      'name': 'tank',
      'status': 'ONLINE',
      'healthy': true,
      'size': 47960000000000,
      'allocated': 34300000000000,
      'free': 12400000000000,
    },
    {
      'id': 2,
      'name': 'backup',
      'status': 'DEGRADED',
      'healthy': false,
      'size': 15990000000000,
      'allocated': 6400000000000,
      'free': 9590000000000,
    },
  ],
  'sharing.smb.query': [
    {'id': 1, 'name': 'media', 'path': '/mnt/tank/media', 'enabled': true},
    {'id': 2, 'name': 'backups', 'path': '/mnt/tank/backups', 'enabled': false},
  ],
  'sharing.nfs.query': [
    {'id': 3, 'path': '/mnt/tank/export', 'enabled': true},
  ],
  'iscsi.target.query': [
    {'id': 4, 'name': 'lun0'},
  ],
  'service.query': [
    {'id': 1, 'service': 'cifs', 'state': 'RUNNING', 'enable': true},
    {'id': 2, 'service': 'nfs', 'state': 'RUNNING', 'enable': true},
    {'id': 3, 'service': 'iscsitarget', 'state': 'STOPPED', 'enable': false},
  ],
  'user.query': [
    {
      'id': 5,
      'uid': 1000,
      'username': 'matt',
      'full_name': 'Matt',
      'builtin': false,
      'smb': true,
    },
  ],
  'virt.global.config': {'pool': 'tank', 'state': 'INITIALIZED'},
  'virt.instance.query': [
    {'id': 'web', 'name': 'web', 'type': 'VM', 'status': 'RUNNING'},
    {'id': 'win11', 'name': 'win11', 'type': 'VM', 'status': 'STOPPED'},
  ],
  'group.query': [
    {
      'id': 7,
      'gid': 1000,
      'group': 'media',
      'builtin': false,
      'users': ['matt'],
    },
  ],
  // ── Dataset detail page (lot B3c): tank/media ──────────────────────────
  'pool.dataset.query': [
    {
      'id': 'tank/media',
      'name': 'tank/media',
      'pool': 'tank',
      'type': 'FILESYSTEM',
      'mountpoint': '/mnt/tank/media',
      'encrypted': false,
      'used': {
        'value': '1.80 TiB',
        'rawvalue': '1979120929075',
        'parsed': 1979120929075,
      },
      'available': {
        'value': '4.10 TiB',
        'rawvalue': '4508876713984',
        'parsed': 4508876713984,
      },
      'quota': {'value': '0 B', 'rawvalue': '0', 'parsed': 0},
      'compression': {'value': 'LZ4'},
      'compressratio': {'value': '1.02x'},
      'recordsize': {'value': '128K'},
      'deduplication': {'value': 'OFF'},
      'comments': {'value': ''},
      'children': [],
    },
  ],
  'pool.dataset.attachments': [
    {
      'type': 'SMB Share',
      'service': 'cifs',
      'attachments': ['media'],
    },
    {
      'type': 'Apps',
      'service': null,
      'attachments': ['jellyfin', 'radarr'],
    },
  ],
  'filesystem.stat': {
    'realpath': '/mnt/tank/media',
    'type': 'DIRECTORY',
    'mode': 16888,
    'uid': 568,
    'gid': 568,
    'acl': false,
    'user': 'apps',
    'group': 'apps',
  },
  'zfs.snapshot.query': <Object>[],
  // ── end of the dataset detail block ───────────────────────────────────
};

/// Answers every read from [trueNasWorld]; nothing is written while a sheet
/// is drawn.
class TrueNasCatalogBackend extends TrueNasWsClient {
  TrueNasCatalogBackend()
    : super(baseUrl: 'https://nas.catalog', apiKey: 'catalog');

  @override
  Future<dynamic> call(
    String method, [
    List<dynamic> params = const [],
    Duration? timeout,
  ]) async => trueNasWorld[method];

  @override
  Future<dynamic> callJob(
    String method, [
    List<dynamic> params = const [],
    TrueNasJobProgress? onProgress,
    Duration timeout = const Duration(minutes: 5),
    Duration pollInterval = const Duration(seconds: 1),
  ]) async => trueNasWorld[method];

  /// No socket in the catalog: a scene that wants live figures overrides the
  /// provider that reads them. Any other subscription fails at once, rather
  /// than dialling the catalog's placeholder address.
  @override
  Stream<Map<String, dynamic>> subscribe(String event, [Object? arg]) =>
      Stream.error(const TrueNasException('The catalog has no live events'));
}

/// A server whose dataset holds snapshots. The list answers the names-only
/// read ([listed]); one snapshot's used space and creation answer the id read
/// ([details], keyed by the snapshot's id). The two are told apart by the filter
/// shape, not by the method alone: both calls are `zfs.snapshot.query`.
class TrueNasSnapshotCatalogBackend extends TrueNasCatalogBackend {
  TrueNasSnapshotCatalogBackend({required this.listed, required this.details});

  /// The rows of the names-only list, in the order the server gives them.
  final List<Map<String, Object?>> listed;

  /// One read's row per snapshot id.
  final Map<String, Map<String, Object?>> details;

  @override
  Future<dynamic> call(
    String method, [
    List<dynamic> params = const [],
    Duration? timeout,
  ]) async {
    if (!method.endsWith('.snapshot.query')) {
      return super.call(method, params, timeout);
    }
    final filter = params.isEmpty ? const [] : params.first as List;
    final byId =
        filter.isNotEmpty &&
        filter.first is List &&
        (filter.first as List).first == 'id';
    if (byId) {
      final id = (filter.first as List)[2] as String;
      final row = details[id];
      return row == null ? <Object>[] : <Object>[row];
    }
    return listed;
  }
}

/// The overrides a TrueNAS section card needs: a configured connection, the
/// backend above, and a key that may write, so a New FAB draws enabled.
Future<List<Override>> trueNasCatalogOverrides() async => [
  ...await settingsScopeOverrides(configured: const [ServiceKey.truenas]),
  truenasClientProvider.overrideWithValue(TrueNasCatalogBackend()),
  capabilityOverride({trueNasConnectionId: const CapabilityGrant.readWrite()}),
];

/// A phone's insets, so a page sits where it does on the device: under the
/// status bar, over the home indicator the floating bar carries.
Widget trueNasPhone(Widget child) => Builder(
  builder: (context) => MediaQuery(
    data: MediaQuery.of(
      context,
    ).copyWith(padding: const EdgeInsets.only(top: 47, bottom: 34)),
    child: child,
  ),
);

/// The shell around a pushed TrueNAS section: the page over the floating bar,
/// which is the body's bottom padding and the reason the section's New FAB
/// has to clear it.
///
/// The page sits one route deep, as it does in the app, so its glass app bar
/// draws the back control; the blank root is never seen.
Widget trueNasShell(Widget page) => Scaffold(
  backgroundColor: Colors.transparent,
  extendBody: true,
  body: Navigator(
    onGenerateRoute: (_) => throw StateError('the section is not named'),
    onGenerateInitialRoutes: (_, _) => [
      PageRouteBuilder<void>(
        transitionDuration: Duration.zero,
        pageBuilder: (_, _, _) => const SizedBox.expand(),
      ),
      PageRouteBuilder<void>(
        transitionDuration: Duration.zero,
        pageBuilder: (_, _, _) => page,
      ),
    ],
  ),
  bottomNavigationBar: FloatingBottomNavBar(
    selectedIndex: NavTab.barFor(Audience.operator).indexOf(NavTab.home),
    onDestinationSelected: (_) {},
    destinations: [
      for (final tab in NavTab.barFor(Audience.operator))
        FloatingNavDestination(
          icon: tab.icon,
          selectedIcon: tab.selectedIcon,
          railIcon: tab.railIcon,
          label: tab.label,
        ),
    ],
  ),
);

/// A list tab of TrueNAS on a wide window, as the router mounts it: the page
/// under the service's bar and its views bar, with the rows in the reading
/// well (`ServiceTabScaffold` provides the well to the page's scroll view).
Widget trueNasWindowTab(ServiceTab tab, TrueNasView view, Widget screen) =>
    ServiceHomeScreen(
      service: ServiceKey.truenas,
      child: ServiceTabScaffold(
        service: ServiceKey.truenas,
        tab: tab,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: TrueNasTabHost(
            tab: tab,
            view: view,
            topPadding: ServiceOverviewPage.hostedTopPadding,
            child: screen,
          ),
        ),
      ),
    );

/// Answers the methods [world] names, and the rest from [trueNasWorld]: one
/// scene's own server, for the pages whose state the shared world does not
/// hold (a scrub, a disk's errors).
class TrueNasSceneCatalogBackend extends TrueNasCatalogBackend {
  TrueNasSceneCatalogBackend(this.world);

  final Map<String, Object?> world;

  @override
  Future<dynamic> call(
    String method, [
    List<dynamic> params = const [],
    Duration? timeout,
  ]) async => world.containsKey(method) ? world[method] : trueNasWorld[method];
}

/// The overrides every scene of a disk or pool card shares: a configured NAS
/// and a key that may write. A scene adds its own server with
/// [trueNasSceneWorld].
Future<List<Override>> trueNasSceneBase() async => [
  ...await settingsScopeOverrides(configured: const [ServiceKey.truenas]),
  capabilityOverride({trueNasConnectionId: const CapabilityGrant.readWrite()}),
];

/// One scene's own server, drawn in place of the shared world.
List<Override> trueNasSceneWorld(Map<String, Object?> world) => [
  truenasClientProvider.overrideWithValue(TrueNasSceneCatalogBackend(world)),
];

/// A question opened in the scene, the way the page does when its control is
/// tapped: over a navigator of the scene's own, so the dialog is drawn in the
/// sheet.
Widget trueNasQuestion(
  ({String title, String message, String confirmLabel}) question,
) => ClipRect(
  child: Navigator(
    onGenerateRoute: (_) => PageRouteBuilder<void>(
      pageBuilder: (_, _, _) => _OpenedQuestion(question),
    ),
  ),
);

class _OpenedQuestion extends StatefulWidget {
  const _OpenedQuestion(this.question);

  final ({String title, String message, String confirmLabel}) question;

  @override
  State<_OpenedQuestion> createState() => _OpenedQuestionState();
}

class _OpenedQuestionState extends State<_OpenedQuestion> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showAppConfirmDialog(
        context: context,
        useRootNavigator: false,
        title: widget.question.title,
        message: widget.question.message,
        confirmLabel: widget.question.confirmLabel,
      );
    });
  }

  @override
  Widget build(BuildContext context) =>
      ColoredBox(color: Theme.of(context).colorScheme.surface);
}
