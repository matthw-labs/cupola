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

  test('the verb is a word, not a field name', () {
    expect(unraidContainerVerb(UnraidDockerAction.start), 'start');
    expect(unraidContainerVerb(UnraidDockerAction.stop), 'stop');
  });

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
