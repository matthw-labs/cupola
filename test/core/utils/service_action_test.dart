import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderBase, ProviderOrFamily;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:cupola/core/capability/capability_copy.dart';
import 'package:cupola/core/capability/capability_scope.dart';
import 'package:cupola/core/network/write_outcome.dart';
import 'package:cupola/core/utils/service_action.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../../test_helpers/settings_scope.dart';

const _copy = CapabilityCopy(
  service: ServiceKey.unraid,
  answered: 'This Unraid key can read.',
  scope: 'write access to VMs',
  hint: 'requires a key that can write VMs',
);

const _target = CapabilityTarget(connectionId: 'unraid', copy: _copy);

DioException _status(int code) {
  final request = RequestOptions(path: '/graphql');
  return DioException(
    requestOptions: request,
    response: Response(requestOptions: request, statusCode: code),
    type: DioExceptionType.badResponse,
  );
}

/// A request that never reached the service: nothing was written, so it may be
/// sent again.
DioException _unreached() {
  final request = RequestOptions(path: '/graphql');
  return DioException(
    requestOptions: request,
    type: DioExceptionType.connectionTimeout,
  );
}

/// A request that went out and never answered in time: the write may have
/// landed.
DioException _timedOut() {
  final request = RequestOptions(path: '/graphql');
  return DioException(
    requestOptions: request,
    type: DioExceptionType.receiveTimeout,
  );
}

/// A no the service wrote in the body of a 200, as Deluge and Transmission do.
class _RefusedInA200 implements Exception, HasServiceRefusal {
  const _RefusedInA200();

  @override
  bool get refusedByService => true;
}

/// Pumps a button that runs [error] through [runServiceAction], under a
/// router so the fix action has somewhere to land. With [action], the button
/// runs that instead. [invalidate] goes to the action, and [watch] is read by
/// the button, so a test can see whether the page re-read it.
Future<(ProviderContainer, GoRouter)> _pump(
  WidgetTester tester, {
  Object? error,
  Future<void> Function()? action,
  String? successMessage,
  CapabilityTarget? capability,
  List<ProviderOrFamily> invalidate = const [],
  ProviderBase<Object?>? watch,
}) async {
  final container = ProviderContainer(
    overrides: await settingsScopeOverrides(
      configured: const [ServiceKey.unraid],
    ),
  );
  addTearDown(container.dispose);

  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => Scaffold(
          body: Consumer(
            builder: (context, ref, _) {
              if (watch != null) ref.watch(watch);
              return TextButton(
                onPressed: () => runServiceAction(
                  context,
                  ref,
                  action: action ?? () async => throw error!,
                  successMessage: successMessage,
                  failureMessage: 'Could not start the VM',
                  capability: capability,
                  invalidate: invalidate,
                ),
                child: const Text('Start'),
              );
            },
          ),
        ),
      ),
      GoRoute(
        path: '/settings/service/:service',
        builder: (context, state) => const Scaffold(body: Text('settings')),
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.tap(find.text('Start'));
  // Past the toast's entrance, so its action is where a finger would find it.
  await tester.pumpAndSettle();
  return (container, router);
}

