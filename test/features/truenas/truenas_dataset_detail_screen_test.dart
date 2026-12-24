import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'dart:async';

import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/byte_format.dart';
import 'package:cupola/core/widgets/pressable_scale.dart';
import 'package:cupola/core/widgets/shimmer_placeholder.dart';
import 'package:cupola/features/qbittorrent/domain/models/parse_utils.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/domain/models/app.dart';
import 'package:cupola/features/truenas/domain/models/dataset.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_apps_providers.dart';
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
  List<TrueNasApp> apps = const [],
  List<TrueNasSnapshot> snapshots = const [],
  Future<TrueNasSnapshot?> Function(String id)? snapshotDetail,
  void Function()? onAppsRead,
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
        truenasSnapshotsProvider.overrideWith((ref, id) async => snapshots),
        truenasSnapshotDetailProvider.overrideWith(
          (ref, id) => (snapshotDetail ?? (_) async => null)(id),
        ),
        truenasAppsProvider.overrideWith((ref) async {
          onAppsRead?.call();
          return apps;
        }),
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
  // The apps list is read once the attachments say an app is there.
  await tester.pump();
}

/// Scrolls the page until the snapshot rows, which the lazy list builds only
/// on screen, carry [name].
Future<void> _scrollToSnapshots(WidgetTester tester, String name) =>
    tester.dragUntilVisible(
      find.text(name),
      find.byType(CustomScrollView),
      const Offset(0, -200),
    );

/// The vertical position of [text], to check the order sections read in.
double _top(WidgetTester tester, String text) =>
    // "Dataset" is also the Type row's value: the section header is the first.
    tester.getTopLeft(find.text(text).first).dy;

