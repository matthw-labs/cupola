import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/deluge/presentation/deluge_tab_screens.dart';
import 'package:cupola/features/deluge/presentation/widgets/deluge_label_field.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';

import '../../../test_helpers/deluge_page.dart';
import '../../../test_helpers/fake_deluge_web.dart';

const _tall = Size(420, 3200);

Finder get _numberField =>
    find.byKey(const ValueKey('deluge-session-number-field'));

/// The values one `core.set_config` wrote.
Object? _written(FakeDelugeWeb web) =>
    web.to('core.set_config').single.params.single;

void main() {
  testWidgets('neither tab asks a Deluge that is not set up', (tester) async {
    final web = delugeHolding([]);
    for (final screen in const [DelugeLabelsScreen(), DelugeSessionScreen()]) {
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [
            ...delugeOverrides(web).skip(1),
            currentSettingsProvider.overrideWith(
              (ref) => const SettingsModel(),
            ),
          ],
          child: MaterialApp(home: screen),
        ),
      );
      await tester.pump();
      expect(find.byType(NotConfiguredPlaceholder), findsOneWidget);
    }
    expect(web.calls, isEmpty);
  });

  group('Labels', () {
    testWidgets('with the plugin off, the page has its switch', (tester) async {
      final web = delugeHolding([delugeRow(1)], labels: null)
        ..on('core.get_enabled_plugins', const ['Label'])
        ..on('core.enable_plugin', true);
      await pumpDelugePage(tester, web, const DelugeLabelsScreen());
      expect(find.text('Labels are off'), findsOneWidget);

      await tester.tap(find.text('Turn on labels'));
      await tester.pumpAndSettle();

      expect(web.to('core.enable_plugin').single.params, ['Label']);
      expect(find.text('Labels are on'), findsOneWidget);
      await closeDelugePage(tester);
    });

    testWidgets('a pill filters the torrents, and one nobody wears says so', (
      tester,
    ) async {
      await pumpDelugePage(
        tester,
        delugeHolding(
          [
            delugeRow(1, more: const {'label': 'movies'}),
            delugeRow(2),
          ],
          labels: const ['movies', 'tv'],
        ),
        const DelugeLabelsScreen(),
        size: _tall,
      );
      expect(find.text('movies\u00A0· 1'), findsOneWidget);
      expect(find.text('Download 2'), findsOneWidget);

      await tester.tap(find.text('movies\u00A0· 1'));
      await tester.pumpAndSettle();
      expect(find.text('Download 1'), findsOneWidget);
      expect(find.text('Download 2'), findsNothing);

      await tester.tap(find.text('tv\u00A0· 0'));
      await tester.pumpAndSettle();
      expect(find.text('No torrents with this label'), findsOneWidget);
      await closeDelugePage(tester);
    });

    testWidgets('a new label is made as Deluge spells it, then worn', (
      tester,
    ) async {
      final web = delugeHolding([delugeRow(1)], labels: const ['movies'])
        ..on('label.get_labels', const ['movies']);
      await pumpDelugePage(
        tester,
        web,
        const DelugeLabelsScreen(),
        size: _tall,
      );

      await tester.tap(find.byKey(const ValueKey('deluge-label-edit-hash1')));
      await tester.pumpAndSettle();
      final field = find.descendant(
        of: find.byType(DelugeLabelField),
        matching: find.byType(TextField),
      );
      // A name Deluge would refuse never leaves the form.
      await tester.enterText(field, 'sci fi');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text(delugeLabelRule), findsOneWidget);
      expect(web.to('label.set_torrent'), isEmpty);

      await tester.enterText(field, 'Sci-Fi');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(web.to('label.add').single.params, ['sci-fi']);
      expect(web.to('label.set_torrent').single.params, ['hash1', 'sci-fi']);
      expect(find.text('Label updated'), findsOneWidget);
      await closeDelugePage(tester);
    });

    testWidgets('an empty label takes it away', (tester) async {
      final web = delugeHolding(
        [
          delugeRow(1, more: const {'label': 'movies'}),
        ],
        labels: const ['movies'],
      );
      await pumpDelugePage(
        tester,
        web,
        const DelugeLabelsScreen(),
        size: _tall,
      );
      await tester.tap(find.byKey(const ValueKey('deluge-label-edit-hash1')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(DelugeLabelField),
          matching: find.byType(TextField),
        ),
        '',
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(web.to('label.set_torrent').single.params, ['hash1', '']);
      expect(find.text('Label cleared'), findsOneWidget);
      await closeDelugePage(tester);
    });
  });

  group('Session', () {
    Future<FakeDelugeWeb> open(
      WidgetTester tester, [
      Map<String, Object?> config = const {},
    ]) async {
      final web = delugeHolding([], config: config);
      await pumpDelugePage(
        tester,
        web,
        const DelugeSessionScreen(),
        size: _tall,
      );
      return web;
    }

    testWidgets('the daemon\'s settings, under five headings', (tester) async {
      await open(tester);

      expect(find.text('Deluge 2.2.0'), findsOneWidget);
      expect(
        [
          for (final header in tester.widgetList<SectionHeader>(
            find.byType(SectionHeader),
          ))
            header.title,
        ],
        ['Speed', 'Connection', 'Peers', 'Queues', 'For new torrents'],
      );
      // The port in use, not one of the two it was given to choose from.
      expect(find.text('58291'), findsOneWidget);
      await closeDelugePage(tester);
    });

    testWidgets('a global limit is written in KiB/s, alone', (tester) async {
      final web = await open(tester);
      await tester.tap(find.text('Download limit'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '2000');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(_written(web), {'max_download_speed': 2000});
      await closeDelugePage(tester);
    });

    testWidgets('a port chosen by hand turns the random one off', (
      tester,
    ) async {
      final web = await open(tester);
      await tester.tap(find.text('Port'));
      await tester.pumpAndSettle();
      await tester.enterText(_numberField, '70000');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a value in range'), findsOneWidget);

      await tester.enterText(_numberField, '6881');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(_written(web), {
        'random_port': false,
        'listen_ports': [6881, 6881],
      });
      await closeDelugePage(tester);
    });

    testWidgets('a figure left empty is no limit', (tester) async {
      final web = await open(tester);
      await tester.tap(find.text('Active downloads'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(_numberField).controller!.text, '3');
      await tester.enterText(_numberField, '');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(_written(web), {'max_active_downloading': -1});
      await closeDelugePage(tester);
    });

    testWidgets('a switch writes its one setting', (tester) async {
      final web = await open(tester);
      // The other way round from Deluge's own `add_paused`.
      await tester.tap(find.text('Start added torrents'));
      await tester.pumpAndSettle();

      expect(_written(web), {'add_paused': true});
      await closeDelugePage(tester);
    });

    testWidgets('encryption is one choice, written both ways', (tester) async {
      final web = await open(tester, const {
        'enc_in_policy': 0,
        'enc_out_policy': 1,
      });
      expect(find.text('Mixed'), findsOneWidget);
      await tester.tap(find.text('Encryption'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SimpleDialogOption).first);
      await tester.pumpAndSettle();

      final written = _written(web)! as Map;
      expect(written.keys, {'enc_in_policy', 'enc_out_policy'});
      expect(written['enc_in_policy'], written['enc_out_policy']);
      await closeDelugePage(tester);
    });

    testWidgets('Remove at ratio says when it does nothing', (tester) async {
      await open(tester);
      expect(find.text('Only with Stop at ratio on'), findsOneWidget);

      await open(tester, const {'stop_seed_at_ratio': true});
      expect(find.text('The files stay on disk'), findsOneWidget);
      expect(find.text('Ratio 2.00'), findsOneWidget);
      await closeDelugePage(tester);
    });
  });
}
