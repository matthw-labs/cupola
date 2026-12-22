/// The household's Docker hosts, as the four container managers' fakes list
/// them (`fakes/container_fakes.dart`): one description, four dialects.
library;

import 'package:cupola/demo/world/world.dart';

/// How a container of the world stands.
enum WorldContainerState {
  up,

  /// Up, with a healthcheck that passes, or fails.
  healthy,
  unhealthy,

  /// Exits by itself and is started again.
  restarting,

  /// Exited by itself, with 1.
  crashed,

  /// Stopped by somebody, with 143.
  stopped;

  bool get isUp => index <= restarting.index;
}

/// One container, and what Docker would say of it.
class WorldDockerContainer {
  const WorldDockerContainer(
    this.name,
    this.image, {
    this.service,
    this.ports = const {},
    this.state = WorldContainerState.up,
    this.age = '3 days',
    this.update = false,
    this.log = const [],
  });

  final String name;
  final String image;

  /// Its service in the Compose file, null for one started on its own.
  final String? service;

  /// Host port to container port.
  final Map<int, int> ports;

  final WorldContainerState state;

  /// As Docker words it: `3 days`, `12 seconds`.
  final String age;

  /// Whether a newer image is out.
  final bool update;

  final List<String> log;

  /// Docker's 64 hex digits, from the name, so the same container has the same
  /// id whoever lists it.
  String get id {
    final hex = [
      for (final unit in name.codeUnits) unit.toRadixString(16).padLeft(2, '0'),
    ].join();
    return (hex * 64).substring(0, 64);
  }
}

/// A Compose project on a host.
class WorldDockerStack {
  const WorldDockerStack(this.name, this.containers, {this.managed = true});

  final String name;
  final List<WorldDockerContainer> containers;

  /// Whether the manager created it, or only finds it running.
  final bool managed;

  String get compose => [
    'services:',
    for (final container in containers) ...[
      '  ${container.service}:',
      '    image: ${container.image}',
      if (container.ports.isNotEmpty) '    ports:',
      for (final port in container.ports.entries)
        '      - "${port.key}:${port.value}"',
      '    restart: unless-stopped',
    ],
  ].join('\n');
}

/// A machine with Docker on it.
class WorldDockerHost {
  const WorldDockerHost(this.name, this.stacks, {this.alone = const []});

  final String name;
  final List<WorldDockerStack> stacks;

  /// The containers in no stack.
  final List<WorldDockerContainer> alone;
}

/// What each manager looks after. Four managers on four sets of machines, so a
/// demo with all of them does not show one list four times.
List<WorldDockerHost> worldDockerHosts(String connectionId) =>
    switch (connectionId) {
      WorldIds.portainer => const [_nas, _tower],
      WorldIds.dockhand => const [_pi],
      WorldIds.komodo => const [_vps],
      WorldIds.arcane => const [_mini],
      _ => const [],
    };

const _nas = WorldDockerHost(
  'nas',
  [
    WorldDockerStack('media', [
      WorldDockerContainer(
        'media-jellyfin-1',
        'jellyfin/jellyfin:latest',
        service: 'jellyfin',
        ports: {8096: 8096},
        state: WorldContainerState.healthy,
      ),
      WorldDockerContainer(
        'media-prowlarr-1',
        'lscr.io/linuxserver/prowlarr:latest',
        service: 'prowlarr',
        ports: {9696: 9696},
      ),
      WorldDockerContainer(
        'media-qbittorrent-1',
        'lscr.io/linuxserver/qbittorrent:latest',
        service: 'qbittorrent',
        ports: {8080: 8080, 6881: 6881},
      ),
      WorldDockerContainer(
        'media-radarr-1',
        'lscr.io/linuxserver/radarr:latest',
        service: 'radarr',
        ports: {7878: 7878},
      ),
      WorldDockerContainer(
        'media-sonarr-1',
        'lscr.io/linuxserver/sonarr:latest',
        service: 'sonarr',
        ports: {8989: 8989},
      ),
    ]),
    WorldDockerStack('immich', [
      WorldDockerContainer(
        'immich-database-1',
        'ghcr.io/immich-app/postgres:14',
        service: 'database',
        state: WorldContainerState.healthy,
      ),
      WorldDockerContainer(
        'immich-machine-learning-1',
        'ghcr.io/immich-app/immich-machine-learning:release',
        service: 'machine-learning',
        state: WorldContainerState.restarting,
        age: '12 seconds',
        log: [
          'INFO     Starting gunicorn 23.0.0',
          'INFO     Loading visual model',
          'ERROR    Could not load model: no space left on device',
          'INFO     Shutting down: Master',
        ],
      ),
      WorldDockerContainer(
        'immich-redis-1',
        'valkey/valkey:8-bookworm',
        service: 'redis',
        state: WorldContainerState.healthy,
      ),
      WorldDockerContainer(
        'immich-server-1',
        'ghcr.io/immich-app/immich-server:release',
        service: 'server',
        ports: {2283: 2283},
        state: WorldContainerState.healthy,
      ),
    ]),
    WorldDockerStack('paperless', [
      WorldDockerContainer(
        'paperless-broker-1',
        'redis:8',
        service: 'broker',
        state: WorldContainerState.stopped,
        age: '2 weeks',
      ),
      WorldDockerContainer(
        'paperless-webserver-1',
        'ghcr.io/paperless-ngx/paperless-ngx:latest',
        service: 'webserver',
        ports: {8010: 8000},
        state: WorldContainerState.stopped,
        age: '2 weeks',
      ),
    ]),
    // Made with `docker compose` on the machine itself, as Portainer is.
    WorldDockerStack('portainer', [
      WorldDockerContainer(
        'portainer',
        'portainer/portainer-ce:lts',
        service: 'portainer',
        ports: {9443: 9443},
        age: '5 weeks',
      ),
    ], managed: false),
  ],
  alone: [
    WorldDockerContainer(
      'homepage',
      'ghcr.io/gethomepage/homepage:latest',
      ports: {3005: 3000},
      state: WorldContainerState.healthy,
      age: '8 days',
    ),
  ],
);

