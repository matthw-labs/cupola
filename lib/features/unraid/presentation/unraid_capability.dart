/// What an Unraid API key may change, and the sentences that say so.
///
/// Cupola writes four Unraid resources: VMs (start, stop, resume, reboot, force
/// stop), containers (start, stop), the array (a parity check's start, pause,
/// resume and cancel) and notifications (archive, one or all). An `ADMIN` key
/// writes all four. Any other key writes a resource only if its **explicit**
/// permissions grant an `_ANY` write action on it: the roles `VIEWER`, `CONNECT`
/// and `GUEST` imply none. A write the key may not make is refused as a GraphQL
/// `FORBIDDEN` error on HTTP 200.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/capability/capability_copy.dart';
import 'package:cupola/core/capability/capability_scope.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/unraid/domain/models/unraid_models.dart';
import 'package:cupola/features/unraid/presentation/unraid_provider.dart';

/// The resources Cupola writes, by their capability key.
///
/// Shares are deliberately absent: the SDL declares the resource and the probe
/// parses it ([UnraidResource.share]), but nothing in this app writes a share
/// yet, so a page gated on one would dim a control that does not exist.
const unraidGatedResources = {
  UnraidResource.vms,
  UnraidResource.notifications,
  UnraidResource.array,
  UnraidResource.docker,
};

/// Asks Unraid what the key saved for [connectionId] may change:
/// `query { me { roles permissions { resource actions } } }`.
///
/// Watches the connection's client, so a new key re-asks.
Future<CapabilityGrant> probeUnraidCapability(
  Ref ref,
  String connectionId,
) async {
  try {
    final capabilities = await ref
        .watch(unraidClientForProvider(connectionId))
        .getCapabilities();
    return unraidGrantFor(capabilities);
  } catch (_) {
    // A transport error, a bad key (`UNAUTHENTICATED`, which the connection's
    // own health path reports) or a server too old to carry `me`.
    return const CapabilityGrant.unanswered();
  }
}

/// The grant [capabilities] carry, over the resources Cupola writes.
CapabilityGrant unraidGrantFor(UnraidCapabilities capabilities) {
  if (!capabilities.answered) return const CapabilityGrant.unanswered();
  if (capabilities.isAdmin) return const CapabilityGrant.readWrite();
  final writable = {
    for (final resource in unraidGatedResources)
      if (capabilities.writable.contains(resource)) resource.name,
  };
  if (writable.isEmpty) return const CapabilityGrant.readOnly();
  return CapabilityGrant.partial(writable);
}

/// The VMs page's sentences.
const unraidVmsCopy = CapabilityCopy(
  service: ServiceKey.unraid,
  answered:
      'This Unraid key can read. Starting and stopping VMs needs a key with '
      'write access to VMs.',
  scope: 'write access to VMs',
  hint: 'requires a key that can write VMs',
);

/// The Docker page's sentences.
const unraidDockerCopy = CapabilityCopy(
  service: ServiceKey.unraid,
  answered:
      'This Unraid key can read. Starting and stopping containers needs a key '
      'with write access to Docker.',
  scope: 'write access to Docker',
  hint: 'requires a key that can write Docker',
);

/// The Array page's sentences.
const unraidArrayCopy = CapabilityCopy(
  service: ServiceKey.unraid,
  answered:
      'This Unraid key can read. Running a parity check needs a key with '
      'write access to the array.',
  scope: 'write access to the array',
  hint: 'requires a key that can write the array',
);

/// The Notifications page's sentences.
const unraidNotificationsCopy = CapabilityCopy(
  service: ServiceKey.unraid,
  answered:
      'This Unraid key can read. Archiving notifications needs a key with '
      'write access to notifications.',
  scope: 'write access to notifications',
  hint: 'requires a key that can write notifications',
);
