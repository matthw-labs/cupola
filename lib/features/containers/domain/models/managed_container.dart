import 'package:flutter/foundation.dart';

import 'package:cupola/core/status/media_status.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';

/// A container by the two names it is asked for: three managers take its id,
/// Komodo its name.
typedef ContainerRef = ({String id, String name});

/// A command a manager takes for one container.
enum ContainerVerb { start, stop, restart }

/// What a container is doing, read out of Docker's own words.
///
/// The words and the tones are the ones Unraid's containers already have, so a
/// container reads the same whichever server listed it. One rule is narrower
/// here: an exit is a fault only when the process chose it (see
/// [ContainerCondition.exitedUnexpectedly]).
enum ContainerCondition {
  running('running'),

  /// Up, and its healthcheck has not passed yet. Docker's grace period: the
  /// container is up, and nothing has failed.
  starting('starting'),
  unhealthy('unhealthy'),
  paused('paused'),

  /// Down, with an exit code a stop leaves behind: 0, or the code of the
  /// signal Docker stops a container with ([_stopSignalExits]).
  stopped('stopped'),

  /// Down, with an exit code only the process itself could have chosen.
  exitedUnexpectedly('exited unexpectedly'),

  /// In the restart policy's backoff. Docker reports this only after an exit,
  /// so a container sitting here keeps dying.
  restarting('restarting'),

  /// Docker could not remove it: neither running nor cleanly stopped.
  dead('dead'),

  /// Created and never started.
  created('created'),

  /// Words this parser does not know. Neutral: a shape we cannot read is not
  /// evidence of a fault.
  unknown('unknown');

  const ContainerCondition(this.label);

  final String label;

  /// Green for up, blue while it is still starting, amber for a fault the
  /// manager told us about, neutral for every deliberate state. Never red: red
  /// is a server that did not answer, and this one did.
  StatusTone get tone => switch (this) {
    running => StatusTone.success,
    starting => StatusTone.info,
    unhealthy || exitedUnexpectedly || restarting || dead => StatusTone.warning,
    stopped || paused || created || unknown => StatusTone.neutral,
  };

  bool get isFault => tone == StatusTone.warning;

  /// Whether Docker is holding its process, so it can be stopped.
  bool get isUp => switch (this) {
    running || starting || unhealthy || restarting => true,
    paused ||
    stopped ||
    exitedUnexpectedly ||
    dead ||
    created ||
    unknown => false,
  };
}

/// The exit codes a container is left with when somebody stops it: 0 when the
/// process closed on its own, 143 for `SIGTERM`, 130 for `SIGINT` and 137 for
/// the `SIGKILL` Docker sends ten seconds after a `SIGTERM` nobody handled.
///
/// 137 is also what the kernel's out-of-memory kill leaves, and a container
/// list cannot tell the two apart (measured: `docker stop` on a shell loop
/// leaves 137 every time). A stop somebody asked for must not read as damage,
/// so 137 is a stop here, with its code beside it for whoever wants to look.
const Set<int> _stopSignalExits = {0, 130, 137, 143};

/// One published port: what Docker lists as `0.0.0.0:8080->80/tcp`.
@immutable
class ContainerPort {
  const ContainerPort({
    required this.containerPort,
    this.hostPort,
    this.protocol = '',
  });

  final int containerPort;

  /// The port on the host, or null for one the container only exposes.
  final int? hostPort;

  /// `TCP` or `UDP`, empty when the manager sent none.
  final String protocol;

  /// Reads Docker's shape and the three managers' own spellings of it
  /// (`PrivatePort`, `privatePort`). Arcane sends 0 for a port that is not
  /// published, which is not a port.
  static ContainerPort? fromJson(Map<String, dynamic> json) {
    final container = intOrNull(json['PrivatePort'] ?? json['privatePort']);
    if (container == null) return null;
    final host = intOrNull(json['PublicPort'] ?? json['publicPort']);
    return ContainerPort(
      containerPort: container,
      hostPort: host == null || host == 0 ? null : host,
      protocol: (stringOrNull(json['Type'] ?? json['type']) ?? '')
          .toUpperCase(),
    );
  }

  /// The published ports of a list, each once: Docker lists a port twice when
  /// the host listens on IPv4 and IPv6, and the row would read as two.
  static List<ContainerPort> listFrom(dynamic value) {
    final ports = <ContainerPort>{
      for (final row in mapRows(value)) ?ContainerPort.fromJson(row),
    }.toList();
    ports.sort((a, b) {
      final host = (a.hostPort ?? 1 << 20).compareTo(b.hostPort ?? 1 << 20);
      return host != 0 ? host : a.containerPort.compareTo(b.containerPort);
    });
    return List.unmodifiable(ports);
  }

  @override
  bool operator ==(Object other) =>
      other is ContainerPort &&
      other.containerPort == containerPort &&
      other.hostPort == hostPort &&
      other.protocol == protocol;

  @override
  int get hashCode => Object.hash(containerPort, hostPort, protocol);
}

/// One container, as any of the managers lists it.
@immutable
class ManagedContainer {
  const ManagedContainer({
    required this.id,
    required this.name,
    required this.condition,
    this.image = '',
    this.exitCode,
    this.age = '',
    this.status = '',
    this.project,
    this.composeService,
    this.ports = const [],
    this.updateAvailable = false,
    this.isManagerItself = false,
  });

