import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/byte_format.dart';
import 'package:cupola/core/widgets/pressable_scale.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/domain/models/dataset.dart';
import 'package:cupola/features/truenas/presentation/datasets/truenas_dataset_detail_screen.dart';
import 'package:cupola/features/truenas/presentation/datasets/truenas_dataset_providers.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';

import '../../test_helpers/capability_overrides.dart';
import '../../test_helpers/settings_scope.dart';

const _media = TrueNasDataset(
  id: 'tank/media',
  name: 'tank/media',
  pool: 'tank',
  type: 'FILESYSTEM',
  mountpoint: '/mnt/tank/media',
  usedBytes: 1980000000000,
  availableBytes: 4500000000000,
  compression: 'LZ4',
  compressionRatio: '1.02x',
  recordsize: '128K',
  dedup: 'OFF',
  comments: 'Movies and shows',
  encrypted: false,
);

const _attachments = [
  TrueNasDatasetAttachment(
    type: 'SMB Share',
    service: 'cifs',
    names: ['media'],
  ),
  TrueNasDatasetAttachment(type: 'Apps', names: ['jellyfin', 'radarr']),
];

const _stat = TrueNasFileStat(
  mode: 16888, // a directory, mode 770
  uid: 568,
  gid: 568,
  user: 'apps',
  group: 'apps',
);

Future<void> _pump(
  WidgetTester tester, {
  TrueNasDataset dataset = _media,
  Object attachments = _attachments,
  Object stat = _stat,
}) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  Future<T> answer<T>(Object value) async {
    if (value is Exception) throw value;
    return value as T;
  }

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...await settingsScopeOverrides(configured: const [ServiceKey.truenas]),
        capabilityOverride(),
        truenasVersionProvider.overrideWith((ref) async => null),
        truenasDatasetProvider.overrideWith((ref, id) async => dataset),
        truenasSnapshotsProvider.overrideWith((ref, id) async => const []),
        truenasDatasetAttachmentsProvider.overrideWith(
          (ref, id) => answer<List<TrueNasDatasetAttachment>>(attachments),
        ),
        truenasDatasetStatProvider.overrideWith(
          (ref, path) => answer<TrueNasFileStat>(stat),
        ),
      ],
      child: const MaterialApp(
        home: TrueNasDatasetDetailScreen(datasetId: 'tank/media'),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

/// The vertical position of [text], to check the order sections read in.
double _top(WidgetTester tester, String text) =>
    // "Dataset" is also the Type row's value: the section header is the first.
    tester.getTopLeft(find.text(text).first).dy;

void main() {
  testWidgets('sections read: Used by, Permissions, the dataset, Snapshots', (
    tester,
  ) async {
    await _pump(tester);

    final order = [
      'Used by',
      'Permissions',
      'Dataset',
      'Quota',
      'Encryption',
      'Compression',
      'Snapshots',
    ];
    // Quota is hidden at zero, so the test dataset has none: drop it.
    final present = order.where((t) => t != 'Quota').toList();
    for (var i = 1; i < present.length; i++) {
      expect(
        _top(tester, present[i - 1]),
        lessThan(_top(tester, present[i])),
        reason: '${present[i - 1]} reads above ${present[i]}',
      );
    }
  });

  testWidgets('the header line reads the used and available space', (
    tester,
  ) async {
    await _pump(tester);
    expect(
      find.text(
        '${formatBytes(1980000000000)} used$dotSeparator'
        '${formatBytes(4500000000000)} available',
      ),
      findsOneWidget,
    );
  });

  testWidgets('Used by names each thing in words, and an app opens its page', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.text('SMB share media'), findsOneWidget);
    expect(find.text('App jellyfin'), findsOneWidget);
    expect(find.text('App radarr'), findsOneWidget);
    // The app row is a button; the share row is plain text.
    expect(
      find.ancestor(
        of: find.text('App jellyfin'),
        matching: find.byType(PressableScale),
      ),
      findsOneWidget,
    );
    expect(
      find.ancestor(
        of: find.text('SMB share media'),
        matching: find.byType(PressableScale),
      ),
      findsNothing,
    );
  });

  testWidgets('a dataset nothing uses says so in one line', (tester) async {
    await _pump(tester, attachments: const <TrueNasDatasetAttachment>[]);
    expect(find.text('Used by'), findsOneWidget);
    expect(find.text('Nothing uses this dataset'), findsOneWidget);
  });

  testWidgets('a failed read leaves Used by out, and the page reads on', (
    tester,
  ) async {
    await _pump(tester, attachments: Exception('no reply'));
    expect(find.text('Used by'), findsNothing);
    expect(find.text('Permissions'), findsOneWidget);
    expect(find.text('Encryption'), findsOneWidget);
    expect(find.text('Snapshots'), findsOneWidget);
  });

  testWidgets('owner in mono names, access in words, and the web UI row', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.text('apps${dotSeparator}apps'), findsOneWidget);
    expect(
      find.text('Owner and group read and write; others none'),
      findsOneWidget,
    );
    expect(find.text('Edit permissions in TrueNAS'), findsOneWidget);
    final row = find.ancestor(
      of: find.text('Edit permissions in TrueNAS'),
      matching: find.byType(ConstrainedBox),
    );
    expect(tester.getSize(row.first).height, greaterThanOrEqualTo(44));
  });

  testWidgets('an access list replaces the words for the mode bits', (
    tester,
  ) async {
    await _pump(
      tester,
      stat: const TrueNasFileStat(
        mode: 16888,
        user: 'apps',
        group: 'apps',
        acl: true,
      ),
    );
    expect(find.text('Set by an access list'), findsOneWidget);
  });

  testWidgets('a failed stat leaves Permissions out', (tester) async {
    await _pump(tester, stat: Exception('no reply'));
    expect(find.text('Permissions'), findsNothing);
    expect(find.text('Used by'), findsOneWidget);
  });

  testWidgets('a volume has no mountpoint, so no Permissions', (tester) async {
    await _pump(
      tester,
      dataset: const TrueNasDataset(
        id: 'tank/vol',
        name: 'tank/vol',
        pool: 'tank',
        type: 'VOLUME',
      ),
    );
    expect(find.text('Permissions'), findsNothing);
  });

  testWidgets('encryption reads its key state in words', (tester) async {
    await _pump(
      tester,
      dataset: const TrueNasDataset(
        id: 'tank/media',
        name: 'tank/media',
        pool: 'tank',
        type: 'FILESYSTEM',
        mountpoint: '/mnt/tank/media',
        encrypted: true,
        locked: true,
      ),
    );
    expect(find.text('Encrypted${dotSeparator}locked'), findsOneWidget);
    expect(find.text('Not encrypted'), findsNothing);
  });

  testWidgets('compression and ratio read on one line', (tester) async {
    await _pump(tester);
    expect(find.text('LZ4${dotSeparator}1.02×'), findsOneWidget);
  });
}
