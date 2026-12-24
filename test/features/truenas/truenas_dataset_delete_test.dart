import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/features/truenas/data/dataset_api.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/domain/models/dataset.dart';
import 'package:cupola/features/truenas/presentation/datasets/truenas_dataset_actions.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';

const _recursive = 'Delete child datasets recursively';

const _media = TrueNasDataset(
  id: 'tank/media',
  name: 'tank/media',
  pool: 'tank',
  type: 'FILESYSTEM',
);

/// A socket that is never opened: the fake answers the one read the flow asks.
class _NoWire extends TrueNasWsClient {
  _NoWire() : super(baseUrl: 'https://nas.local', apiKey: 'key');
}

/// Answers [hasChildDatasets] with [answer], or throws it when it is an
/// exception, and records which ids were asked.
class _FakeDatasetApi extends TrueNasDatasetApi {
  _FakeDatasetApi(this.answer) : super(_NoWire());

  final Object answer;
  final List<String> asked = [];

  @override
  Future<bool> hasChildDatasets(String id) async {
    asked.add(id);
    if (answer is Exception) throw answer;
    return answer as bool;
  }
}

/// Opens the delete flow for [_media] and waits for its dialog.
Future<void> _openDelete(WidgetTester tester, _FakeDatasetApi api) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [truenasDatasetApiProvider.overrideWithValue(api)],
      child: MaterialApp(
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => deleteDatasetFlow(context, ref, _media),
              child: const Text('Delete'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Delete'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the recursive option is offered when the check finds children', (
    tester,
  ) async {
    final api = _FakeDatasetApi(true);
    await _openDelete(tester, api);

    expect(api.asked, ['tank/media']);
    expect(find.text(_recursive), findsOneWidget);
  });

  testWidgets('no recursive option when the check finds no children', (
    tester,
  ) async {
    final api = _FakeDatasetApi(false);
    await _openDelete(tester, api);

    expect(api.asked, ['tank/media']);
    expect(find.text(_recursive), findsNothing);
  });

  testWidgets(
    'a failed check says so and opens no dialog, rather than offering a '
    'delete without the recursive option',
    (tester) async {
      final api = _FakeDatasetApi(Exception('no reply'));
      await _openDelete(tester, api);

      expect(api.asked, ['tank/media']);
      expect(find.text(_recursive), findsNothing);
      expect(find.text('Delete media?'), findsNothing);
      expect(find.text('Could not check for child datasets'), findsOneWidget);
    },
  );

  group('an edit sends only what changed', () {
    const docs = TrueNasDataset(
      id: 'tank/docs',
      name: 'tank/docs',
      pool: 'tank',
      type: 'FILESYSTEM',
      comments: 'papers',
      compression: 'lz4',
    );

    test('an inherited compression is not sent back with a new comment', () {
      expect(
        truenasDatasetPatch(docs, comments: 'letters', compression: 'LZ4'),
        {'comments': 'letters'},
      );
    });

    test('an emptied comment is taken off', () {
      expect(truenasDatasetPatch(docs, comments: null, compression: 'lz4'), {
        'comments': '',
      });
    });

    test('nothing changed, nothing sent', () {
      expect(
        truenasDatasetPatch(docs, comments: 'papers', compression: 'lz4'),
        isEmpty,
      );
      expect(
        truenasDatasetPatch(_media, comments: null, compression: null),
        isEmpty,
      );
    });
  });
}
