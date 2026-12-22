import 'package:dio/dio.dart';

import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/core/network/write_outcome.dart';
import 'package:cupola/core/utils/log_line.dart';
import 'package:cupola/features/containers/domain/models/container_host.dart';
import 'package:cupola/features/containers/domain/models/managed_container.dart';
import 'package:cupola/features/containers/domain/models/managed_stack.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// How long a command may take before we stop waiting for its answer.
///
/// Docker gives each container ten seconds to stop, and an update downloads
/// images first: under the default fifteen seconds a stop of two containers
/// already reads as a failure. The managers answer when the work is done.
const Duration kContainerCommandTimeout = Duration(minutes: 10);

/// How many lines of a log one read asks for.
const int kContainerLogLines = 300;

/// The manager answered that a command did not work, with its own reason.
///
/// Dockhand, Komodo and Arcane say so inside a 200, so nothing about the HTTP
/// answer shows it. It is a [ServiceRefusedWrite]: the manager answered, so the
/// page does not have to guess whether it went through.
class ContainerCommandFailed
    implements
        Exception,
        HasFailureReason,
        HasFailureDetail,
        ServiceRefusedWrite {
  ContainerCommandFailed(String? said) : failureDetail = _lastSentence(said);

  @override
  ServiceFailureReason get reason => ServiceFailureReason.unknown;

  @override
  final String failureDetail;

  @override
  String toString() => 'ContainerCommandFailed';
}

/// The manager is up and one of its Docker hosts is not answering it.
///
/// Said of the host, never of the connection: the manager replied, and it is
/// the machine behind it that is off.
class ContainerHostUnanswered
    implements Exception, HasFailureReason, HasFailureDetail {
  const ContainerHostUnanswered(this.service, this.host);

  final ServiceKey service;

  /// The host's name, or null when only its id is known.
  final String? host;

  @override
  ServiceFailureReason get reason => ServiceFailureReason.unknown;

  @override
  String get failureDetail =>
      '${service.title} answered, and it cannot reach '
      '${host ?? 'this Docker host'}.';

  @override
  String toString() => 'ContainerHostUnanswered(${service.name})';
}

/// The last line a tool printed that says something: Docker writes its
/// progress first and the reason last. Cut to what a message can hold.
String _lastSentence(String? said) {
  final lines = [
    for (final line in (said ?? '').split('\n'))
      if (line.trim().isNotEmpty) line.trim(),
  ];
  if (lines.isEmpty) return '';
  final last = lines.last;
  return last.length <= 240 ? last : '${last.substring(0, 239)}…';
}

/// What Cupola asks of a container manager, whichever it is.
///
/// Portainer, Dockhand, Komodo and Arcane do the same job through four APIs
/// that share nothing but Docker underneath. Each has a client that speaks its
/// dialect and answers in these models, so the rooms, the actions and the
/// tests above are written once.
///
/// Reads throw on a transport failure and on a body that is not what the route
/// answers. A command returns once the manager says it is done, except
/// Portainer's update, which it runs after answering
/// ([StackCondition.deploying] says so meanwhile).
abstract class ContainerManagerClient {
  ServiceKey get service;

  /// The manager's version, null when it does not say. Fails with a wrong
  /// address when what answered is not this manager.
  Future<String?> getVersion();

  /// The Docker hosts it looks after, in its own order. This is also the read
  /// that proves the key: every manager refuses it without one.
  Future<List<ContainerHost>> getHosts();

  /// The stacks and the containers of one host.
  Future<ContainerSnapshot> getSnapshot(String hostId);

  /// The Compose file of a stack the manager created, null when it holds none.
  Future<String?> getCompose(String hostId, String stackId);

  Future<void> runStack(String hostId, ManagedStack stack, StackVerb verb);

  Future<void> runContainer(
    String hostId,
    ContainerRef container,
    ContainerVerb verb,
  );

  /// The newest lines of a container's log, oldest first.
  Future<List<LogLine>> getLog(
    String hostId,
    ContainerRef container, {
    int lines = kContainerLogLines,
  });

  void close();
}

extension ContainerByName on ContainerManagerClient {
  /// Runs [ask] on [container], and once more on the one that took its place.
  ///
  /// An update gives a container a new id under its old name, and Portainer
  /// answers an update before it has done it, so the id a row was drawn with
  /// can be gone by the time the row is tapped. When [ask] fails and the host
  /// has another container by that name, the first never reached one, so asking
  /// again repeats nothing.
  ///
  /// Every other failure is the one [ask] had. With no container by that name
  /// left, [whenGone] answers when there is one.
  Future<T> followingUpdates<T>(
    String hostId,
    ContainerRef container,
    Future<T> Function(ContainerRef now) ask, {
    T Function()? whenGone,
  }) async {
    try {
      return await ask(container);
    } catch (error, trace) {
      final ManagedContainer? now;
      try {
        now = (await getSnapshot(hostId)).container(container.name);
      } catch (_) {
        // The host does not answer either. What was asked for failed first.
        Error.throwWithStackTrace(error, trace);
      }
      if (now == null && whenGone != null) return whenGone();
      if (now == null || now.id == container.id) rethrow;
      return ask(now.ref);
    }
  }
}

extension ContainerManagerCheck on ContainerManagerClient {
  /// Who answers, then whether it takes the key, and its version: what the
  /// connection test and the Stack's probe ask.
  ///
  /// Both halves, in this order. Three of the four say their version to
  /// anybody, so on its own it would read a wrong key as answering; and a list
  /// of hosts from another service's address would only read as empty.
  Future<String?> checkCredentialAndVersion() async {
    final version = await getVersion();
    await getHosts();
    return version;
  }
}

/// Fails with [ContainerCommandFailed] when a manager refuses a command with a
/// status and a reason of its own (`{"message": "Unable to start stack",
/// "details": "Stack deployment is already in progress"}`), and passes every
/// other failure on as it is.
///
/// A refused key stays a refused key, and a 5xx with no reason stays a server
/// error: only an answer that says why becomes one.
Future<T> withRefusalReason<T>(
  Future<T> Function() run, {
  required String? Function(Object? body) reasonOf,
}) async {
  try {
    return await run();
  } on DioException catch (error) {
    final status = error.response?.statusCode ?? 0;
    if (status < 400 || status == 401 || status == 403) rethrow;
    if (error.error is HasFailureReason) rethrow;
    final reason = reasonOf(error.response?.data);
    if (reason == null) rethrow;
    throw ContainerCommandFailed(reason);
  }
}

/// Whether a container runs one of [images], whatever registry and tag it was
/// pulled by. Finds the manager among the containers it manages.
bool runsImage(String image, Set<String> images) {
  final bare = image.toLowerCase().split('@').first;
  final slash = bare.lastIndexOf('/');
  final colon = bare.indexOf(':', slash < 0 ? 0 : slash);
  final path = colon < 0 ? bare : bare.substring(0, colon);
  return images.any((known) => path == known || path.endsWith('/$known'));
}
