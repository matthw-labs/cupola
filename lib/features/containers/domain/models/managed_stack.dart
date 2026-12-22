import 'package:flutter/foundation.dart';

import 'package:cupola/core/status/media_status.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/features/containers/domain/models/managed_container.dart';

/// What a stack is doing, folded from its containers where it has any.
enum StackCondition {
  running,

  /// Some of its containers are up and some are not.
  partial,
  stopped,

  /// The manager is bringing it up or updating it now.
  deploying,

  /// The manager named the stack and said nothing we can read about it.
  unknown,
}

/// A command a manager takes for a whole stack.
enum StackVerb { start, stop, restart, update }

/// A stack as its manager reports it, before its containers are known.
///
/// Portainer lists the stacks it created and nothing about their containers;
/// Komodo and Arcane give a state word; Dockhand gives everything. The common
/// part is a name, a state when there is one, and what may be asked of it.
@immutable
class ReportedStack {
  const ReportedStack({
    required this.id,
    required this.name,
    this.project,
    this.condition = StackCondition.unknown,
    this.verbs = const {},
    this.managed = true,
    this.updateAvailable = false,
  });

  /// The manager's own id, which its commands take.
  final String id;

  final String name;

  /// The Compose project its containers are labelled with, when it is not the
  /// name (Komodo lets the two differ).
  final String? project;

  final StackCondition condition;

  /// What the manager takes for this stack. Empty where it only lists it.
  final Set<StackVerb> verbs;

  /// Whether the manager created it, or adopted it: see [ManagedStack.managed].
  final bool managed;

  final bool updateAvailable;
}

/// A stack with the containers that belong to it.
@immutable
class ManagedStack {
  const ManagedStack({
    required this.id,
    required this.name,
    required this.condition,
    this.containers = const [],
    this.verbs = const {},
    this.managed = true,
    this.updateAvailable = false,
  });

  final String id;
  final String name;
  final StackCondition condition;
  final List<ManagedContainer> containers;
  final Set<StackVerb> verbs;

  /// False for a Compose project running on the host that this manager did not
  /// create. It is listed because it runs there. Its containers can be started
  /// and stopped one by one; what the stack itself takes is in [verbs], which
  /// is nothing on every manager but Dockhand.
  final bool managed;

  final bool updateAvailable;

  /// What the page offers now, in the order it draws it: what the manager
  /// takes, less what would do nothing. A stack that is up is not started, and
  /// one that is down is not stopped. Nothing while it is being deployed.
  List<StackVerb> get offeredVerbs => condition == StackCondition.deploying
      ? const []
      : [
          for (final verb in StackVerb.values)
            if (verbs.contains(verb) &&
                switch (verb) {
                  // Also for a stack that runs with one of its containers
                  // stopped: starting it brings that one back.
                  StackVerb.start =>
                    condition != StackCondition.running ||
                        upCount < containers.length,
                  StackVerb.stop ||
                  StackVerb.restart => condition != StackCondition.stopped,
                  StackVerb.update => true,
                })
              verb,
        ];

  int get upCount => containers.where((c) => c.isUp).length;

  /// The containers with something wrong, in the order they are listed.
  List<ManagedContainer> get faults => [
    for (final container in containers)
      if (container.isFault) container,
  ];

  /// Whether stopping this stack would stop the manager itself.
  bool get holdsManager => containers.any((c) => c.isManagerItself);

  /// Amber as soon as one of its containers has a fault: a stack with a
  /// crashed database is not "running". A stack that is down is neutral, never
  /// a fault: nothing says it was not meant.
  StatusTone get tone => containers.any((c) => c.isFault)
      ? StatusTone.warning
      : switch (condition) {
          StackCondition.running => StatusTone.success,
          StackCondition.deploying => StatusTone.info,
          StackCondition.partial ||
          StackCondition.stopped ||
          StackCondition.unknown => StatusTone.neutral,
        };

  /// `running`, `2 of 3 running`, `stopped`: the state in the words a row
  /// prints.
  String get conditionLabel => switch (condition) {
    StackCondition.running => 'running',
    StackCondition.partial => '$upCount of ${containers.length} running',
    StackCondition.stopped => 'stopped',
    StackCondition.deploying => 'deploying',
    StackCondition.unknown => 'no state reported',
  };

  /// The row's second line. A fault is named by its container, because "the
  /// stack is unhealthy" sends somebody looking for which.
  String get summary {
    final wrong = faults;
    return [
      conditionLabel,
      if (wrong.length == 1)
        '${wrong.single.composeService ?? wrong.single.name} '
            '${wrong.single.condition.label}'
      else if (wrong.isNotEmpty)
        '${wrong.length} faults'
      else if (condition == StackCondition.running && containers.isNotEmpty)
        // A one-shot that finished leaves the stack running and is not up, and
        // so is a web server somebody stopped, which closes with 0 as well.
        upCount < containers.length
            ? '$upCount of ${containers.length} up'
            : containers.length == 1
            ? '1 container'
            : '${containers.length} containers',
      if (!managed) 'not created here',
    ].join(dotSeparator);
  }

