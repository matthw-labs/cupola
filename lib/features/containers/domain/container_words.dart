import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/features/containers/domain/models/managed_container.dart';
import 'package:cupola/features/containers/domain/models/managed_stack.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// What one command is called at each step: on its button, on the row while it
/// runs, once it is done and when it is refused.
typedef CommandWords = ({
  String label,
  String doing,
  String done,
  String failed,
});

const CommandWords _start = (
  label: 'Start',
  doing: 'Starting',
  done: 'Started',
  failed: 'Could not start',
);
const CommandWords _stop = (
  label: 'Stop',
  doing: 'Stopping',
  done: 'Stopped',
  failed: 'Could not stop',
);
const CommandWords _restart = (
  label: 'Restart',
  doing: 'Restarting',
  done: 'Restarted',
  failed: 'Could not restart',
);
const CommandWords _update = (
  label: 'Update',
  doing: 'Updating',
  done: 'Updated',
  failed: 'Could not update',
);

extension StackVerbWords on StackVerb {
  CommandWords get words => switch (this) {
    StackVerb.start => _start,
    StackVerb.stop => _stop,
    StackVerb.restart => _restart,
    StackVerb.update => _update,
  };
}

extension ContainerVerbWords on ContainerVerb {
  CommandWords get words => switch (this) {
    ContainerVerb.start => _start,
    ContainerVerb.stop => _stop,
    ContainerVerb.restart => _restart,
  };
}

/// What a confirmation says before a command that interrupts something.
typedef CommandConfirmation = ({
  String title,
  String message,
  String confirmLabel,
});

/// Whether stopping a stack removes its containers. Portainer and Arcane run
/// `docker compose down`; Dockhand and Komodo run `docker compose stop`.
/// Measured on all four.
bool stopRemovesContainers(ServiceKey service) =>
    service == ServiceKey.portainer || service == ServiceKey.arcane;

/// Whether the manager answers an update before it has done it. Portainer
/// does, and the stack reads `deploying` until it ends.
bool updatesAfterAnswering(ServiceKey service) =>
    service == ServiceKey.portainer;

/// The question before [verb] runs on [stack], or null for the one that asks
/// nothing: starting adds, it interrupts nothing.
///
/// [host] is the machine it runs on, given when the manager has more than one:
/// two hosts can each have a `media`, and the question says which one stops.
CommandConfirmation? stackConfirmation(
  ServiceKey service,
  ManagedStack stack,
  StackVerb verb, {
  String? host,
}) {
  final manager = service.title;
  final inside = stack.holdsManager;
  return switch (verb) {
    StackVerb.start => null,
    StackVerb.stop => (
      title: 'Stop ${_placed(stack.name, host)}?',
      message: [
        if (stopRemovesContainers(service))
          '$manager removes its containers. Volumes and the compose file stay, '
              'so Start creates them again.'
        else
          'Its containers stay stopped until you start them again.',
        if (inside) _goesWithIt(manager, 'this stack'),
      ].join(' '),
      confirmLabel: 'Stop stack',
    ),
    StackVerb.restart => (
      title: 'Restart ${_placed(stack.name, host)}?',
      message: [
        'The stack will be briefly unavailable while it restarts.',
        if (inside) _backWithIt(manager, 'this stack'),
      ].join(' '),
      confirmLabel: 'Restart stack',
    ),
    StackVerb.update => (
      title: 'Update ${_placed(stack.name, host)}?',
      message: [
        '$manager pulls the newest images and recreates the containers whose '
            'image changed, so the stack is briefly unavailable.',
        if (stack.condition == StackCondition.stopped)
          'It is stopped now, and the update starts it.',
        if (inside) _backWithIt(manager, 'this stack'),
      ].join(' '),
      confirmLabel: 'Update stack',
    ),
  };
}

/// The question before [verb] runs on [container], null for a start. [host] as
/// in [stackConfirmation].
CommandConfirmation? containerConfirmation(
  ServiceKey service,
  ManagedContainer container,
  ContainerVerb verb, {
  String? host,
}) {
  final manager = service.title;
  final inside = container.isManagerItself;
  return switch (verb) {
    ContainerVerb.start => null,
    ContainerVerb.stop => (
      title: 'Stop ${_placed(container.name, host)}?',
      message: [
        'The container stays stopped until you start it again.',
        if (inside) _goesWithIt(manager, 'this container'),
      ].join(' '),
      confirmLabel: 'Stop container',
    ),
    ContainerVerb.restart => (
      title: 'Restart ${_placed(container.name, host)}?',
      message: [
        'The container will be briefly unavailable while it restarts.',
        if (inside) _backWithIt(manager, 'this container'),
      ].join(' '),
      confirmLabel: 'Restart container',
    ),
  };
}

/// `cache`, or `cache on nas` where there is more than one host to be on.
String _placed(String name, String? host) =>
    host == null ? name : '$name on $host';

/// Stopping the manager takes away the only way to start it again from here.
String _goesWithIt(String manager, String place) =>
    '$manager itself runs in $place. Once it stops, Cupola cannot start it '
    'again, so start it on the host.';

String _backWithIt(String manager, String place) =>
    '$manager itself runs in $place, so it does not answer until it is back.';

/// `12 stacks · 9 running · on nas`: the line over the Stacks list. The host
/// is named only when there is more than one to be on.
String stacksSummary(List<ManagedStack> stacks, {String? host}) => [
  stacks.length == 1 ? '1 stack' : '${stacks.length} stacks',
  '${stacks.where((s) => s.condition == StackCondition.running).length} '
      'running',
  if (host != null) 'on $host',
].join(dotSeparator);

/// `31 containers · 29 up · on nas`: the line over the Containers list.
String containersSummary(List<ManagedContainer> containers, {String? host}) => [
  containers.length == 1 ? '1 container' : '${containers.length} containers',
  '${containers.where((c) => c.isUp).length} up',
  if (host != null) 'on $host',
].join(dotSeparator);

/// A port as its row prints it: `8080` over `80 · TCP`, the host's side null
/// for one the container only exposes.
String containerPortWord(ContainerPort port) => [
  '${port.containerPort}',
  if (port.protocol.isNotEmpty) port.protocol,
].join(dotSeparator);
