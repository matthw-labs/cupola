import 'package:flutter/foundation.dart';

import 'package:cupola/core/status/media_status.dart';

/// One Docker host a container manager looks after.
///
/// Every manager has the idea and none agrees on the word: Portainer and
/// Dockhand say environment, Arcane says environment up to 2.x and agent from
/// 3.0, Komodo says server. In Cupola it is a **host**, the machine the
/// containers run on, and the app-bar lens picks one, as Dockge's picks an
/// agent (decision 41).
@immutable
class ContainerHost {
  const ContainerHost({required this.id, required this.name, this.answering});

  /// The manager's own id, as a string whatever it is on the wire.
  final String id;

  final String name;

  /// Whether the manager reaches the host: the manager's word, not ours. Null
  /// where its list does not say (Dockhand's), which is not a yes.
  final bool? answering;

  /// Red is a host that did not answer its manager, the one case of silence
  /// here.
  StatusTone get tone => switch (answering) {
    true => StatusTone.success,
    false => StatusTone.error,
    null => StatusTone.neutral,
  };

  @override
  bool operator ==(Object other) =>
      other is ContainerHost &&
      other.id == id &&
      other.name == name &&
      other.answering == answering;

  @override
  int get hashCode => Object.hash(id, name, answering);

  @override
  String toString() => 'ContainerHost($id, $name)';
}
