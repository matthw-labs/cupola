import 'package:cupola/core/utils/dynamic_map_utils.dart';

/// An installed application from `app.query`.
class TrueNasApp {
  final String name;
  final String title;
  final String state; // RUNNING | STOPPED | DEPLOYING | CRASHED | STOPPING
  final String? humanVersion;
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
    return TrueNasApp(
      name: stringOrNull(json['name']) ?? stringOrNull(json['id']) ?? '—',
      title:
          stringOrNull(metadata?['title']) ?? stringOrNull(json['name']) ?? '—',
      state: stringOrNull(json['state']) ?? 'UNKNOWN',
      humanVersion: stringOrNull(json['human_version']),
      upgradeAvailable: json['upgrade_available'] == true,
      latestVersion: stringOrNull(json['latest_version']),
      iconUrl: stringOrNull(metadata?['icon']),
      train: stringOrNull(metadata?['train']),
      portals: portals,
      notes: _trimmedOrNull(json['notes']),
      containers: _containersOf(workloads),
      ports: _portsOf(workloads),
      folders: _foldersOf(workloads),
    );
  }
}

/// One container of an app (`container_details`). Its [state] is the raw
/// value (`running`, `exited`, `crashed`, `starting`, `created`).
class TrueNasAppContainer {
  final String serviceName;
  final String image;
  final String state;

  const TrueNasAppContainer({
    required this.serviceName,
    required this.image,
    required this.state,
  });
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

  const TrueNasAppFolder({
    required this.source,
    required this.destination,
    this.readOnly = false,
    this.keptByTrueNas = false,
  });
}

/// The path prefix of the volumes TrueNAS manages for an app
/// (`IX_APPS_MOUNT_PATH`/`app_mounts`).
const _ixAppMountsPrefix = '/mnt/.ix-apps/app_mounts/';

/// What `app.upgrade_summary` says about the next version: its human name and
/// the changelog as the catalog wrote it (markdown or HTML; the screen strips
/// it).
class TrueNasUpgradeSummary {
  final String? upgradeHumanVersion;
  final String? changelog;

  const TrueNasUpgradeSummary({this.upgradeHumanVersion, this.changelog});

  factory TrueNasUpgradeSummary.fromJson(Map<String, dynamic> json) =>
      TrueNasUpgradeSummary(
        upgradeHumanVersion:
            stringOrNull(json['upgrade_human_version']) ??
            stringOrNull(json['upgrade_version']),
        changelog: _trimmedOrNull(json['changelog']),
      );
}

String? _trimmedOrNull(dynamic value) {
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
      ),
    );
  }
  return containers;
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

List<TrueNasAppFolder> _foldersOf(Map<String, dynamic>? workloads) {
  final seen = <String>{};
  final folders = <TrueNasAppFolder>[];
  for (final row in _rows(workloads?['volumes'])) {
    final folder = _folderOf(row);
    if (folder != null && seen.add('${folder.source}>${folder.destination}')) {
      folders.add(folder);
    }
  }
  return folders;
}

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
