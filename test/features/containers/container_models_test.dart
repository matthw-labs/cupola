/// What a container and a stack are said to be doing, and what may be asked of
/// them: read out of Docker's own lines, folded over the containers.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/status/media_status.dart';
import 'package:cupola/features/containers/domain/container_words.dart';
import 'package:cupola/features/containers/domain/models/managed_container.dart';
import 'package:cupola/features/containers/domain/models/managed_stack.dart';
import 'package:cupola/features/containers/presentation/containers_overview_screen.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// The separators without their no-break space, so a line reads as it looks.
String _plain(String line) => line.replaceAll('\u00A0', ' ');

ManagedContainer _read(String status, {String state = '', String? health}) =>
    ManagedContainer.fromDocker(
      id: 'c0ffee',
      name: '/media-web-1',
      state: state,
      status: status,
      health: health,
    );

ManagedContainer _in(
  String project,
  String service,
  String status, {
  bool update = false,
  bool manager = false,
}) => ManagedContainer.fromDocker(
  id: '$project-$service',
  name: '$project-$service-1',
  state: '',
  status: status,
  project: project,
  composeService: service,
  updateAvailable: update,
  isManagerItself: manager,
);

ManagedStack _only(List<ManagedContainer> containers) =>
    foldStacks(const [], containers).single;

const _every = {
  StackVerb.start,
  StackVerb.stop,
  StackVerb.restart,
  StackVerb.update,
};