  /// Reads the condition, the exit code and the age out of Docker's [state]
  /// and [status] line (`Exited (3) 6 minutes ago`, `Up 2 hours (unhealthy)`),
  /// which all four managers pass on untouched. [health] is the separate
  /// verdict some of them send as well; the status line wins on a container
  /// that is down, because a stopped container keeps its last verdict.
  factory ManagedContainer.fromDocker({
    required String id,
    required String name,
    required String state,
    required String status,
    String? health,
    String image = '',
    String? project,
    String? composeService,
    List<ContainerPort> ports = const [],
    bool updateAvailable = false,
    bool isManagerItself = false,
  }) {
    final line = status.trim();
    final verdict = health?.trim().toLowerCase();
    int? exitCode;
    var age = '';
    ContainerCondition condition;

    final exited = _exitPattern.firstMatch(line);
    final up = _upPattern.firstMatch(line);
    if (exited != null) {
      exitCode = int.tryParse(exited.group(2)!);
      age = exited.group(3)!.trim();
      condition = exited.group(1)!.toLowerCase() == 'restarting'
          ? ContainerCondition.restarting
          : _stopSignalExits.contains(exitCode)
          ? ContainerCondition.stopped
          : ContainerCondition.exitedUnexpectedly;
    } else if (up != null) {
      age = up.group(1)!.trim();
      condition = switch (up.group(2)?.toLowerCase() ?? verdict) {
        'unhealthy' => ContainerCondition.unhealthy,
        'paused' => ContainerCondition.paused,
        'health: starting' || 'starting' => ContainerCondition.starting,
        _ => ContainerCondition.running,
      };
    } else {
      condition = switch (state.trim().toLowerCase()) {
        'running' =>
          verdict == 'unhealthy'
              ? ContainerCondition.unhealthy
              : verdict == 'starting'
              ? ContainerCondition.starting
              : ContainerCondition.running,
        'paused' => ContainerCondition.paused,
        'restarting' => ContainerCondition.restarting,
        'created' => ContainerCondition.created,
        'dead' => ContainerCondition.dead,
        // Down, and nothing says how: not enough to call it a stop or a crash.
        _ => ContainerCondition.unknown,
      };
    }

    return ManagedContainer(
      id: id,
      name: name.replaceFirst(RegExp('^/'), ''),
      condition: condition,
      exitCode: exitCode,
      age: _inline(age),
      status: line,
      image: image.trim(),
      project: project,
      composeService: composeService,
      ports: ports,
      updateAvailable: updateAvailable,
      isManagerItself: isManagerItself,
    );
  }

  final String id;
  final String name;
  ContainerRef get ref => (id: id, name: name);
  final ContainerCondition condition;
  final String image;

  /// The process's exit code, when the status line carried one. Null, never 0,
  /// when it did not: 0 is "closed on its own", a different claim.
  final int? exitCode;

  /// How long, as Docker words it: `2 hours`, `about a minute`, `6 minutes
  /// ago`. Empty when the line had none.
  final String age;

  /// Docker's line, untouched.
  final String status;

  /// The Compose project it belongs to, null for a container started alone.
  final String? project;

  /// Its service inside that project.
  final String? composeService;

  final List<ContainerPort> ports;

  /// The manager found a newer image. False also covers a manager that does
  /// not look, so an absent badge never claims "up to date".
  final bool updateAvailable;

  /// Whether this is the manager's own container: stopping it from here takes
  /// away the only way to start it again from here.
  final bool isManagerItself;

  StatusTone get tone => condition.tone;

  bool get isFault => condition.isFault;

  bool get isUp => condition.isUp;

  /// What can be asked of it now, in the order its page draws it. A paused
  /// container takes none: nothing here resumes one, and neither does Docker's
  /// start. One Docker calls dead cannot be started again.
  List<ContainerVerb> get offeredVerbs => switch (condition) {
    ContainerCondition.running ||
    ContainerCondition.starting ||
    ContainerCondition.unhealthy ||
    ContainerCondition.restarting => const [
      ContainerVerb.stop,
      ContainerVerb.restart,
    ],
    ContainerCondition.stopped ||
    ContainerCondition.exitedUnexpectedly ||
    ContainerCondition.created ||
    ContainerCondition.unknown => const [ContainerVerb.start],
    ContainerCondition.paused || ContainerCondition.dead => const [],
  };

  /// The row's second line: `exited unexpectedly · exit 3 · 6 minutes ago`.
  /// Docker's raw line when the words are not ones we know, rather than a
  /// blank.
  String get summary {
    if (condition == ContainerCondition.unknown) {
      return status.isEmpty ? condition.label : status;
    }
    return [
      condition.label,
      if (exitCode != null) 'exit $exitCode',
      if (age.isNotEmpty) age,
    ].join(dotSeparator);
  }

  @override
  String toString() => 'ManagedContainer($name, ${condition.label})';
}

/// Docker starts some ages with a capital (`Up About a minute`, `Up Less than a
/// second`), and here they are the middle of a line.
String _inline(String age) =>
    age.isEmpty ? age : age[0].toLowerCase() + age.substring(1);

/// `Up 3 days`, `Up 20 minutes (unhealthy)`, `Up 2 hours (Paused)`.
final _upPattern = RegExp(
  r'^up\s*(.*?)\s*(?:\((healthy|unhealthy|health: starting|paused)\))?$',
  caseSensitive: false,
);

/// `Exited (137) 3 hours ago`, `Restarting (1) 5 seconds ago`.
final _exitPattern = RegExp(
  r'^(exited|restarting)\s*\((\d+)\)\s*(.*)$',
  caseSensitive: false,
);

/// The Compose project and service labels Docker keeps on every container of a
/// stack, whoever deployed it.
const String composeProjectLabel = 'com.docker.compose.project';
const String composeServiceLabel = 'com.docker.compose.service';

/// Reads one label out of a container's `Labels`, which is a map on every
/// manager that sends it.
String? dockerLabel(dynamic labels, String name) =>
    stringOrNull(mapOrNull(labels)?[name]);
