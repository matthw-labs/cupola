import 'package:cupola/features/unraid/domain/models/unraid_models.dart';
import 'package:cupola/features/unraid/presentation/unraid_provider.dart';

/// The Docker list as a test answers it.
///
/// [unraidDockerProvider] is a notifier, not a `FutureProvider`, because a start
/// or a stop redraws its row from the mutation's reply (`UnraidDockerNotifier.
/// replace`). A test that only needs a list therefore overrides the notifier:
///
/// ```dart
/// unraidDockerProvider.overrideWith(
///   () => ScriptedUnraidContainers(() async => [container]),
/// )
/// ```
class ScriptedUnraidContainers extends UnraidDockerNotifier {
  ScriptedUnraidContainers(this.answer);

  /// What the read answers, or the failure it throws.
  final Future<List<UnraidDockerContainer>> Function() answer;

  @override
  Future<List<UnraidDockerContainer>> build() => answer();
}