  @override
  String toString() => 'ManagedStack($name, ${condition.name})';
}

/// The id a project gets when the manager only sees its containers. A stack's
/// own id never starts this way on any of the four.
String externalStackId(String project) => 'compose:$project';

/// Puts every container under its stack.
///
/// A stack the manager reported takes the containers labelled with its Compose
/// project. A project nobody reported is still running on the host, so it is
/// listed too, marked [ManagedStack.managed] false: on a server where the
/// stacks were made with plain `docker compose`, a Portainer that listed only
/// its own would look empty.
///
/// Sorted by name, whatever order each server uses.
List<ManagedStack> foldStacks(
  List<ReportedStack> reported,
  List<ManagedContainer> containers,
) {
  final byProject = <String, List<ManagedContainer>>{};
  for (final container in containers) {
    final project = container.project;
    if (project == null) continue;
    byProject.putIfAbsent(composeProjectKey(project), () => []).add(container);
  }

  final stacks = <ManagedStack>[
    for (final stack in reported)
      _fold(
        stack,
        byProject.remove(composeProjectKey(stack.project ?? stack.name)) ??
            const [],
      ),
    for (final entry in byProject.entries)
      ManagedStack(
        id: externalStackId(entry.value.first.project!),
        name: entry.value.first.project!,
        condition: conditionOf(entry.value),
        containers: _sorted(entry.value),
        managed: false,
        updateAvailable: entry.value.any((c) => c.updateAvailable),
      ),
  ];
  stacks.sort((a, b) => _byName(a.name, b.name));
  return List.unmodifiable(stacks);
}

ManagedStack _fold(ReportedStack stack, List<ManagedContainer> containers) {
  // The containers are the evidence and the manager's word is what is left
  // without them. A deployment under way is the exception: its containers are
  // the old ones until it ends.
  final condition =
      containers.isEmpty || stack.condition == StackCondition.deploying
      ? stack.condition
      : conditionOf(containers);
  return ManagedStack(
    id: stack.id,
    name: stack.name,
    condition: condition,
    containers: _sorted(containers),
    verbs: stack.verbs,
    managed: stack.managed,
    updateAvailable:
        stack.updateAvailable || containers.any((c) => c.updateAvailable),
  );
}

/// A stack's state from its containers.
///
/// A container that finished with exit 0 is done, not down: a one-shot
/// migration beside a running app leaves the stack running.
StackCondition conditionOf(List<ManagedContainer> containers) {
  if (containers.isEmpty) return StackCondition.stopped;
  final up = containers.where((c) => c.isUp).length;
  if (up == 0) return StackCondition.stopped;
  final down = containers.where((c) => !c.isUp && c.exitCode != 0).length;
  return down == 0 ? StackCondition.running : StackCondition.partial;
}

/// A Compose project's name as Compose itself normalises it: lower case, and
/// only letters, digits, dashes and underscores. A stack called `My Media` in
/// Komodo labels its containers `mymedia`.
String composeProjectKey(String name) =>
    name.toLowerCase().replaceAll(RegExp('[^a-z0-9_-]'), '');

List<ManagedContainer> _sorted(List<ManagedContainer> containers) =>
    List.unmodifiable([...containers]..sort((a, b) => _byName(a.name, b.name)));

int _byName(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());

/// Everything one read of a host answers: its stacks with their containers,
/// and the whole list of containers, stacked or not.
///
/// One read, so the three tabs can never disagree about the same container.
@immutable
class ContainerSnapshot {
  const ContainerSnapshot({required this.stacks, required this.containers});

  factory ContainerSnapshot.of(
    List<ReportedStack> reported,
    List<ManagedContainer> containers,
  ) => ContainerSnapshot(
    stacks: foldStacks(reported, containers),
    containers: _sorted(containers),
  );

  final List<ManagedStack> stacks;
  final List<ManagedContainer> containers;

  ManagedStack? stack(String id) =>
      stacks.where((stack) => stack.id == id).firstOrNull;

  /// By name, which Docker keeps unique on a host: an update recreates a
  /// container under the same name and a new id.
  ManagedContainer? container(String name) =>
      containers.where((container) => container.name == name).firstOrNull;

  /// The stack [container] belongs to, null for one started on its own.
  ManagedStack? stackOf(ManagedContainer container) => stacks
      .where((stack) => stack.containers.any((c) => c.id == container.id))
      .firstOrNull;

  /// The containers with something wrong.
  List<ManagedContainer> get faults => [
    for (final container in containers)
      if (container.isFault) container,
  ];

  int get upCount => containers.where((c) => c.isUp).length;
}
