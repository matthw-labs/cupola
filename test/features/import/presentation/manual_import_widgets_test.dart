import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/byte_format.dart';
import 'package:cupola/features/import/domain/manual_import_models.dart';
import 'package:cupola/features/import/presentation/manual_import_widgets.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

void main() {
  group('manualImportConfirmMessage', () {
    test('says how the files are taken, and that it cannot be undone', () {
      expect(
        manualImportConfirmMessage(
          service: ServiceKey.sonarr,
          mode: ManualImportMode.move,
          count: 3,
          reimports: 0,
        ),
        'They are moved into the library folder. '
        'Sonarr cannot undo an import.',
      );
      expect(
        manualImportConfirmMessage(
          service: ServiceKey.radarr,
          mode: ManualImportMode.copy,
          count: 1,
          reimports: 0,
        ),
        'It is copied into the library; the original stays where it is. '
        'Radarr cannot undo an import.',
      );
      expect(
        manualImportConfirmMessage(
          service: ServiceKey.sonarr,
          mode: ManualImportMode.auto,
          count: 2,
          reimports: 0,
        ),
        'Sonarr decides whether to move or copy each one. '
        'Sonarr cannot undo an import.',
      );
    });

    test('names the re-imports, because they overwrite the library copy', () {
      expect(
        manualImportConfirmMessage(
          service: ServiceKey.sonarr,
          mode: ManualImportMode.move,
          count: 4,
          reimports: 2,
        ),
        'They are moved into the library folder. '
        '2 of them replace the files already in the library. '
        'Sonarr cannot undo an import.',
      );
      expect(
        manualImportConfirmMessage(
          service: ServiceKey.sonarr,
          mode: ManualImportMode.move,
          count: 1,
          reimports: 1,
        ),
        contains('It replaces the file already in the library.'),
      );
    });
  });

  group('formatImportBytes', () {
    test('keeps the "no size reported" sentinel', () {
      expect(formatImportBytes(0), 'Unknown size');
      expect(formatImportBytes(-1), 'Unknown size');
    });

    test('renders every rung through the shared ladder', () {
      // The point of the test is the agreement, not the strings: manual import
      // used to carry its own ladder (`unit <= 1 ? 0 : 1` decimals, no rung
      // above TB), so a file that read "5.0 GB" while being imported read
      // "5.00 GB" in the qBittorrent list it landed in.
      for (final size in const [
        512,
        1024,
        1023 * 1024,
        5 * 1024 * 1024,
        5 * 1024 * 1024 * 1024,
        2199023255552,
      ]) {
        expect(formatImportBytes(size), formatBytes(size));
      }

      expect(formatImportBytes(512), '512\u00A0B');
      expect(formatImportBytes(5 * 1024 * 1024 * 1024), '5.0\u00A0GB');
      expect(formatImportBytes(2199023255552), '2.0\u00A0TB');
    });
  });

  group('manualImportSelectionSummary', () {
    String summary({
      int selected = 3,
      int reimports = 0,
      int needingIdentity = 0,
      int selectedBytes = 0,
    }) {
      return manualImportSelectionSummary(
        selected: selected,
        reimports: reimports,
        needingIdentity: needingIdentity,
        selectedBytes: selectedBytes,
      );
    }

    test('names the selection without a denominator', () {
      // The fraction lives in the Review header; the foot says what the
      // selection spends, so "1 of 4" never appears twice on one screen.
      expect(summary(selected: 1, selectedBytes: 1024), isNot(contains('of')));
      expect(
        summary(selected: 1, selectedBytes: 1024),
        startsWith('1 selected'),
      );
    });

    test('an empty selection reads Nothing selected and nothing else', () {
      expect(
        summary(selected: 0, reimports: 2, needingIdentity: 1),
        'Nothing selected',
      );
    });

    test('each optional segment appears exactly when its figure is real', () {
      final line = summary(
        selected: 4,
        reimports: 1,
        needingIdentity: 1,
        selectedBytes: 1024,
      );
      expect(line.split('\u00A0\u00b7 '), [
        '4 selected',
        '1 re-import',
        '1 needs an identity',
        '1.0\u00A0KB',
      ]);
    });

    test('a zero re-import or identity count is never printed', () {
      expect(
        summary(selected: 2, selectedBytes: 1024),
        isNot(contains('re-import')),
      );
      expect(
        summary(selected: 2, selectedBytes: 1024),
        isNot(contains('identity')),
      );
    });

    test('the plural follows the figure on both counts', () {
      final line = summary(reimports: 2, needingIdentity: 2);
      expect(line, contains('2 re-imports'));
      expect(line, contains('2 need an identity'));
    });

    test('a selection whose sizes nobody reported is not zero bytes', () {
      // The sentinel rather than "0 B": a count the service never answered is
      // not an empty one, and "0 B" would say the import moves nothing.
      expect(summary(selected: 2, selectedBytes: 0), contains('Unknown size'));
    });
  });

  testWidgets('manual import back control has a named action', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme(),
        home: ManualImportFrame(
          service: ServiceKey.radarr,
          title: manualImportTitle,
          subtitle: 'Locate',
          child: const SizedBox.shrink(),
        ),
      ),
    );

    final semanticsHandle = tester.ensureSemantics();
    final back = find.bySemanticsLabel('Back');
    expect(back, findsOneWidget);
    final semantics = tester.getSemantics(back).getSemanticsData();
    expect(semantics.flagsCollection.isButton, isTrue);
    expect(semantics.hasAction(SemanticsAction.tap), isTrue);
    semanticsHandle.dispose();
  });
}
