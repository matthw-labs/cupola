import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/models/media_preview.dart';
import 'package:cupola/features/discover/presentation/catalog_providers.dart';
import 'package:cupola/features/discover/presentation/discover_atrium.dart';

void main() {
  testWidgets('the Discover pull holds the spinner until its reads answer', (
    tester,
  ) async {
    final trending = Completer<List<MediaPreview>>();
    final container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        atriumTrendingProvider.overrideWith((ref) => trending.future),
      ],
    );
    addTearDown(container.dispose);

    var answered = false;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () =>
                  DiscoverAtrium.refresh(ref).then((_) => answered = true),
              child: const Text('Pull'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Pull'));
    await tester.pump(const Duration(seconds: 2));
    expect(
      answered,
      isFalse,
      reason: 'the spinner must not retract before the trending read answers',
    );

    trending.complete(const []);
    await tester.pump();
    await tester.pump();
    expect(answered, isTrue);
  });
}
