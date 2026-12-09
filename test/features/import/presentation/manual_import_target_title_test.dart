/// A flow opened from a title names that title on every station, and the
/// Review leaves files the service matched to another title unticked. Without
/// a target the flow is the one it always was.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/import/data/manual_import_service.dart';
import 'package:cupola/features/import/domain/manual_import_models.dart';
import 'package:cupola/features/import/presentation/manual_import_provider.dart';
import 'package:cupola/features/import/presentation/manual_import_review_screen.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../../../test_helpers/fake_api_client.dart';

class _FakeManualImportService extends ManualImportService {
  _FakeManualImportService(FakeApiClient client)
    : super(client: client, service: ServiceKey.radarr);
}

ProviderContainer _container(FakeApiClient client) {
  return ProviderContainer(
    overrides: [
      manualImportServiceProvider(
        ServiceKey.radarr,
      ).overrideWith((ref) => _FakeManualImportService(client)),
    ],
  );
}

const _lionKing = {'id': 42, 'title': 'The Lion King', 'year': 1994};
const _antMan = {'id': 77, 'title': 'Ant-Man and the Wasp', 'year': 2018};

Map<String, dynamic> _file(String name, Map<String, dynamic>? movie) => {
  'path': '/downloads/$name.mkv',
  'name': name,
  'size': 1000,
  'movie': ?movie,
};

/// The responses a flow opened from a title reads, in call order: root
/// folders, the download shortcuts, the browse of `/downloads`, the library
/// (its title read, which starts once the folder is chosen), then the scan.
FakeApiClient _scanClient({
  required List<Map<String, dynamic>> items,
  bool targeted = true,
}) {
  final client = FakeApiClient();
  client.getResponseQueue.addAll([
    [
      {'id': 1, 'path': '/downloads', 'accessible': true},
    ],
    {'records': <dynamic>[]},
    {'parent': null, 'directories': <dynamic>[], 'files': <dynamic>[]},
    // Only a flow with a target reads the library, for its title.
    if (targeted) const [_lionKing, _antMan],
    items,
  ]);
  return client;
}

Future<ManualImportFlowNotifier> _start(
  ProviderContainer container, {
  int? targetId = 42,
}) async {
  final notifier = container.read(manualImportFlowProvider.notifier);
  await notifier.start(
    ServiceKey.radarr,
    targetId: targetId,
    force: true,
    initialPath: '/downloads',
  );
  await notifier.loadSelectedFolderItems();
  return notifier;
}

void main() {
  group('the station subtitle', () {
    const tail = 'choose a folder to scan';

    test('names the target title when it is known', () {
      const state = ManualImportFlowState(
        service: ServiceKey.radarr,
        targetId: 42,
        targetTitle: 'The Lion King',
      );
      expect(
        manualImportStationSubtitle(state, ServiceKey.radarr, tail),
        'Radarr\u00A0· for The Lion King\u00A0· choose a folder to scan',
      );
    });

    test('is the service and the tail while the title is unknown', () {
      const state = ManualImportFlowState(
        service: ServiceKey.radarr,
        targetId: 42,
      );
      expect(
        manualImportStationSubtitle(state, ServiceKey.radarr, tail),
        'Radarr\u00A0· choose a folder to scan',
      );
    });

    test('never names a title for a flow with no target', () {
      const state = ManualImportFlowState(
        service: ServiceKey.radarr,
        targetTitle: 'The Lion King',
      );
      expect(
        manualImportStationSubtitle(state, ServiceKey.radarr, tail),
        'Radarr\u00A0· choose a folder to scan',
      );
    });
  });

  group('the flow read from a target', () {
    test('names the target once the library read answers', () async {
      final container = _container(
        _scanClient(items: [_file('The.Lion.King', _lionKing)]),
      );
      addTearDown(container.dispose);

      await _start(container);
      // The title read is not awaited by the scan; let it settle.
      await Future<void>.delayed(Duration.zero);

      expect(
        container.read(manualImportFlowProvider).targetTitle,
        'The Lion King',
      );
    });

    test('has no title for a flow with no target', () async {
      final container = _container(
        _scanClient(
          targeted: false,
          items: [_file('The.Lion.King', _lionKing)],
        ),
      );
      addTearDown(container.dispose);

      await _start(container, targetId: null);
      await Future<void>.delayed(Duration.zero);

      expect(container.read(manualImportFlowProvider).targetTitle, isNull);
    });

    test('leaves a file matched to another title unticked', () async {
      final container = _container(
        _scanClient(
          items: [
            _file('The.Lion.King', _lionKing),
            _file('Ant-Man.and.the.Wasp', _antMan),
          ],
        ),
      );
      addTearDown(container.dispose);

      await _start(container);

      final state = container.read(manualImportFlowProvider);
      expect(state.selectedPaths, {'/downloads/The.Lion.King.mkv'});
      expect(state.readyItems, hasLength(2));
    });

    test(
      'ticks a file matched to another title when there is no target',
      () async {
        final container = _container(
          _scanClient(
            targeted: false,
            items: [
              _file('The.Lion.King', _lionKing),
              _file('Ant-Man.and.the.Wasp', _antMan),
            ],
          ),
        );
        addTearDown(container.dispose);

        await _start(container, targetId: null);

        expect(container.read(manualImportFlowProvider).selectedPaths, {
          '/downloads/The.Lion.King.mkv',
          '/downloads/Ant-Man.and.the.Wasp.mkv',
        });
      },
    );
  });

  group('the note above the matched files', () {
    ManualImportFlowState stateWith(
      List<ManualImportItem> items, {
      int? targetId = 42,
      String? targetTitle = 'The Lion King',
    }) => ManualImportFlowState(
      service: ServiceKey.radarr,
      targetId: targetId,
      targetTitle: targetTitle,
      items: items,
    );

    ManualImportItem item(String name, int? movieId) =>
        ManualImportItem.fromJson(
          _file(name, movieId == null ? null : {'id': movieId, 'title': 'x'}),
        );

    test('is absent when there is no target', () {
      final state = stateWith([item('Ant', 77)], targetId: null);
      expect(manualImportTargetScopeLine(state, ServiceKey.radarr), isNull);
    });

    test('is absent when every file is for the target', () {
      final state = stateWith([item('Lion', 42), item('Lion.2', 42)]);
      expect(manualImportTargetScopeLine(state, ServiceKey.radarr), isNull);
    });

    test('counts one file for another title in the singular', () {
      final state = stateWith([item('Lion', 42), item('Ant', 77)]);
      expect(
        manualImportTargetScopeLine(state, ServiceKey.radarr),
        '1 file is for another title, so we left it unticked.',
      );
    });

    test('counts several files for other titles in the plural', () {
      final state = stateWith([
        item('Lion', 42),
        item('Ant', 77),
        item('Ant.2', 77),
      ]);
      expect(
        manualImportTargetScopeLine(state, ServiceKey.radarr),
        '2 files are for other titles, so we left them unticked.',
      );
    });

    test('says that no file is the target, with its title', () {
      final state = stateWith([item('Ant', 77)]);
      expect(
        manualImportTargetScopeLine(state, ServiceKey.radarr),
        'Radarr matched none of these files to The Lion King. '
        'A file you tick goes to the title on its row.',
      );
    });

    test('says so without a title while the title is unknown', () {
      final state = stateWith([item('Ant', 77)], targetTitle: null);
      expect(
        manualImportTargetScopeLine(state, ServiceKey.radarr),
        'Radarr matched none of these files to this title. '
        'A file you tick goes to the title on its row.',
      );
    });
  });
}
