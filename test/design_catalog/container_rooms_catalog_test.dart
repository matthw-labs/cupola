@Tags(['catalog'])
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:cupola/core/utils/log_line.dart';
import 'package:cupola/core/widgets/app_dialog.dart';
import 'package:cupola/features/containers/data/container_manager_client.dart';
import 'package:cupola/features/containers/domain/container_words.dart';
import 'package:cupola/features/containers/domain/models/container_host.dart';
import 'package:cupola/features/containers/domain/models/managed_container.dart';
import 'package:cupola/features/containers/domain/models/managed_stack.dart';
import 'package:cupola/features/containers/presentation/container_lists_screen.dart';
import 'package:cupola/features/containers/presentation/container_log_screen.dart';
import 'package:cupola/features/containers/presentation/container_screen.dart';
import 'package:cupola/features/containers/presentation/container_stack_screen.dart';
import 'package:cupola/features/containers/presentation/containers_overview_screen.dart';
import 'package:cupola/features/containers/presentation/containers_provider.dart';
import 'package:cupola/features/onboarding/data/onboarding_provider.dart';
import 'package:cupola/features/services/domain/service_summary.dart';
import 'package:cupola/features/services/presentation/services_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';

import '../test_helpers/fake_secure_settings_store.dart';
import 'catalog.dart';

late SharedPreferences _prefs;

const _nas = ContainerHost(id: '1', name: 'nas', answering: true);
const _tower = ContainerHost(id: '2', name: 'tower', answering: true);
const _attic = ContainerHost(id: '3', name: 'attic-pi', answering: false);

ManagedContainer _container(
  String project,
  String service,
  String image, {
  String status = 'Up 3 days',
  String? health,
  List<ContainerPort> ports = const [],
  bool update = false,
  bool manager = false,
}) => ManagedContainer.fromDocker(
  id: '$project-$service',
  name: '$project-$service-1',
  state: status.startsWith('Up') ? 'running' : 'exited',
  status: status,
  health: health,
  image: image,
  project: project,
  composeService: service,
  ports: ports,
  updateAvailable: update,
  isManagerItself: manager,
);

ContainerPort _port(int host, int inside) =>
    ContainerPort(hostPort: host, containerPort: inside, protocol: 'TCP');

const _every = {
  StackVerb.start,
  StackVerb.stop,
  StackVerb.restart,
  StackVerb.update,
};

final _household = ContainerSnapshot.of(
  const [
    ReportedStack(id: '1', name: 'media', verbs: _every),
    ReportedStack(id: '2', name: 'immich', verbs: _every),
    ReportedStack(id: '3', name: 'paperless', verbs: _every),
    ReportedStack(
      id: '4',
      name: 'monitoring',
      verbs: _every,
      condition: StackCondition.deploying,
    ),
    ReportedStack(id: '5', name: 'gitea', verbs: _every),
  ],
  [
    _container(
      'media',
      'jellyfin',
      'jellyfin/jellyfin:latest',
      status: 'Up 3 days (healthy)',
      ports: [_port(8096, 8096)],
    ),
    _container(
      'media',
      'radarr',
      'lscr.io/linuxserver/radarr:latest',
      ports: [_port(7878, 7878)],
      update: true,
    ),
    _container(
      'media',
      'sonarr',
      'lscr.io/linuxserver/sonarr:latest',
      ports: [_port(8989, 8989)],
    ),
    _container(
      'immich',
      'server',
      'ghcr.io/immich-app/immich-server:release',
      status: 'Up 3 days (healthy)',
      ports: [_port(2283, 2283)],
    ),
    _container(
      'immich',
      'machine-learning',
      'ghcr.io/immich-app/immich-machine-learning:release',
      status: 'Exited (1) 12 minutes ago',
    ),
    _container(
      'immich',
      'database',
      'ghcr.io/immich-app/postgres:14',
      status: 'Up 3 days (unhealthy)',
    ),
    _container(
      'paperless',
      'webserver',
      'ghcr.io/paperless-ngx/paperless-ngx:latest',
      status: 'Exited (143) 2 weeks ago',
    ),
    _container('monitoring', 'grafana', 'grafana/grafana:latest'),
    _container('gitea', 'server', 'gitea/gitea:latest'),
    _container(
      'portainer',
      'portainer',
      'portainer/portainer-ce:lts',
      status: 'Up 5 weeks',
      ports: [_port(9443, 9443)],
      manager: true,
    ),
    ManagedContainer.fromDocker(
      id: 'homepage',
      name: 'homepage',
      state: 'running',
      status: 'Up 8 days (Paused)',
      image: 'ghcr.io/gethomepage/homepage:latest',
    ),
  ],
);

