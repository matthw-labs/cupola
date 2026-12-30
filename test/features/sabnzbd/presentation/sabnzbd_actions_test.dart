import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/features/sabnzbd/data/sabnzbd_client.dart';
import 'package:cupola/features/sabnzbd/presentation/sabnzbd_actions.dart';
import 'package:cupola/features/sabnzbd/presentation/sabnzbd_provider.dart';

import '../../../test_helpers/capturing_http_adapter.dart';

void main() {
  testWidgets('a selection SABnzbd acted on none of is a no: not said to have '
      'gone through, and not sent again', (tester) async {
    final dio = Dio(BaseOptions(baseUrl: 'https://sab.local'))
      ..httpClientAdapter = CapturingHttpAdapter(response: const {});
    final client = SabnzbdClient(
      url: 'https://sab.local',
      apiKey: 'SECRET',
      dio: dio,
    );
    List<String>? acted;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sabnzbdClientProvider.overrideWith((ref) => client)],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () async => acted = await runSabnzbdBulkAction(
                  context,
                  ref,
                  action: (_) async => const [],
                  requestedIds: const ['a', 'b'],
                  successMessage: 'Jobs paused',
                  partialMessage: (done, asked) => '$done of $asked paused',
                  failureMessage: 'Could not pause the jobs',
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

    expect(acted, isEmpty);
    expect(find.textContaining('Could not pause the jobs'), findsOneWidget);
    expect(find.textContaining('may still have gone through'), findsNothing);
    expect(find.widgetWithText(SnackBarAction, 'Retry'), findsNothing);
  });
}