const _tower = WorldDockerHost('tower', [
  WorldDockerStack('monitoring', [
    WorldDockerContainer(
      'monitoring-grafana-1',
      'grafana/grafana:latest',
      service: 'grafana',
      ports: {3001: 3000},
    ),
    WorldDockerContainer(
      'monitoring-prometheus-1',
      'prom/prometheus:latest',
      service: 'prometheus',
      ports: {9090: 9090},
    ),
  ]),
]);

const _pi = WorldDockerHost('pi', [
  WorldDockerStack('home', [
    WorldDockerContainer(
      'home-homeassistant-1',
      'ghcr.io/home-assistant/home-assistant:stable',
      service: 'homeassistant',
      ports: {8123: 8123},
      update: true,
    ),
    WorldDockerContainer(
      'home-mosquitto-1',
      'eclipse-mosquitto:2',
      service: 'mosquitto',
      ports: {1883: 1883},
    ),
    WorldDockerContainer(
      'home-zigbee2mqtt-1',
      'koenkk/zigbee2mqtt:latest',
      service: 'zigbee2mqtt',
      ports: {8081: 8080},
    ),
  ]),
  WorldDockerStack('dns', [
    WorldDockerContainer(
      'dns-pihole-1',
      'pihole/pihole:latest',
      service: 'pihole',
      ports: {53: 53, 8053: 80},
      state: WorldContainerState.healthy,
    ),
    WorldDockerContainer(
      'dns-unbound-1',
      'mvance/unbound:latest',
      service: 'unbound',
      state: WorldContainerState.healthy,
    ),
  ]),
  WorldDockerStack('dockhand', [
    WorldDockerContainer(
      'dockhand',
      'fnsys/dockhand:latest',
      service: 'dockhand',
      ports: {3000: 3000},
      state: WorldContainerState.healthy,
      age: '9 days',
    ),
  ], managed: false),
]);

const _vps = WorldDockerHost('vps', [
  WorldDockerStack('blog', [
    WorldDockerContainer(
      'blog-ghost',
      'ghost:6-alpine',
      service: 'ghost',
      ports: {2368: 2368},
      update: true,
    ),
    WorldDockerContainer('blog-mysql', 'mysql:8.0', service: 'mysql'),
  ]),
  WorldDockerStack('vaultwarden', [
    WorldDockerContainer(
      'vaultwarden',
      'vaultwarden/server:latest',
      service: 'vaultwarden',
      ports: {8222: 80},
      state: WorldContainerState.healthy,
    ),
  ]),
]);

const _mini = WorldDockerHost('mini', [
  WorldDockerStack('books', [
    WorldDockerContainer(
      'books-audiobookshelf-1',
      'ghcr.io/advplyr/audiobookshelf:latest',
      service: 'audiobookshelf',
      ports: {13378: 80},
    ),
    WorldDockerContainer(
      'books-kavita-1',
      'jvmilazz0/kavita:latest',
      service: 'kavita',
      ports: {5000: 5000},
      state: WorldContainerState.healthy,
    ),
  ]),
  WorldDockerStack('gitea', [
    WorldDockerContainer(
      'gitea-server-1',
      'gitea/gitea:latest',
      service: 'server',
      ports: {3010: 3000, 2222: 22},
      update: true,
    ),
  ]),
]);
