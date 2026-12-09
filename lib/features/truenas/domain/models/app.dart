import 'package:cupola/core/utils/dynamic_map_utils.dart';

/// An installed application from `app.query`.
class TrueNasApp {
  final String name;
  final String title;
  final String state; // RUNNING | STOPPED | DEPLOYING | CRASHED | STOPPING
  final String? humanVersion;

  /// Whether the app was installed from a compose file rather than a catalog
  /// (`custom_app`). TrueNAS gives every such app the same generic catalog
  /// title, so its title is its [name] instead.
  final bool isCustom;

  /// The catalog's own version of the app (`version`, e.g. `1.6.58`): the
  /// number rollbacks are listed by. The header shows [humanVersion], which
  /// joins the upstream version and this one. Null when the server did not say.
  final String? version;
  final bool upgradeAvailable;

  /// The version an update would move to (`latest_version`), or null.
  final String? latestVersion;
  final String? iconUrl;
  final String? train;
  final Map<String, String> portals;

  /// The app's notes, as the user wrote them (markdown, not yet stripped).
  final String? notes;

  /// Containers from `active_workloads.container_details`.
  final List<TrueNasAppContainer> containers;

  /// Host-bound ports from `active_workloads.used_ports`, one per host port.
  final List<TrueNasAppPort> ports;

  /// Volume mounts from `active_workloads.volumes`.
  final List<TrueNasAppFolder> folders;

  const TrueNasApp({
    required this.name,
    required this.title,
    required this.state,
    this.humanVersion,
    this.isCustom = false,
    this.version,
    this.upgradeAvailable = false,
    this.latestVersion,
    this.iconUrl,
    this.train,
    this.portals = const {},
    this.notes,
    this.containers = const [],
    this.ports = const [],
    this.folders = const [],
  });

  /// The app's own version, `humanVersion` without the package suffix
  /// (`1.37.5` of `1.37.5_1.6.58`). See [appVersionOf]. Null when there is no
  /// human version.
  String? get appVersion => appVersionOf(humanVersion, version);

  bool get isRunning => state.toUpperCase() == 'RUNNING';

  bool get isStopped => state.toUpperCase() == 'STOPPED';

  factory TrueNasApp.fromJson(Map<String, dynamic> json) {
    final metadata = mapOrNull(json['metadata']);
    final portalsJson = mapOrNull(json['portals']);
    final portals = <String, String>{};
    if (portalsJson != null) {
      for (final entry in portalsJson.entries) {
        final url = stringOrNull(entry.value);
        if (url != null) portals[entry.key] = url;
      }
    }
    final workloads = mapOrNull(json['active_workloads']);
    final containers = _containersOf(workloads);
    final name = stringOrNull(json['name']) ?? stringOrNull(json['id']) ?? '—';
    final isCustom = json['custom_app'] == true;
    return TrueNasApp(
      name: name,
      // A custom app's catalog metadata is the generic one ("Custom App") for
      // every custom app, so the name the owner chose is its title.
      title: isCustom
          ? name
          : stringOrNull(metadata?['title']) ??
                stringOrNull(json['name']) ??
                '—',
      isCustom: isCustom,
      state: stringOrNull(json['state']) ?? 'UNKNOWN',
      humanVersion: stringOrNull(json['human_version']),
      version: stringOrNull(json['version']),
      upgradeAvailable: json['upgrade_available'] == true,
      latestVersion: stringOrNull(json['latest_version']),
      iconUrl: stringOrNull(metadata?['icon']),
      train: stringOrNull(metadata?['train']),
      portals: portals,
      notes: _trimmedOrNull(json['notes']),
      containers: containers,
      ports: _portsOf(workloads),
      folders: _foldersOf(workloads, containers),
    );
  }
}

/// One container of an app (`container_details`). Its [state] is the raw
/// value (`running`, `exited`, `crashed`, `starting`, `created`).
class TrueNasAppContainer {
  final String serviceName;
  final String image;
  final String state;

  /// The mounts the container reports (`volume_mounts`), or null when the
  /// payload did not carry them (an older server).
  final List<TrueNasAppMount>? mounts;

  /// The container's id (`container_details[].id`), the key its logs are read
  /// by. Null when the server did not send one: such a row has no Logs page.
  final String? id;

  const TrueNasAppContainer({
    required this.serviceName,
    required this.image,
    required this.state,
    this.mounts,
    this.id,
  });
}

/// One mount of a container: the [source] on the host and the [destination]
/// inside the container, the pair that identifies a folder.
class TrueNasAppMount {
  final String source;
  final String destination;

  const TrueNasAppMount({required this.source, required this.destination});
}

/// A published port: the host side that answers and the container side it
/// reaches. [protocol] is upper case (`TCP`, `UDP`), or null when the server
/// did not say.
class TrueNasAppPort {
  final int hostPort;
  final int containerPort;
  final String? protocol;

  const TrueNasAppPort({
    required this.hostPort,
    required this.containerPort,
    this.protocol,
  });
}

