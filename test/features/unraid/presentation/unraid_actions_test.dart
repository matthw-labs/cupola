import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/unraid/domain/models/unraid_models.dart';
import 'package:cupola/features/unraid/presentation/unraid_actions.dart';

/// The words a container's row and its question use.
///
/// The confirmation is the same one TrueNAS's apps ask (`Stop <name>?`, "It
/// stops serving until you start it again."), and a start asks nothing: it
/// interrupts nothing.
void main() {
  test('a stop asks, in TrueNAS\'s words with the container\'s name', () {
    final question = unraidContainerQuestion(
      UnraidDockerAction.stop,
      'immich',
    )!;
    expect(question.title, 'Stop immich?');
    expect(question.message, 'It stops serving until you start it again.');
    expect(question.confirmLabel, 'Stop container');
  });

  test('a start asks nothing', () {
    expect(unraidContainerQuestion(UnraidDockerAction.start, 'immich'), isNull);
  });

  test('the offered verb follows whether the container is up', () {
    UnraidDockerContainer container(
      String status, {
      String state = 'RUNNING',
    }) => UnraidDockerContainer.fromJson({
      'id': 'abc',
      'names': ['/plex'],
      'state': state,
      'status': status,
      'autoStart': true,
    });
    // Up and healthy, and up but sick: both stop.
    expect(
      unraidContainerOfferedAction(container('Up 3 days')),
      UnraidDockerAction.stop,
    );
    expect(
      unraidContainerOfferedAction(container('Up 20 minutes (unhealthy)')),
      UnraidDockerAction.stop,
    );
    // Paused is held, and the floor API has no unpause to offer instead.
    expect(
      unraidContainerOfferedAction(container('Up 2 hours (Paused)')),
      isNull,
    );
    // Down states start, restarting included (today's behaviour, kept).
    expect(
      unraidContainerOfferedAction(
        container('Exited (0) 2 days ago', state: 'EXITED'),
      ),
      UnraidDockerAction.start,
    );
    expect(
      unraidContainerOfferedAction(
        container('Restarting (1) 5 seconds ago', state: 'EXITED'),
      ),
      UnraidDockerAction.start,
    );
  });

  test('the verb is a word, not a field name', () {
    expect(unraidContainerVerb(UnraidDockerAction.start), 'start');
    expect(unraidContainerVerb(UnraidDockerAction.stop), 'stop');
  });

  test(
    'a second write under one key is dropped while the first is out',
    () async {
      final gate = Completer<void>();
      var runs = 0;
      Future<void> write() async {
        runs++;
        await gate.future;
      }

      final first = guardedUnraidWrite('container:a1', write);
      // The first claim is taken synchronously; both of these are dropped.
      unawaited(guardedUnraidWrite('container:a1', write));
      // A different row is its own claim and runs.
      unawaited(guardedUnraidWrite('container:b2', write));
      expect(runs, 2);

      gate.complete();
      await first;
      // Settled, so the row takes a write again.
      await guardedUnraidWrite('container:a1', write);
      expect(runs, 3);
    },
  );

  test('a parity failure leads with what could not be done, per verb', () {
    expect(
      unraidParityFailure(UnraidParityAction.start),
      'Could not start the parity check.',
    );
    expect(
      unraidParityFailure(UnraidParityAction.pause),
      'Could not pause the parity check.',
    );
    expect(
      unraidParityFailure(UnraidParityAction.resume),
      'Could not resume the parity check.',
    );
    expect(
      unraidParityFailure(UnraidParityAction.cancel),
      'Could not cancel the parity check.',
    );
  });
}
