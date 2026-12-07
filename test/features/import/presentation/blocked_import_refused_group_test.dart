// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/features/import/domain/manual_import_models.dart';
import 'package:cupola/features/import/presentation/blocked_import_parts.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../../../test_helpers/semantics_tree.dart';

const _reason = 'Worst track match: 58.7 % vs 60 % [track title]';

const _slack =
    'Harbor Lights/Low Tide (Anniversary Edition)/CD1/01. Slack Water.flac';
const _undertow =
    'Harbor Lights/Low Tide (Anniversary Edition)/CD1/02. Undertow.flac';
const _ferry =
    'Harbor Lights/Low Tide (Anniversary Edition)/CD2 Live at the Pier/01. Last Ferry.flac';

ManualImportItem _file(String path) => ManualImportItem.fromJson({
  'path': path,
  'rejections': [
    {'reason': _reason, 'type': 'permanent'},
  ],
});

List<ManualImportItem> _threeInTwoFolders() => [
  _file(_slack),
  _file(_undertow),
  _file(_ferry),
];

BlockedImportRefusedGroup _group({
  required List<ManualImportItem> files,
  Set<String> selected = const {},
  void Function(ManualImportItem file, bool selected)? onToggle,
  void Function(List<ManualImportItem> files, bool selected)? onAll,
}) => BlockedImportRefusedGroup(
  service: ServiceKey.lidarr,
  reasons: const [_reason],
  files: files,
  selected: selected,
  onToggle: onToggle ?? (_, _) {},
  onAll: onAll ?? (_, _) {},
);

Future<void> _pump(WidgetTester tester, Widget group) {
  return tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: 390, child: group),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('draws the count, the reason once, the button and every file', (
    tester,
  ) async {
    await _pump(tester, _group(files: _threeInTwoFolders()));

    expect(find.text('3 files'), findsOneWidget);
    expect(find.text('What Lidarr says'), findsOneWidget);
    expect(find.text(_reason), findsOneWidget);
    expect(find.text('Add all'), findsOneWidget);
    expect(find.text('CD1'), findsOneWidget);
    expect(find.text('CD2 Live at the Pier'), findsOneWidget);
    expect(find.text('01. Slack Water.flac'), findsOneWidget);
    expect(find.text('02. Undertow.flac'), findsOneWidget);
    expect(find.text('01. Last Ferry.flac'), findsOneWidget);
  });

  testWidgets('Add all hands every file to onAll, to be added', (tester) async {
    final files = _threeInTwoFolders();
    final calls = <(List<ManualImportItem>, bool)>[];
    await _pump(
      tester,
      _group(
        files: files,
        onAll: (files, selected) => calls.add((files, selected)),
      ),
    );

    await tester.tap(find.text('Add all'));

    expect(calls, hasLength(1));
    expect(calls.single.$1.map((file) => file.path), files.map((f) => f.path));
    expect(calls.single.$2, isTrue);
  });

  testWidgets('with every file added the button takes them all back out', (
    tester,
  ) async {
    final files = _threeInTwoFolders();
    final calls = <(List<ManualImportItem>, bool)>[];
    await _pump(
      tester,
      _group(
        files: files,
        selected: {for (final file in files) file.path},
        onAll: (files, selected) => calls.add((files, selected)),
      ),
    );

    expect(find.text('Leave all out'), findsOneWidget);
    expect(find.text('Add all'), findsNothing);
    await tester.tap(find.text('Leave all out'));

    expect(calls, hasLength(1));
    expect(calls.single.$1, hasLength(3));
    expect(calls.single.$2, isFalse);
  });

  testWidgets('a tap on a row adds that one file', (tester) async {
    final files = _threeInTwoFolders();
    final calls = <(ManualImportItem, bool)>[];
    await _pump(
      tester,
      _group(
        files: files,
        onToggle: (file, selected) => calls.add((file, selected)),
      ),
    );

    await tester.tap(find.text('02. Undertow.flac'));

    expect(calls, hasLength(1));
    expect(calls.single.$1.path, _undertow);
    expect(calls.single.$2, isTrue);
  });

  testWidgets('files of one folder draw no folder caption', (tester) async {
    await _pump(tester, _group(files: [_file(_slack), _file(_undertow)]));

    expect(find.text('2 files'), findsOneWidget);
    expect(find.text('CD1'), findsNothing);
    expect(find.text('01. Slack Water.flac'), findsOneWidget);
    expect(find.text('02. Undertow.flac'), findsOneWidget);
  });

  testWidgets(
    'each row is a checkbox named by its file, and the button says how many',
    (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, _group(files: _threeInTwoFolders()));

      expect(
        tester.getSemantics(find.bySemanticsLabel('01. Slack Water.flac')),
        isSemantics(hasCheckedState: true, hasTapAction: true),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Add all 3 files')),
        isSemantics(hasTapAction: true),
      );
      expect(unnamedTappables(tester), isEmpty);
      handle.dispose();
    },
  );
}
