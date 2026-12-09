@Tags(['catalog'])
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:cupola/core/widgets/app_dialog.dart';
import 'package:cupola/features/onboarding/data/onboarding_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';
import 'package:cupola/features/unraid/domain/models/unraid_models.dart';
import 'package:cupola/features/unraid/domain/unraid_view.dart';
import 'package:cupola/features/unraid/presentation/unraid_container_screen.dart';
import 'package:cupola/features/unraid/presentation/unraid_disk_screen.dart';
import 'package:cupola/features/unraid/presentation/unraid_share_screen.dart';
import 'package:cupola/features/unraid/presentation/unraid_system_screen.dart';
import 'package:cupola/features/unraid/presentation/unraid_actions.dart';
import 'package:cupola/features/unraid/presentation/unraid_screen.dart';

import '../test_helpers/fake_secure_settings_store.dart';
import 'catalog.dart';
import 'unraid_world.dart';

const _oneUnraid = SettingsModel(
  instances: [
    ServiceInstance(
      id: 'unraid',
      service: ServiceKey.unraid,
      label: '',
      url: 'http://tower.lan',
      credential: 'k',
    ),
  ],
);

late SharedPreferences _prefs;

/// An Unraid tab as the router mounts it: the page under the service's chrome
/// band, in the phone's own safe area.
Widget _tab(UnraidCatalogApi api, Widget screen) => _Isolated(
  [
    sharedPreferencesProvider.overrideWithValue(_prefs),
    secureSettingsStoreProvider.overrideWithValue(FakeSecureSettingsStore()),
    initialSettingsProvider.overrideWithValue(_oneUnraid),
    initialOnboardingCompletedProvider.overrideWithValue(true),
    initialActiveInstancesProvider.overrideWithValue(const {}),
    ...unraidCatalogOverrides(api),
  ],
  // The phone's safe area, and nothing else: the sheet's own `MediaQuery`
  // (which carries a scene's reading size) is copied, not replaced.
  Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(padding: const EdgeInsets.only(top: 47, bottom: 34)),
      child: screen,
    ),
  ),
);

/// An array mid-check: the card's running state, its speed and the errors it
/// has found so far.
Map<String, Object?> get _checking => {
  'array': {
    'state': 'STARTED',
    'capacity': {
      'kilobytes': {
        'free': '61000000000',
        'used': '115000000000',
        'total': '176000000000',
      },
    },
    'parityCheckStatus': {
      'status': 'RUNNING',
      'progress': 42,
      'errors': 2,
      'speed': '146.5',
      'date': catalogNow
          .subtract(const Duration(days: 2))
          .toUtc()
          .toIso8601String(),
      'duration': 0,
      'running': true,
      'paused': false,
      'correcting': false,
    },
    'parities': [
      {
        'name': 'parity',
        'status': 'DISK_OK',
        'temp': 34,
        'device': 'sda',
        'size': '${18 * 1024 * 1024 * 1024}',
        'numErrors': 0,
      },
    ],
    'disks': [
      {
        'name': 'disk1',
        'status': 'DISK_OK',
        'temp': 38,
        'device': 'sdb',
        'size': '${18 * 1024 * 1024 * 1024}',
        'numErrors': 0,
      },
      {
        'name': 'disk2',
        'status': 'DISK_OK',
        'temp': 41,
        'device': 'sdc',
        'size': '${18 * 1024 * 1024 * 1024}',
        'numErrors': 3,
      },
    ],
    'caches': <Object?>[],
  },
};

/// One slot flagged and over the warning threshold, with errors reported: the
/// disk page's amber card and its three sentences.
Map<String, Object?> get _flaggedSlot => {
  'array': {
    'state': 'STARTED',
    'capacity': {
      'kilobytes': {
        'free': '4000000000',
        'used': '6000000000',
        'total': '10000000000',
      },
    },
    'parities': <Object?>[],
    'disks': [
      {
        'id': 'disk:disk4',
        'name': 'disk4',
        'status': 'DISK_DSBL',
        'temp': 47,
        'device': 'sdf',
        'size': '${18 * 1024 * 1024 * 1024}',
        'fsSize': '${18 * 1024 * 1024 * 1024}',
        'fsUsed': '${12 * 1024 * 1024 * 1024}',
        'fsFree': '${6 * 1024 * 1024 * 1024}',
        'numErrors': 3,
      },
    ],
    'caches': <Object?>[],
  },
};

/// One unread warning and one archived notice: the two pills, each with a row.
Map<String, Object?> get _notified => {
  'notifications': {
    'overview': {
      'unread': {'info': 1, 'warning': 1, 'alert': 0, 'total': 2},
      'archive': {'info': 1, 'warning': 0, 'alert': 0, 'total': 1},
    },
    'unread': [
      {
        'id': 'notification:warm',
        'title': 'Cache drive warm',
        'subject': 'Cache drive is at 52 C',
        'description': 'It is above the warning threshold.',
        'importance': 'WARNING',
        'type': 'UNREAD',
        'timestamp': catalogNow
            .subtract(const Duration(hours: 3))
            .toUtc()
            .toIso8601String(),
      },
      {
        'id': 'notification:parity',
        'title': 'Parity check finished',
        'subject': 'Parity check finished',
        'description': 'No errors found.',
        'importance': 'INFO',
        'type': 'UNREAD',
        'timestamp': catalogNow
            .subtract(const Duration(days: 2))
            .toUtc()
            .toIso8601String(),
      },
    ],
    'archive': archivedNotifications,
  },
};