const _compose = '''
services:
  server:
    image: ghcr.io/immich-app/immich-server:release
    ports:
      - "2283:2283"
    depends_on:
      - database
  machine-learning:
    image: ghcr.io/immich-app/immich-machine-learning:release
  database:
    image: ghcr.io/immich-app/postgres:14
''';

List<LogLine> get _log => [
  for (final (index, text) in const [
    '[INFO] Starting gunicorn 23.0.0',
    '[INFO] Listening at: http://[::]:3003 (8)',
    '[INFO] Loading visual model \'ViT-B-32__openai\' to memory',
    '[WARNING] Could not load model, downloading it again',
    '[ERROR] No space left on device: \'/cache/clip/visual/model.onnx\'',
    '[INFO] Shutting down: Master',
  ].indexed)
    LogLine(
      timestamp: catalogNow.subtract(
        Duration(minutes: 14, seconds: -4 * index),
      ),
      text: text,
    ),
];

/// A room as the router mounts it, over one read of a manager.
Widget _room(
  Widget screen, {
  ServiceKey service = ServiceKey.portainer,
  ContainerSnapshot? snapshot,
  List<ContainerHost> hosts = const [_nas],
  Object? failure,
  Object? laterFailure,
  Map<String, String> commands = const {},
}) {
  final settings = SettingsModel(
    instances: [
      ServiceInstance(
        id: service.name,
        service: service,
        label: '',
        url: 'http://nas.lan',
        username: 'K_key',
        credential: 'secret',
      ),
    ],
  );
  var reads = 0;
  return _Isolated(
    [
      sharedPreferencesProvider.overrideWithValue(_prefs),
      secureSettingsStoreProvider.overrideWithValue(FakeSecureSettingsStore()),
      initialSettingsProvider.overrideWithValue(settings),
      initialOnboardingCompletedProvider.overrideWithValue(true),
      initialActiveInstancesProvider.overrideWithValue(const {}),
      serviceSummaryProvider(service).overrideWith(
        (ref) async => ServiceSummary(
          service: service,
          status: ServiceSummaryStatus.online,
          host: 'nas.lan',
          version: '2.45.6',
        ),
      ),
      containerHostsProvider(service).overrideWith((ref) async => hosts),
      containerReadingProvider(service).overrideWith((ref) async {
        if (failure != null) throw failure;
        if (laterFailure != null && reads++ > 0) throw laterFailure;
        return ContainerReading(
          hosts: hosts,
          host: hosts.firstOrNull,
          snapshot:
              snapshot ??
              (hosts.isEmpty
                  ? const ContainerSnapshot(stacks: [], containers: [])
                  : _household),
        );
      }),
      containerCommandsProvider(
        service,
      ).overrideWith(() => _Commands(service, commands)),
      containerLogProvider.overrideWith((ref, key) async => _log),
      containerComposeProvider.overrideWith((ref, key) async => _compose),
    ],
    Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(padding: const EdgeInsets.only(top: 47, bottom: 34)),
        child: screen,
      ),
    ),
  );
}

class _Commands extends ContainerCommands {
  _Commands(super.service, this.underway);

  final Map<String, String> underway;

  @override
  Map<String, String> build() => underway;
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

/// A confirmation, opened on the scene's own navigator so the sheet draws it.
class _Question extends StatefulWidget {
  const _Question(this.question);

  final CommandConfirmation question;

