import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/features/settings/domain/service_not_configured.dart';

/// Implemented by a failure that is the service's own answer about a write: it
/// was carried out as far as it says and did not work. Nothing is left to
/// guess, so it is never [writeMayHaveLanded].
abstract interface class ServiceRefusedWrite {}

/// Implemented by a failure whose one class says both that the service turned
/// the request down and that no answer came: the download clients (Deluge,
/// NZBGet, SABnzbd, Transmission) put a refusal in the body of a 200, so no
/// status tells the two apart.
abstract interface class HasServiceRefusal {
  /// The service read the request and answered no.
  bool get refusedByService;
}

/// Whether [error] is a request the service read and turned down as made
/// ([HasServiceRefusal]): nothing was carried out, and the same request gets
/// the same answer.
bool isServiceRefusal(Object error) => switch (unwrapFailure(error)) {
  HasServiceRefusal(:final refusedByService) => refusedByService,
  _ => false,
};

/// Whether a write that failed with [error] may nonetheless have been carried
/// out: the request was sent and nothing readable came back (a timeout after
/// the connection was made, a reply that broke off, a 5xx). A request that
/// certainly never arrived (refused, unresolved, not set up, refused by the
/// key or the address) changed nothing.
///
/// The services take no idempotency key, so before such a write is offered
/// again the app reads what the server holds.
bool writeMayHaveLanded(Object error) {
  final failure = unwrapFailure(error);
  if (failure is ServiceNotConfigured ||
      failure is ServiceRefusedWrite ||
      isServiceRefusal(error)) {
    return false;
  }
  return switch (classifyConnectionFailure(error)) {
    ServiceFailureReason.timeout ||
    ServiceFailureReason.serverError ||
    ServiceFailureReason.invalidResponse ||
    ServiceFailureReason.unknown => true,
    _ => false,
  };
}