void main() {
  group('a container, out of Docker\'s line', () {
    for (final (status, state, health, condition, line) in const [
      (
        'Up 3 days',
        'running',
        null,
        ContainerCondition.running,
        'running · 3 days',
      ),
      (
        'Up 2 hours (healthy)',
        'running',
        'healthy',
        ContainerCondition.running,
        'running · 2 hours',
      ),
      (
        'Up 20 minutes (unhealthy)',
        'running',
        null,
        ContainerCondition.unhealthy,
        'unhealthy · 20 minutes',
      ),
      (
        'Up 4 seconds (health: starting)',
        'running',
        'starting',
        ContainerCondition.starting,
        'starting · 4 seconds',
      ),
      (
        'Up 2 hours (Paused)',
        'paused',
        null,
        ContainerCondition.paused,
        'paused · 2 hours',
      ),
      // The separate verdict, for a manager whose line does not carry it.
      (
        'Up 20 minutes',
        'running',
        'unhealthy',
        ContainerCondition.unhealthy,
        'unhealthy · 20 minutes',
      ),
      (
        'Exited (0) 5 minutes ago',
        'exited',
        null,
        ContainerCondition.stopped,
        'stopped · exit 0 · 5 minutes ago',
      ),
      // What `docker stop` leaves on a process that does not listen.
      (
        'Exited (137) 3 hours ago',
        'exited',
        null,
        ContainerCondition.stopped,
        'stopped · exit 137 · 3 hours ago',
      ),
      // A container that is down keeps its last verdict, which is old news.
      (
        'Exited (143) 2 weeks ago',
        'exited',
        'unhealthy',
        ContainerCondition.stopped,
        'stopped · exit 143 · 2 weeks ago',
      ),
      (
        'Exited (3) 6 minutes ago',
        'exited',
        null,
        ContainerCondition.exitedUnexpectedly,
        'exited unexpectedly · exit 3 · 6 minutes ago',
      ),
      (
        'Restarting (1) 5 seconds ago',
        'restarting',
        null,
        ContainerCondition.restarting,
        'restarting · exit 1 · 5 seconds ago',
      ),
      ('Created', 'created', null, ContainerCondition.created, 'created'),
      ('Dead', 'dead', null, ContainerCondition.dead, 'dead'),
      ('', 'running', null, ContainerCondition.running, 'running'),
      // Words we do not know are shown as they came.
      (
        'Removal In Progress',
        'removing',
        null,
        ContainerCondition.unknown,
        'Removal In Progress',
      ),
      ('', 'exited', null, ContainerCondition.unknown, 'unknown'),
    ]) {
      test('"$status" is ${condition.name}', () {
        final container = _read(status, state: state, health: health);
        expect(container.condition, condition);
        expect(_plain(container.summary), line);
        expect(container.name, 'media-web-1');
      });
    }

    test('an age Docker starts with a capital sits inside the line', () {
      for (final (status, line) in const [
        ('Up About a minute', 'running · about a minute'),
        ('Up Less than a second', 'running · less than a second'),
        ('Up About an hour (healthy)', 'running · about an hour'),
      ]) {
        expect(_plain(_read(status, state: 'running').summary), line);
      }
    });

    test('amber is a fault the process chose, never a stop', () {
      expect(
        {
          for (final condition in ContainerCondition.values)
            if (condition.isFault) condition,
        },
        {
          ContainerCondition.unhealthy,
          ContainerCondition.exitedUnexpectedly,
          ContainerCondition.restarting,
          ContainerCondition.dead,
        },
      );
      // Red is for a server that did not answer, and this one did.
      expect(
        ContainerCondition.values.map((c) => c.tone),
        isNot(contains(StatusTone.error)),
      );
    });

    test('is offered what would do something', () {
      List<ContainerVerb> offered(String status) => _read(status).offeredVerbs;
      expect(offered('Up 3 days'), [ContainerVerb.stop, ContainerVerb.restart]);
      expect(offered('Restarting (1) 5 seconds ago'), [
        ContainerVerb.stop,
        ContainerVerb.restart,
      ]);
      expect(offered('Exited (3) 6 minutes ago'), [ContainerVerb.start]);
      // Docker's start does not resume a paused container.
      expect(offered('Up 2 hours (Paused)'), isEmpty);
    });
  });

  group('its ports', () {
    test('are listed once, the published ones first', () {
      final ports = ContainerPort.listFrom(const [
        {'IP': '', 'PrivatePort': 8000, 'Type': 'tcp'},
        {
          'IP': '0.0.0.0',
          'PrivatePort': 9443,
          'PublicPort': 9443,
          'Type': 'tcp',
        },
        {'IP': '::', 'PrivatePort': 9443, 'PublicPort': 9443, 'Type': 'tcp'},
        {'ip': '', 'privatePort': 53, 'publicPort': 53, 'type': 'udp'},
        {'privatePort': 80, 'publicPort': 0, 'type': 'tcp'},
        {'PublicPort': 1},
      ]);

      expect(
        [for (final p in ports) (p.hostPort, _plain(containerPortWord(p)))],
        [
          (53, '53 · UDP'),
          (9443, '9443 · TCP'),
          (null, '80 · TCP'),
          (null, '8000 · TCP'),
        ],
      );
      expect(ContainerPort.listFrom(null), isEmpty);
    });
  });

  group('a stack, out of its containers', () {
    test('runs when all it needs is up', () {
      expect(
        _only([
          _in('media', 'web', 'Up 3 days'),
          // A migration that ran and closed is done, not down.
          _in('media', 'migrate', 'Exited (0) 3 days ago'),
        ]).condition,
        StackCondition.running,
      );
      expect(
        _only([
          _in('media', 'web', 'Up 3 days'),
          _in('media', 'worker', 'Exited (143) 1 hour ago'),
        ]).condition,
        StackCondition.partial,
      );
      expect(
        _only([_in('media', 'web', 'Exited (0) 1 hour ago')]).condition,
        StackCondition.stopped,
      );
    });

    test('names the one thing wrong, and counts the rest', () {
      expect(
        _plain(
          _only([
            _in('immich', 'server', 'Up 3 days'),
            _in('immich', 'ml', 'Exited (1) 2 minutes ago'),
          ]).summary,
        ),
        '1 of 2 running · ml exited unexpectedly · not created here',
      );
      final two = _only([
        _in('immich', 'server', 'Up 3 days'),
        _in('immich', 'ml', 'Restarting (1) 2 seconds ago'),
        _in('immich', 'db', 'Up 3 days (unhealthy)'),
      ]);
      expect(_plain(two.summary), 'running · 2 faults · not created here');
      expect(two.tone, StatusTone.warning);
    });

    test('is told by its containers over the manager\'s word', () {
      final stacks = foldStacks(
        const [
          ReportedStack(
            id: '1',
            name: 'media',
            condition: StackCondition.running,
            verbs: _every,
          ),
          ReportedStack(
            id: '2',
            name: 'gone',
            condition: StackCondition.stopped,
            verbs: _every,
          ),
          ReportedStack(
            id: '3',
            name: 'moving',
            condition: StackCondition.deploying,
            verbs: _every,
          ),
        ],
        [
          _in('media', 'web', 'Exited (143) 1 hour ago'),
          _in('moving', 'web', 'Up 3 days'),
        ],
      );

      expect(
        {for (final s in stacks) s.name: s.condition},
        {
          'gone': StackCondition.stopped,
          'media': StackCondition.stopped,
          // Its containers are the old ones until the deployment ends.
          'moving': StackCondition.deploying,
        },
      );
      expect(stacks.last.offeredVerbs, isEmpty);
    });

    test('takes its containers whatever case its name is written in', () {
      final stacks = foldStacks(
        const [ReportedStack(id: '1', name: 'My Media')],
        [_in('mymedia', 'web', 'Up 3 days')],
      );
      expect(stacks.single.containers, hasLength(1));
      expect(stacks.single.managed, isTrue);
    });

    test('one the manager did not create takes no command', () {
      final stack = _only([_in('media', 'web', 'Up 3 days')]);
      expect(stack.managed, isFalse);
      expect(stack.offeredVerbs, isEmpty);
      expect(stack.id, 'compose:media');
    });

    test('is offered what would do something', () {
      List<StackVerb> offered(List<ManagedContainer> containers) =>
          foldStacks(const [
            ReportedStack(
              id: '1',
              name: 'media',
              condition: StackCondition.stopped,
              verbs: _every,
            ),
          ], containers).single.offeredVerbs;

      expect(offered(const []), [StackVerb.start, StackVerb.update]);
      expect(offered([_in('media', 'web', 'Up 3 days')]), [
        StackVerb.stop,
        StackVerb.restart,
        StackVerb.update,
      ]);
      // One that runs with a container stopped can be started for that one.
      expect(
        offered([
          _in('media', 'web', 'Exited (0) 1 minute ago'),
          _in('media', 'worker', 'Up 3 days'),
        ]),
        StackVerb.values,
      );
    });

    test('the short list leads with faults and ends with what is down', () {
      final stacks = foldStacks(const [], [
        _in('asleep', 'web', 'Exited (0) 1 hour ago'),
        _in('broken', 'web', 'Restarting (1) 1 second ago'),
        _in('fine', 'web', 'Up 3 days'),
        _in('half', 'web', 'Up 3 days'),
        _in('half', 'worker', 'Exited (143) 1 hour ago'),
      ]);

      expect(
        [for (final s in stacksPreview(stacks)) s.name],
        ['broken', 'fine', 'half', 'asleep'],
      );
      expect(stacksPreview(stacks, limit: 2), hasLength(2));
    });
  });

  group('the words before a command', () {
    final stack = _only([_in('media', 'web', 'Up 3 days')]);

    test('a stop says what each manager does to the containers', () {
      for (final service in containerManagers) {
        final message = stackConfirmation(
          service,
          stack,
          StackVerb.stop,
        )!.message;
        // Measured on all four: `compose down` on two, `compose stop` on two.
        final removes =
            service == ServiceKey.portainer || service == ServiceKey.arcane;
        expect(
          message.contains('removes its containers'),
          removes,
          reason: service.title,
        );
        expect(
          message.contains('stay stopped'),
          !removes,
          reason: service.title,
        );
      }
    });

    test('a start asks nothing', () {
      expect(
        stackConfirmation(ServiceKey.komodo, stack, StackVerb.start),
        isNull,
      );
      expect(
        containerConfirmation(
          ServiceKey.komodo,
          stack.containers.single,
          ContainerVerb.start,
        ),
        isNull,
      );
    });

    test('the manager\'s own container says what stopping it costs', () {
      final own = _only([
        _in('portainer', 'portainer', 'Up 5 weeks', manager: true),
      ]);
      const cost = 'Cupola cannot start it again';
      expect(
        stackConfirmation(ServiceKey.portainer, own, StackVerb.stop)!.message,
        contains(cost),
      );
      expect(
        containerConfirmation(
          ServiceKey.portainer,
          own.containers.single,
          ContainerVerb.stop,
        )!.message,
        contains(cost),
      );
      expect(
        containerConfirmation(
          ServiceKey.portainer,
          own.containers.single,
          ContainerVerb.restart,
        )!.message,
        contains('does not answer until it is back'),
      );
      expect(
        stackConfirmation(ServiceKey.portainer, stack, StackVerb.stop)!.message,
        isNot(contains(cost)),
      );
    });

    test('an update of a stopped stack says it starts it', () {
      final down = _only([_in('media', 'web', 'Exited (0) 1 hour ago')]);
      expect(
        stackConfirmation(ServiceKey.dockhand, down, StackVerb.update)!.message,
        contains('the update starts it'),
      );
    });

    test('the lines over the lists count what they hold', () {
      final containers = [
        _in('media', 'web', 'Up 3 days'),
        _in('media', 'worker', 'Exited (143) 1 hour ago'),
      ];
      expect(
        _plain(stacksSummary(foldStacks(const [], containers), host: 'nas')),
        '1 stack · 0 running · on nas',
      );
      expect(_plain(containersSummary(containers)), '2 containers · 1 up');
    });
  });
}