/// A folder the app mounts. [keptByTrueNas] marks a volume TrueNAS manages
/// for the app (under `/mnt/.ix-apps/app_mounts`), which the user never
/// picked and which TrueNAS keeps when the app is removed or moved.
class TrueNasAppFolder {
  final String source;
  final String destination;
  final bool readOnly;
  final bool keptByTrueNas;

  /// The Docker volume's name when the source is one Docker keeps under TrueNAS
  /// (`/mnt/.ix-apps/docker/volumes/<name>/_data`): a 64-character id for an
  /// anonymous volume, the given name for a named one. Null for any other path.
  final String? dockerVolume;

  /// The service names of the containers that mount this folder, in container
  /// order. Empty when the payload did not say which container mounts what.
  final List<String> containers;

  const TrueNasAppFolder({
    required this.source,
    required this.destination,
    this.readOnly = false,
    this.keptByTrueNas = false,
    this.dockerVolume,
    this.containers = const [],
  });

  bool get keptByDocker => dockerVolume != null;

  TrueNasAppFolder withContainers(List<String> containers) => TrueNasAppFolder(
    source: source,
    destination: destination,
    readOnly: readOnly,
    keptByTrueNas: keptByTrueNas,
    dockerVolume: dockerVolume,
    containers: containers,
  );

  /// [containers] as the page reads them: `postgres`, `postgres and
  /// permissions`, `a, b and c`. Null when no container is known to mount it.
  String? get containersLabel {
    if (containers.isEmpty) return null;
    if (containers.length == 1) return containers.single;
    final head = containers.sublist(0, containers.length - 1).join(', ');
    return '$head and ${containers.last}';
  }

  /// An anonymous volume: Docker names it by a 64-character hex id, which
  /// tells the reader nothing, so the page does not show it.
  bool get isAnonymousVolume =>
      dockerVolume != null && _anonymousVolumeId.hasMatch(dockerVolume!);
}

/// `/mnt/.ix-apps/docker/volumes/<name>/_data`: the data of a volume Docker
/// keeps under TrueNAS's apps dataset.
final _dockerVolumeSource = RegExp(
  r'^/mnt/\.ix-apps/docker/volumes/([^/]+)/_data$',
);

/// Docker's anonymous volume name: 64 lower-case hex characters.
final _anonymousVolumeId = RegExp(r'^[0-9a-f]{64}$');

String? _dockerVolumeOf(String source) =>
    _dockerVolumeSource.firstMatch(source)?.group(1);

/// The path prefix of the volumes TrueNAS manages for an app
/// (`IX_APPS_MOUNT_PATH`/`app_mounts`).
const _ixAppMountsPrefix = '/mnt/.ix-apps/app_mounts/';

/// What `app.upgrade_summary` says about the next version: its human name and
/// the changelog as the catalog wrote it (markdown or HTML; the screen strips
/// it).
class TrueNasUpgradeSummary {
  /// The next version as TrueNAS joins it, `<app>_<package>`
  /// (`1.37.5_1.6.59`).
  final String? upgradeHumanVersion;

  /// The next package version (`1.6.59`), the number rollbacks are listed by.
  final String? upgradeVersion;

  final String? changelog;

  const TrueNasUpgradeSummary({
    this.upgradeHumanVersion,
    this.upgradeVersion,
    this.changelog,
  });

  /// The next app version (`1.37.5`): [upgradeHumanVersion] without the
  /// package suffix, see [appVersionOf].
  String? get upgradeAppVersion =>
      appVersionOf(upgradeHumanVersion, upgradeVersion);

  factory TrueNasUpgradeSummary.fromJson(Map<String, dynamic> json) {
    final human =
        stringOrNull(json['upgrade_human_version']) ??
        stringOrNull(json['latest_human_version']);
    final package =
        stringOrNull(json['upgrade_version']) ??
        stringOrNull(json['latest_version']);
    return TrueNasUpgradeSummary(
      upgradeHumanVersion: human,
      upgradeVersion: package,
      changelog: _trimmedOrNull(json['changelog']),
    );
  }
}

/// The app's own version out of TrueNAS's `human_version`, which joins the
/// app's version and its package's with an underscore: `1.37.5_1.6.58` is app
/// `1.37.5` in package `1.6.58`. Only the `_<package>` suffix goes, so an app
/// version with an underscore of its own keeps it. With no package to match,
/// or no such suffix (a custom app), the human version is the app's version as
/// given. Null when there is no human version.
String? appVersionOf(String? humanVersion, String? packageVersion) {
  final human = humanVersion?.trim();
  if (human == null || human.isEmpty) return null;
  final package = packageVersion?.trim();
  if (package == null || package.isEmpty) return human;
  final suffix = '_$package';
  if (human.length > suffix.length && human.endsWith(suffix)) {
    return human.substring(0, human.length - suffix.length);
  }
  return human;
}

String? _trimmedOrNull(dynamic value) {
  final text = stringOrNull(value)?.trim();
  return text == null || text.isEmpty ? null : text;
}

