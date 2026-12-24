import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/features/truenas/data/dataset_api.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/domain/models/dataset.dart';
import 'package:cupola/features/truenas/presentation/datasets/truenas_dataset_actions.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';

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

/// Answers [hasChildDatasets] and [getAttachments] with what it is given, or
/// throws it when it is an exception, and records what was deleted.
class _FakeDatasetApi extends TrueNasDatasetApi {
  _FakeDatasetApi(this.children, {this.usedBy = _share}) : super(_NoWire());

  static const _share = [
    TrueNasDatasetAttachment(type: 'SMB Share', names: ['media']),
  ];

  final Object children;
  final Object usedBy;
  final List<String> asked = [];
  final List<String> deleted = [];

  @override
  Future<bool> hasChildDatasets(String id) async {
    asked.add(id);
    if (children is Exception) throw children;
    return children as bool;
  }

  @override
  Future<List<TrueNasDatasetAttachment>> getAttachments(String dataset) async {
    if (usedBy is Exception) throw usedBy;
    return usedBy as List<TrueNasDatasetAttachment>;
  }

  @override
  Future<dynamic> deleteDataset(String id) async => deleted.add(id);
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
  testWidgets('the question names the datasets under it when it finds some', (
    tester,
  ) async {
    final api = _FakeDatasetApi(true);
    await _openDelete(tester, api);

    expect(api.asked, ['tank/media']);
    expect(find.textContaining('every dataset under it'), findsOneWidget);
    expect(find.text('Delete dataset and children'), findsOneWidget);
    expect(find.byType(Checkbox), findsNothing);
  });

  testWidgets('without children it names the snapshots and what uses it, and '
      'nothing is deleted before the answer', (tester) async {
    final api = _FakeDatasetApi(false);
    await _openDelete(tester, api);

    expect(find.textContaining('its snapshots'), findsOneWidget);
    expect(find.textContaining('dataset under it'), findsNothing);
    expect(
      find.textContaining('Also deleted: SMB share media.'),
      findsOneWidget,
    );
    expect(api.deleted, isEmpty);
  });

  testWidgets('what uses it could not be read: the question says so and still '
      'opens', (tester) async {
    final api = _FakeDatasetApi(false, usedBy: Exception('no reply'));
    await _openDelete(tester, api);

    expect(find.textContaining('Could not read what uses it'), findsOneWidget);
    expect(find.text('Delete dataset'), findsOneWidget);
  });

  testWidgets('a failed check for children says so and opens no dialog', (
    tester,
  ) async {
    final api = _FakeDatasetApi(Exception('no reply'));
    await _openDelete(tester, api);

    expect(api.asked, ['tank/media']);
    expect(find.text('Delete media?'), findsNothing);
    expect(find.text('Could not check for child datasets'), findsOneWidget);
  });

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