void main() {
  testWidgets(
    "a pool's own dataset offers no delete: it would empty the pool",
    (tester) async {
      Future<Finder> menuOf(TrueNasDataset dataset) async {
        await tester.pumpWidget(const SizedBox());
        await _pump(tester, dataset: dataset);
        await tester.tap(find.byType(PopupMenuButton<String>));
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('Edit'), findsOneWidget);
        return find.text('Delete dataset');
      }

      TrueNasDataset named(String id) => TrueNasDataset(
        id: id,
        name: id,
        pool: 'tank',
        type: 'FILESYSTEM',
        mountpoint: '/mnt/$id',
      );

      expect(await menuOf(named('tank')), findsNothing);
      expect(await menuOf(named('tank/media')), findsOneWidget);
    },
  );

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

  testWidgets(
    'Used by reads an app by its title, and the containers line once',
    (tester) async {
      await _pump(
        tester,
        attachments: const [
          TrueNasDatasetAttachment(type: 'Apps', names: ['jellyfin', 'radarr']),
          TrueNasDatasetAttachment(type: 'Virtualization', names: ['tank']),
        ],
        apps: const [
          TrueNasApp(name: 'jellyfin', title: 'Jellyfin', state: 'RUNNING'),
        ],
      );
      expect(find.text('App Jellyfin'), findsOneWidget);
      expect(find.text('App radarr'), findsOneWidget);
      expect(
        find.text('Containers and VMs keep their disks here'),
        findsOneWidget,
      );
    },
  );

  testWidgets('a snapshot row shows its name, then its used space and date', (
    tester,
  ) async {
    final detail = Completer<TrueNasSnapshot?>();
    // A past year, so the year shows whatever today is: the widget path takes
    // no `now`, and 12 Mar 2024 was a Tuesday.
    final created = DateTime(2024, 3, 12);
    await _pump(
      tester,
      snapshots: const [
        TrueNasSnapshot(
          id: 'tank/media@daily',
          name: 'daily',
          dataset: 'tank/media',
        ),
      ],
      snapshotDetail: (_) => detail.future,
    );
    await _scrollToSnapshots(tester, 'daily');
    expect(find.text('daily'), findsOneWidget);
    // The second line is a skeleton of the text's height until the read lands.
    expect(find.byType(ShimmerPlaceholder), findsOneWidget);

    detail.complete(
      TrueNasSnapshot(
        id: 'tank/media@daily',
        name: 'daily',
        dataset: 'tank/media',
        usedBytes: 1073741824,
        createdMs: created.millisecondsSinceEpoch,
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(
      find.text(
        'used ${formatSize(1073741824)}$dotSeparator'
        'Tue 12 Mar 2024',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a failed snapshot read reads used em dash, never 0', (
    tester,
  ) async {
    await _pump(
      tester,
      snapshots: const [
        TrueNasSnapshot(
          id: 'tank/media@daily',
          name: 'daily',
          dataset: 'tank/media',
        ),
      ],
      snapshotDetail: (_) async => throw Exception('no reply'),
    );
    await _scrollToSnapshots(tester, 'daily');
    expect(find.text('daily'), findsOneWidget);
    expect(find.text('used —'), findsOneWidget);
    expect(find.text('used 0 B'), findsNothing);
  });

  testWidgets('a dataset with no app never reads the apps list', (
    tester,
  ) async {
    var appReads = 0;
    await _pump(
      tester,
      attachments: const [
        TrueNasDatasetAttachment(type: 'SMB Share', names: ['media']),
      ],
      onAppsRead: () => appReads++,
    );
    expect(find.text('SMB share media'), findsOneWidget);
    expect(appReads, 0);
  });

  testWidgets('a dataset with an app reads the apps list for its titles', (
    tester,
  ) async {
    var appReads = 0;
    await _pump(tester, onAppsRead: () => appReads++);
    expect(appReads, greaterThan(0));
  });

  testWidgets('a snapshot of 0 bytes reads used 0 B, not an unknown figure', (
    tester,
  ) async {
    await _pump(
      tester,
      snapshots: const [
        TrueNasSnapshot(
          id: 'tank/media@new',
          name: 'new',
          dataset: 'tank/media',
        ),
      ],
      snapshotDetail: (_) async => const TrueNasSnapshot(
        id: 'tank/media@new',
        name: 'new',
        dataset: 'tank/media',
        usedBytes: 0,
      ),
    );
    await _scrollToSnapshots(tester, 'new');
    await tester.pump();
    expect(find.text('used ${formatBytes(0)}'), findsOneWidget);
    expect(find.text('used —'), findsNothing);
  });

  testWidgets(
    'another dataset on the same route starts at the top of its page',
    (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      // The route keys the page by its id (router.dart), so the second dataset
      // is a fresh page rather than the first one scrolled.
      final overrides = [
        ...await settingsScopeOverrides(configured: const [ServiceKey.truenas]),
        capabilityOverride(),
        truenasVersionProvider.overrideWith((ref) async => null),
        truenasDatasetProvider.overrideWith(
          (ref, id) async => TrueNasDataset(
            id: id,
            name: id,
            pool: id.split('/').first,
            type: 'FILESYSTEM',
            mountpoint: '/mnt/$id',
          ),
        ),
        truenasSnapshotsProvider.overrideWith((ref, id) async => const []),
        truenasAppsProvider.overrideWith((ref) async => const []),
        truenasDatasetAttachmentsProvider.overrideWith(
          (ref, id) async => const <TrueNasDatasetAttachment>[],
        ),
        truenasDatasetStatProvider.overrideWith((ref, path) async => _stat),
      ];
      Widget page(String id) =>
          TrueNasDatasetDetailScreen(key: ValueKey(id), datasetId: id);
      final offset = find.descendant(
        of: find.byType(CustomScrollView),
        matching: find.byType(Scrollable),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: overrides,
          child: MaterialApp(home: page('tank/media')),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
      await tester.pump();
      expect(
        tester.state<ScrollableState>(offset).position.pixels,
        greaterThan(0),
      );
      final first = tester.state<State>(
        find.byType(TrueNasDatasetDetailScreen),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: overrides,
          child: MaterialApp(home: page('backup/copies')),
        ),
      );
      await tester.pump();
      await tester.pump();
      // The page is a new State, not the first dataset's scrolled one.
      expect(
        identical(
          first,
          tester.state<State>(find.byType(TrueNasDatasetDetailScreen)),
        ),
        isFalse,
      );
      expect(tester.state<ScrollableState>(offset).position.pixels, 0);
      expect(find.text('copies'), findsWidgets);
    },
  );
}