  @override
  State<_Question> createState() => _QuestionState();
}

class _QuestionState extends State<_Question> {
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

Widget _asked(CommandConfirmation question) => ClipRect(
  child: Navigator(
    onGenerateRoute: (_) =>
        PageRouteBuilder<void>(pageBuilder: (_, _, _) => _Question(question)),
  ),
);

const _service = ServiceKey.portainer;

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    _prefs = await SharedPreferences.getInstance();
  });

  catalogCard(
    'ContainerRooms',
    width: 470,
    scenes: [
      CatalogScene(
        'Overview · what went wrong first, each fault a door to its container, '
        'then the stacks and the three hosts, one of them silent',
        (_) => _room(
          const ContainersOverviewScreen(service: _service, topPadding: 0),
          hosts: const [_nas, _tower, _attic],
        ),
        width: 390,
        height: 1180,
      ),
      CatalogScene(
        'Stacks · running, at fault with the container named, being deployed, '
        'stopped, and one the manager did not create',
        (_) => _room(const ContainerStacksScreen(service: _service)),
        width: 390,
        height: 844,
      ),
      CatalogScene(
        'Stacks · a stop under way takes the place of the state and holds the '
        'button',
        (_) => _room(
          const ContainerStacksScreen(service: _service),
          commands: {
            containerCommandKey(
              ServiceInstance.primaryIdFor(_service),
              '1',
              '1',
            ): 'Stopping',
          },
        ),
        width: 390,
        height: 640,
      ),
      CatalogScene(
        'Containers · one row each, in a stack or alone: a paused one offers '
        'no command',
        (_) => _room(const ContainersScreen(service: _service)),
        width: 390,
        height: 1010,
      ),
      CatalogScene(
        'A stack\'s page · its commands, its containers, and the compose file '
        'behind Show',
        (_) =>
            _room(const ContainerStackScreen(service: _service, stackId: '2')),
        width: 390,
        height: 844,
      ),
      CatalogScene(
        'A stack\'s page, the compose file shown · read only when asked for, '
        'long lines scroll sideways',
        (_) =>
            _room(const ContainerStackScreen(service: _service, stackId: '5')),
        width: 390,
        height: 844,
        act: (tester, scene) async {
          await tester.tap(
            find.descendant(of: scene, matching: find.text('Show')),
          );
          await tester.pumpAndSettle();
        },
      ),
      CatalogScene(
        'A stack the manager did not create · no command for the whole of it, '
        'and why',
        (_) => _room(
          const ContainerStackScreen(
            service: _service,
            stackId: 'compose:portainer',
          ),
        ),
        width: 390,
        height: 600,
      ),
      CatalogScene(
        'A container\'s page, exited by itself · Start, the log above the '
        'facts, no ports while it is down',
        (_) => _room(
          const ManagedContainerScreen(
            service: _service,
            containerName: 'immich-machine-learning-1',
          ),
        ),
        width: 390,
        height: 844,
      ),
      CatalogScene(
        'A container\'s page, running · Stop and Restart, an update waiting, '
        'its port',
        (_) => _room(
          const ManagedContainerScreen(
            service: _service,
            containerName: 'media-radarr-1',
          ),
          hosts: const [_nas, _tower],
        ),
        width: 390,
        height: 844,
      ),
      CatalogScene(
        'The log · opened on its newest line, a warning and an error in amber',
        (_) => _room(
          ContainerLogScreen(
            service: _service,
            containerName: 'immich-machine-learning-1',
            now: catalogNow,
          ),
        ),
        width: 390,
        height: 600,
      ),
      CatalogScene(
        'A host that is off · the manager answered, and it says which host did '
        'not',
        (_) => _room(
          const ContainerStacksScreen(service: _service),
          hosts: const [_attic],
          failure: const ContainerHostUnanswered(_service, 'attic-pi'),
        ),
        width: 390,
        height: 600,
      ),
      CatalogScene(
        'A manager with no host yet',
        (_) =>
            _room(const ContainersScreen(service: _service), hosts: const []),
        width: 390,
        height: 600,
      ),
      CatalogScene(
        'Stopping the stack Portainer runs in · what the stop does, and that '
        'nothing here can undo it',
        (_) => _asked(
          stackConfirmation(
            _service,
            _household.stack('compose:portainer')!,
            StackVerb.stop,
          )!,
        ),
        width: 390,
        height: 380,
      ),
      CatalogScene(
        'Text at 200% · Stacks: the second line wraps and the button keeps its '
        'place',
        (_) => _room(const ContainerStacksScreen(service: _service)),
        width: 390,
        height: 1180,
        textScale: catalogTextScale,
      ),
      CatalogScene(
        'A container\'s page whose host went off · it stays on that host, says '
        'which one, and keeps what it last read',
        (_) => _room(
          const ManagedContainerScreen(
            service: _service,
            containerName: 'media-radarr-1',
          ),
          hosts: const [_nas, _tower],
          laterFailure: const ContainerHostUnanswered(_service, 'nas'),
        ),
        width: 390,
        height: 844,
        // The next read of an open page.
        act: (tester, scene) async {
          final page = find.descendant(
            of: scene,
            matching: find.byType(ManagedContainerScreen),
          );
          ProviderScope.containerOf(
            tester.element(page),
          ).invalidate(containerReadingProvider(_service));
          await tester.pump();
        },
      ),
      CatalogScene(
        'Stopping a container on one of several hosts · the question names the '
        'host, because another may have a container of the same name',
        (_) => _asked(
          containerConfirmation(
            _service,
            _household.container('media-radarr-1')!,
            ContainerVerb.stop,
            host: 'nas',
          )!,
        ),
        width: 390,
        height: 320,
      ),
    ],
  );
}
