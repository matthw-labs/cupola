import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/api/base_arr_service.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/features/activity/domain/service_type.dart';
import 'package:cupola/features/activity/presentation/activity_provider.dart';
import 'package:cupola/features/activity/presentation/widgets/activity_actions.dart';
import 'package:cupola/features/movies/data/radarr_service.dart';

import '../../../test_helpers/fake_api_client.dart';
import '../../../test_helpers/profiles/profiles.dart';

/// Activity's write toasts say why in the classification's words, and hand
/// the failure over as the toast's cause, so the glyph beside those words
/// takes the same tone they do: red only for a Seerr that did not answer.
class _Radarr extends RadarrService {
  _Radarr({this.clientRefuses = false, this.searchFails = false})
    : super(FakeApiClient());

  final bool clientRefuses;
  final bool searchFails;

  static DioException _answered(int status) {
    final request = RequestOptions(path: '/queue/9');
    return DioException(
      requestOptions: request,
      type: DioExceptionType.badResponse,
      response: Response(requestOptions: request, statusCode: status),
    );
  }

  @override
  Future<bool> looksAgainByItself() async => !searchFails;

  @override
  Future<ArrRecordPage> getQueuePage({
    Map<String, dynamic>? queryParameters,
  }) async => const ArrRecordPage(
    records: [
      {'id': 9, 'downloadId': 'ABC', 'movieId': 7},
    ],
    total: 1,
  );

  @override
  Future<void> removeFromQueue(
    int id, {
    bool removeFromClient = true,
    bool blocklist = false,
    bool? skipRedownload,
  }) async {
    if (clientRefuses && removeFromClient) throw _answered(500);
  }

  @override
  Future<void> searchMovie(int movieId) async => throw _answered(503);
}

void main() {
  Future<String> toastAfterRetry(WidgetTester tester, _Radarr radarr) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          connectionArrServiceProvider((
            ServiceType.movies,
            '',
          )).overrideWith((ref) => radarr),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => ActivityActions.blocklistAndRetry(
                  context,
                  ref,
                  serviceType: ServiceType.movies,
                  instanceId: '',
                  recordId: 9,
                  title: 'Sintel',
                ),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Try another download'));
    await tester.pumpAndSettle();
    return tester
        .widget<Text>(
          find.descendant(
            of: find.byType(SnackBar),
            matching: find.byType(Text),
          ),
        )
        .data!;
  }

  testWidgets('another download is being looked for', (tester) async {
    expect(
      await toastAfterRetry(tester, _Radarr()),
      'Looking for another download',
    );
  });

  testWidgets('a client that will not let go: another is looked for, and the '
      'old one is still there', (tester) async {
    expect(
      await toastAfterRetry(tester, _Radarr(clientRefuses: true)),
      'Looking for another download. The download client did not remove this '
      'one, so it is still there.',
    );
  });

  testWidgets('a search that did not start is not a download that '
      'stayed', (tester) async {
    expect(
      await toastAfterRetry(tester, _Radarr(searchFails: true)),
      'This download will not be picked again, but the search for another '
      'did not start. Radarr answered with an error.',
    );
  });

  Future<(Color?, String)> toastAfterDecline(
    WidgetTester tester,
    ConfigProfile profile,
  ) async {
    final harness = await ProfileHarness.start(profile);
    await tester.pumpWidget(
      ProviderScope(
        overrides: harness.overrides,
        child: MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => ActivityActions.declineRequest(
                  context,
                  ref,
                  instanceId: WorldIds.seerr,
                  requestId: 1,
                  title: 'Sintel',
                ),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await harness.settle(tester);
    await tester.tap(find.text('Decline request'));
    await harness.settle(tester);

    final glyph = tester
        .widget<Icon>(
          find.descendant(
            of: find.byType(SnackBar),
            matching: find.byType(Icon),
          ),
        )
        .color;
    final words = tester
        .widget<Text>(
          find.descendant(
            of: find.byType(SnackBar),
            matching: find.byType(Text),
          ),
        )
        .data!;
    await harness.unmount(tester);
    return (glyph, words);
  }

  final theme = AppTheme.darkTheme();
  Color toned(StatusTone tone) => statusToneColor(
    theme.colorScheme,
    tone,
    surface: theme.snackBarTheme.backgroundColor,
  );

  testWidgets('P1, Seerr did not answer: "Seerr did not answer" in red', (
    tester,
  ) async {
    final (glyph, words) = await toastAfterDecline(
      tester,
      Profiles.p1.withBehaviour(
        WorldIds.seerr,
        ConnectionBehaviour.didNotAnswer,
      ),
    );
    expect(words, contains('Seerr did not answer'));
    expect(glyph, toned(StatusTone.error));
  });

  testWidgets('P1, Seerr refused the key: the refusal in amber', (
    tester,
  ) async {
    final (glyph, words) = await toastAfterDecline(
      tester,
      Profiles.p1.withBehaviour(WorldIds.seerr, ConnectionBehaviour.refusesKey),
    );
    expect(words, contains('Seerr answered but refused the key'));
    expect(glyph, toned(StatusTone.warning));
  });
}
