import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/prowlarr/data/prowlarr_service.dart';
import 'package:cupola/features/prowlarr/domain/models/prowlarr_models.dart';
import 'package:cupola/features/prowlarr/presentation/prowlarr_indexer_actions.dart';
import 'package:cupola/features/prowlarr/presentation/prowlarr_provider.dart';

void main() {
  testWidgets('a test run that outlives its page still re-reads the health '
      'without raising', (tester) async {
    final answer = Completer<List<ProwlarrTestResult>>();
    final service = _TestingProwlarr(answer.future);

    await tester.pumpWidget(_page(service, const _TestButton()));
    await tester.tap(find.text('Test all'));
    await tester.pump();

    // The person leaves Indexers while the server is still testing.
    await tester.pumpWidget(_page(service, const Text('elsewhere')));
    answer.complete(const []);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('elsewhere'), findsOneWidget);
  });
}

ProviderScope _page(_TestingProwlarr service, Widget child) => ProviderScope(
  overrides: [prowlarrServiceProvider.overrideWithValue(service)],
  child: MaterialApp(
    home: Scaffold(body: Center(child: child)),
  ),
);

class _TestButton extends ConsumerWidget {
  const _TestButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) => TextButton(
    onPressed: () => testAllIndexersFlow(context, ref),
    child: const Text('Test all'),
  );
}

/// Answers one call to [testAllIndexers] when the test lets it.
class _TestingProwlarr implements ProwlarrService {
  _TestingProwlarr(this._answer);

  final Future<List<ProwlarrTestResult>> _answer;

  @override
  Future<List<ProwlarrTestResult>> testAllIndexers() => _answer;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
