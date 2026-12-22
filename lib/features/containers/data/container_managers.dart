import 'package:cupola/features/containers/data/arcane_client.dart';
import 'package:cupola/features/containers/data/container_manager_client.dart';
import 'package:cupola/features/containers/data/dockhand_client.dart';
import 'package:cupola/features/containers/data/komodo_client.dart';
import 'package:cupola/features/containers/data/portainer_client.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// Opens the client that speaks [service]'s dialect.
///
/// The one place a container manager's client is chosen: the rooms, the
/// connection test and the Stack's probe all come through here, each with the
/// address, the pin and the access of its own route.
///
/// [username] is the first half of a pair, which only Komodo has.
ContainerManagerClient openContainerManager(
  ServiceKey service, {
  required String url,
  required String secret,
  required String username,
  required String? pin,
  required Map<String, String> accessHeaders,
  ServiceKey? onlyAtHome,
}) => switch (service) {
  ServiceKey.portainer => PortainerClient(
    baseUrl: url,
    apiKey: secret,
    pinnedCertFingerprint: pin,
    accessHeaders: accessHeaders,
    onlyAtHome: onlyAtHome,
  ),
  ServiceKey.dockhand => DockhandClient(
    baseUrl: url,
    apiKey: secret,
    pinnedCertFingerprint: pin,
    accessHeaders: accessHeaders,
    onlyAtHome: onlyAtHome,
  ),
  ServiceKey.komodo => KomodoClient(
    baseUrl: url,
    key: username,
    secret: secret,
    pinnedCertFingerprint: pin,
    accessHeaders: accessHeaders,
    onlyAtHome: onlyAtHome,
  ),
  ServiceKey.arcane => ArcaneClient(
    baseUrl: url,
    apiKey: secret,
    pinnedCertFingerprint: pin,
    accessHeaders: accessHeaders,
    onlyAtHome: onlyAtHome,
  ),
  _ => throw ArgumentError.value(service, 'service', 'manages no containers'),
};