void main() {
  testWidgets('a refusal marks the connection and offers the fix', (
    tester,
  ) async {
    final (container, router) = await _pump(
      tester,
      error: _status(403),
      capability: _target,
    );

    expect(
      container.read(capabilityScopeProvider)['unraid'],
      const CapabilityGrant.refused(),
    );
    expect(find.text(_copy.refusal), findsOneWidget);
    // Not the failure toast: nothing broke.
    expect(find.textContaining('Could not start the VM'), findsNothing);

    await tester.tap(find.widgetWithText(SnackBarAction, 'Update the key'));
    await tester.pumpAndSettle();
    expect(router.state.uri.toString(), '/settings/service/unraid?i=unraid');
  });

  testWidgets('a 401 marks nothing and reads as a failure', (tester) async {
    final (container, _) = await _pump(
      tester,
      error: _status(401),
      capability: _target,
    );

    expect(container.read(capabilityScopeProvider), isEmpty);
    expect(find.textContaining('Could not start the VM'), findsOneWidget);
    expect(find.widgetWithText(SnackBarAction, 'Update the key'), findsNothing);
    // The same key is refused again: no Retry.
    expect(find.widgetWithText(SnackBarAction, 'Retry'), findsNothing);
  });

  group('Retry', () {
    /// A write that fails with [first] once, then goes through.
    Future<void> Function() failingOnce(Object first, List<int> calls) =>
        () async {
          calls.add(calls.length);
          if (calls.length == 1) throw first;
        };

    testWidgets('a write that never reached the service is asked again, and '
        'says so', (tester) async {
      final calls = <int>[];
      await _pump(
        tester,
        action: failingOnce(_unreached(), calls),
        successMessage: 'VM started',
      );
      expect(find.textContaining('Could not start the VM'), findsOneWidget);

      await tester.tap(find.widgetWithText(SnackBarAction, 'Retry'));
      await tester.pumpAndSettle();

      expect(calls, hasLength(2));
      expect(find.text('VM started'), findsOneWidget);
    });

    testWidgets('it still runs once the page that asked has gone', (
      tester,
    ) async {
      final calls = <int>[];
      final (_, router) = await _pump(
        tester,
        action: failingOnce(_unreached(), calls),
        successMessage: 'VM started',
      );

      router.go('/settings/service/unraid');
      await tester.pumpAndSettle();
      expect(find.text('Start'), findsNothing);

      await tester.tap(find.widgetWithText(SnackBarAction, 'Retry'));
      await tester.pumpAndSettle();

      expect(calls, hasLength(2));
      expect(find.text('VM started'), findsOneWidget);
    });

    testWidgets('a request the service turned down as made is not sent '
        'again', (tester) async {
      await _pump(tester, error: _status(400));

      expect(find.textContaining('Could not start the VM'), findsOneWidget);
      expect(find.widgetWithText(SnackBarAction, 'Retry'), findsNothing);
    });

    testWidgets('a no written in a 200 is not said to have gone through, and '
        'is not sent again', (tester) async {
      await _pump(tester, error: const _RefusedInA200());

      expect(find.textContaining('Could not start the VM'), findsOneWidget);
      expect(find.textContaining('may still have gone through'), findsNothing);
      expect(find.widgetWithText(SnackBarAction, 'Retry'), findsNothing);
    });

    testWidgets('a server error may have landed: no Retry, the page reads it '
        'again, and it says so', (tester) async {
      var reads = 0;
      final probe = Provider<Object?>((ref) => ++reads);

      await _pump(
        tester,
        error: _status(503),
        invalidate: [probe],
        watch: probe,
      );

      expect(
        find.textContaining(
          'Could not start the VM. It may still have gone through, so the '
          'page reads it again.',
        ),
        findsOneWidget,
      );
      expect(find.widgetWithText(SnackBarAction, 'Retry'), findsNothing);
      // The build, then the read the failure asked for.
      expect(reads, 2);
    });

    testWidgets('a timeout after the request went out is not sent again', (
      tester,
    ) async {
      final calls = <int>[];
      await _pump(
        tester,
        action: failingOnce(_timedOut(), calls),
        successMessage: 'VM started',
      );

      expect(find.textContaining('may still have gone through'), findsOne);
      expect(find.widgetWithText(SnackBarAction, 'Retry'), findsNothing);
      expect(calls, hasLength(1));
    });
  });

  testWidgets('without a capability a 403 is an ordinary failure', (
    tester,
  ) async {
    final (container, _) = await _pump(tester, error: _status(403));

    expect(container.read(capabilityScopeProvider), isEmpty);
    expect(find.textContaining('Could not start the VM'), findsOneWidget);
  });
}