String? _idOf(Object? value) {
  final text = stringOrNull(value)?.trim();
  return text == null || text.isEmpty ? null : text;
}

List<TrueNasAppContainer> _containersOf(Map<String, dynamic>? workloads) {
  final rows = _rows(workloads?['container_details']);
  final containers = <TrueNasAppContainer>[];
  for (final row in rows) {
    final service = stringOrNull(row['service_name'])?.trim();
    final image = stringOrNull(row['image'])?.trim();
    // A container with neither a service name nor an image has nothing to
    // show, so it is skipped rather than drawn as a blank row.
    if ((service == null || service.isEmpty) &&
        (image == null || image.isEmpty)) {
      continue;
    }
    containers.add(
      TrueNasAppContainer(
        serviceName: service == null || service.isEmpty ? image! : service,
        image: image ?? '',
        state: stringOrNull(row['state']) ?? 'unknown',
        mounts: _mountsOf(row['volume_mounts']),
        id: _idOf(row['id']),
      ),
    );
  }
  return containers;
}

/// A container's `volume_mounts`, or null when the field is absent or not a
/// list. Rows without a source or destination are skipped.
List<TrueNasAppMount>? _mountsOf(dynamic value) {
  if (value is! List) return null;
  final mounts = <TrueNasAppMount>[];
  for (final row in _rows(value)) {
    final source = stringOrNull(row['source'])?.trim();
    final destination = stringOrNull(row['destination'])?.trim();
    if (source == null || source.isEmpty) continue;
    if (destination == null || destination.isEmpty) continue;
    mounts.add(TrueNasAppMount(source: source, destination: destination));
  }
  return mounts;
}

/// One row per host port: a container port published on IPv4 and IPv6 (or on
/// two host addresses) reads once, not twice.
List<TrueNasAppPort> _portsOf(Map<String, dynamic>? workloads) {
  final seen = <String>{};
  final ports = <TrueNasAppPort>[];
  for (final used in _rows(workloads?['used_ports'])) {
    final containerPort = intOrNull(used['container_port']);
    if (containerPort == null) continue;
    final protocol = stringOrNull(used['protocol'])?.trim().toUpperCase();
    final protocolOrNull = protocol == null || protocol.isEmpty
        ? null
        : protocol;
    for (final host in _rows(used['host_ports'])) {
      final hostPort = intOrNull(host['host_port']);
      if (hostPort == null) continue;
      if (seen.add('$hostPort/$containerPort/${protocolOrNull ?? ''}')) {
        ports.add(
          TrueNasAppPort(
            hostPort: hostPort,
            containerPort: containerPort,
            protocol: protocolOrNull,
          ),
        );
      }
    }
  }
  return ports;
}

/// The folders of `active_workloads.volumes`, each with the containers that
/// mount it. The owners are named only when every container row reports its
/// mounts: one row without them could mount the folder too, and a guess would
/// hide it.
List<TrueNasAppFolder> _foldersOf(
  Map<String, dynamic>? workloads,
  List<TrueNasAppContainer> containers,
) {
  final rows = _rows(workloads?['container_details']);
  final mountsReported =
      rows.isNotEmpty && rows.every((row) => row['volume_mounts'] is List);
  final seen = <String>{};
  final folders = <TrueNasAppFolder>[];
  for (final row in _rows(workloads?['volumes'])) {
    final folder = _folderOf(row);
    if (folder == null) continue;
    if (!seen.add('${folder.source}>${folder.destination}')) continue;
    folders.add(
      mountsReported
          ? folder.withContainers(_mountersOf(folder, containers))
          : folder,
    );
  }
  return folders;
}

/// The service names of the containers that mount [folder] at the same
/// source and destination, in container order.
List<String> _mountersOf(
  TrueNasAppFolder folder,
  List<TrueNasAppContainer> containers,
) => [
  for (final container in containers)
    if (container.mounts?.any(
          (mount) =>
              mount.source == folder.source &&
              mount.destination == folder.destination,
        ) ??
        false)
      container.serviceName,
];

TrueNasAppFolder? _folderOf(Map<String, dynamic> row) {
  final source = stringOrNull(row['source'])?.trim();
  final destination = stringOrNull(row['destination'])?.trim();
  if (source == null || source.isEmpty) return null;
  if (destination == null || destination.isEmpty) return null;
  return TrueNasAppFolder(
    source: source,
    destination: destination,
    readOnly: (stringOrNull(row['mode']) ?? '').trim().toLowerCase() == 'ro',
    keptByTrueNas: source.startsWith(_ixAppMountsPrefix),
    dockerVolume: _dockerVolumeOf(source),
  );
}

/// The maps in a list field, skipping anything else: a missing or malformed
/// field yields no rows instead of a crash.
List<Map<String, dynamic>> _rows(dynamic value) {
  if (value is! List) return const [];
  return value
      .map(mapOrNull)
      .whereType<Map<String, dynamic>>()
      .toList(growable: false);
}
