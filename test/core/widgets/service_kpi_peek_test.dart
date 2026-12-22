import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/models/service_kpi.dart';
import 'package:cupola/core/widgets/service_kpi_peek.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/service_not_configured.dart';

import '../../test_helpers/reel_finders.dart';

Future<void> _pump(
  WidgetTester tester,
  AsyncValue<List<ServiceKpi>> kpis,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ServiceKpiPeek(kpis: kpis, service: ServiceKey.radarr),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  test('the hero says one of a count in the singular', () {
    expect(heroUnitForOne('streams'), 'stream');
    expect(heroUnitForOne('movies'), 'movie');
    expect(heroUnitForOne('libraries'), 'library');
    expect(heroUnitForOne('series'), 'series');
    expect(heroUnitForOne('wanted'), 'wanted');
    expect(heroUnitForOne('status'), 'status');
    expect(heroUnitForOne('config errors'), 'config error');
  });

  group('a rail whose figures could not be read', () {
    testWidgets('reads an em dash rather than vanishing', (tester) async {
      // `SizedBox.shrink()` on error makes "no figures" and "no rail"
      // the same pixels: the strip is simply gone, and a reader has no way
      // to tell a service with nothing to report from a service that could
      // not be asked. `ServiceKpi.unavailable` is the answer.
      await _pump(
        tester,
        AsyncValue.error(
          const SocketException('Connection refused'),
          StackTrace.empty,
        ),
      );

      expect(findLine(ServiceKpi.unavailableValue), findsOneWidget);
    });

    testWidgets('says why, in the card the figure would have filled', (
      tester,
    ) async {
      await _pump(
        tester,
        AsyncValue.error(
          const SocketException('Connection refused'),
          StackTrace.empty,
        ),
      );

      expect(findLineContaining('Did not answer'), findsOneWidget);
    });

    testWidgets('a refusal says it was refused, never that nothing answered', (
      tester,
    ) async {
      // P6's Plex: the header says Answering, and the rail used to say "not
      // answering" beside it about the same server.
      await _pump(
        tester,
        AsyncValue.error(
          DioException(
            requestOptions: RequestOptions(path: '/status/sessions'),
            type: DioExceptionType.badResponse,
            response: Response<dynamic>(
              requestOptions: RequestOptions(path: '/status/sessions'),
              statusCode: 401,
            ),
          ),
          StackTrace.empty,
        ),
      );

      expect(findLineContaining('Refused the key'), findsOneWidget);
      expect(findLineContaining('answer'), findsNothing);
    });

    testWidgets('announces the absence as a word, not as a dash', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        AsyncValue.error(
          const SocketException('Connection refused'),
          StackTrace.empty,
        ),
      );

      expect(find.bySemanticsLabel(RegExp('unavailable')), findsOneWidget);
      handle.dispose();
    });

    testWidgets('a service that is not configured keeps its own placeholder', (
      tester,
    ) async {
      // The one error the rail must stay out of: an unconfigured service is
      // already answered by `NotConfiguredPlaceholder` on the page below, and
      // a rail of em dashes over it would read as a fault the user has to fix
      // rather than a service they never set up.
      await _pump(
        tester,
        AsyncValue.error(
          const ServiceNotConfigured(ServiceKey.sonarr),
          StackTrace.empty,
        ),
      );

      expect(find.byType(ListView), findsNothing);
      expect(findLine(ServiceKpi.unavailableValue), findsNothing);
    });
  });

  group('the rail it already drew', () {
    testWidgets('still draws its figures', (tester) async {
      await _pump(
        tester,
        const AsyncValue.data([
          ServiceKpi(label: 'Series', value: '128', icon: Symbols.tv_rounded),
        ]),
      );

      expect(findLine('128'), findsOneWidget);
    });

    testWidgets('still collapses when a service reports no figures at all', (
      tester,
    ) async {
      await _pump(tester, const AsyncValue.data(<ServiceKpi>[]));

      expect(find.byType(ListView), findsNothing);
    });

    testWidgets('keeps its figures while a poll asks again', (tester) async {
      // A page's poll reloads the rail every few seconds. On a client that has
      // stopped answering the new read hangs until it times out, and the rail
      // used to fall back to skeleton for all of it.
      // The rail reads a provider derived from its sources, as
      // `serviceKpiProvider` does: a source asked again reloads it.
      var reads = 0;
      final again = Completer<int>();
      final source = FutureProvider<int>((ref) {
        reads++;
        return reads == 1 ? Future.value(128) : again.future;
      });
      final rail = FutureProvider<List<ServiceKpi>>((ref) async {
        final series = await ref.watch(source.future);
        return [
          ServiceKpi(
            label: 'Series',
            value: '$series',
            icon: Symbols.tv_rounded,
          ),
        ];
      });
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => ServiceKpiPeek(
                  kpis: ref.watch(rail),
                  service: ServiceKey.radarr,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(findLine('128'), findsOneWidget);

      ProviderScope.containerOf(
        tester.element(find.byType(ServiceKpiPeek)),
      ).invalidate(source);
      await tester.pump();
      await tester.pump();

      expect(reads, 2, reason: 'the second read is in flight');
      expect(findLine('128'), findsOneWidget);
      again.complete(130);
      await tester.pump();
      await tester.pump();
      expect(findLine('130'), findsOneWidget);
    });
  });
}