/// The question a container's Stop asks, opened on the scene's own navigator so
/// the sheet draws it: the same copy [unraidContainerQuestion] gives the row.
class _OpenedContainerQuestion extends StatefulWidget {
  const _OpenedContainerQuestion(this.name);

  final String name;

  @override
  State<_OpenedContainerQuestion> createState() =>
      _OpenedContainerQuestionState();
}

class _OpenedContainerQuestionState extends State<_OpenedContainerQuestion> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final question = unraidContainerQuestion(
        UnraidDockerAction.stop,
        widget.name,
      )!;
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

class _Isolated extends StatefulWidget {
  const _Isolated(this.overrides, this.child);

  final List<Override> overrides;
  final Widget child;

  @override
  State<_Isolated> createState() => _IsolatedState();
}

class _IsolatedState extends State<_Isolated> {
  late final _container = ProviderContainer(
    overrides: widget.overrides,
    retry: (_, _) => null,
  );

  @override
  void dispose() {
    _container.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      UncontrolledProviderScope(container: _container, child: widget.child);
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    _prefs = await SharedPreferences.getInstance();
  });

  catalogCard(
    'UnraidTabs',
    width: 470,
    scenes: [
      CatalogScene(
        'Array · a parity check 42% through, its speed and the 2 errors it has '
        'found so far, above the slots',
        (_) => _tab(
          UnraidCatalogApi(extra: _checking),
          const UnraidScreen.storage(),
        ),
        width: 390,
        height: 844,
      ),
      CatalogScene(
        'Storage, Shares view · the two views with Shares chosen: size, used '
        'and the comment, each row a door to its page',
        (_) => _tab(
          UnraidCatalogApi(),
          const UnraidScreen.storage(view: UnraidView.shares),
        ),
        width: 390,
        height: 844,
      ),
      CatalogScene(
        'System · the release, the services Unraid runs, and the box settings '
        'from vars: every row read only, and one door to the web UI',
        (_) => _tab(UnraidCatalogApi(), const UnraidSystemScreen()),
        width: 390,
        height: 844,
      ),
      CatalogScene(
        'A slot\'s page · a flagged drive: the errors in amber, the slot facts, '
        'then the drive\'s model, serial, SMART verdict and interface',
        (_) => _tab(
          UnraidCatalogApi(extra: _flaggedSlot),
          const UnraidDiskScreen(diskId: 'disk:disk4'),
        ),
        width: 390,
        height: 844,
      ),
      CatalogScene(
        'A container\'s page · its update waiting, the one verb it offers, the '
        'image, the space it takes and the two ports it publishes',
        (_) => _tab(
          UnraidCatalogApi(),
          UnraidContainerScreen(
            containerId:
                'c0ffee:${'radarr'.hashCode.toUnsigned(32).toRadixString(16)}',
          ),
        ),
        width: 390,
        height: 844,
      ),
      CatalogScene(
        'A share\'s page · capacity, cache use and how Unraid fills it: '
        'allocator, split level, floor, the disks it uses and its comment',
        (_) => _tab(
          UnraidCatalogApi(),
          const UnraidShareScreen(shareId: 'share:media'),
        ),
        width: 390,
        height: 844,
      ),
      CatalogScene(
        'Docker · a running container can be stopped, a stopped one started, '
        'and the image with an update waiting wears the Update badge',
        (_) => _tab(UnraidCatalogApi(), const UnraidScreen.docker()),
        width: 390,
        height: 844,
      ),
      CatalogScene(
        'VMs · running, paused and stopped: each row offers what its state '
        'allows through one menu',
        (_) => _tab(UnraidCatalogApi(), const UnraidScreen.vms()),
        width: 390,
        height: 844,
      ),
      CatalogScene(
        'Notifications · Unread and Archived, with Archive all at the row\'s '
        'end; an archived row offers nothing',
        (_) => _tab(
          UnraidCatalogApi(extra: _notified),
          const UnraidScreen.notifications(),
        ),
        width: 390,
        height: 844,
      ),
      CatalogScene(
        'Notifications, Archived chosen · the other document, read only when '
        'its pill is',
        (_) => _tab(
          UnraidCatalogApi(extra: _notified),
          const UnraidScreen.notifications(),
        ),
        width: 390,
        height: 844,
        act: (tester, scene) async {
          await tester.tap(
            find.descendant(
              of: scene,
              matching: find.textContaining('Archived'),
            ),
          );
          await tester.pumpAndSettle();
        },
      ),
      CatalogScene(
        'Stopping Plex · the question the row asks, the same one TrueNAS asks '
        'of an app',
        (_) => ClipRect(
          child: Navigator(
            onGenerateRoute: (_) => PageRouteBuilder<void>(
              pageBuilder: (_, _, _) => const _OpenedContainerQuestion('plex'),
            ),
          ),
        ),
        width: 390,
        height: 340,
      ),
      CatalogScene(
        'Text at 200% · Array: the parity card\'s two controls stack, and the '
        'slot clauses wrap under their name',
        (_) => _tab(
          UnraidCatalogApi(extra: _checking),
          const UnraidScreen.storage(),
        ),
        width: 390,
        height: 844,
        textScale: catalogTextScale,
      ),
    ],
  );
}
