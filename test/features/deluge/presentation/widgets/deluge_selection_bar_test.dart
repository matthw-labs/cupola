import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/features/deluge/presentation/deluge_provider.dart';
import 'package:cupola/features/deluge/presentation/deluge_screen.dart';

import '../../../../test_helpers/deluge_page.dart';
import '../../../../test_helpers/fake_deluge_web.dart';

const _resume = ValueKey('deluge-selection-resume');
const _stop = ValueKey('deluge-selection-stop');
const _delete = ValueKey('deluge-selection-delete');
const _cancel = ValueKey('deluge-selection-cancel');

Future<FakeDelugeWeb> _selectBoth(WidgetTester tester) async {
  final web = delugeHolding([delugeRow(1), delugeRow(2)]);
  await pumpDelugePage(
    tester,
    web,
    const DelugeScreen(),
    size: const Size(420, 1400),
  );
  expect(find.byKey(_stop), findsNothing);
  // A long press begins it, and from there a tap adds.
  await tester.longPress(find.text('Download 1'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Download 2'));
  await tester.pumpAndSettle();
  return web;
}

void main() {
  testWidgets('Stop and Resume act on the whole selection in one call', (
    tester,
  ) async {
    final web = await _selectBoth(tester);

    await tester.tap(find.byKey(_stop));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    await tester.tap(find.byKey(_resume));
    await tester.pumpAndSettle();

    for (final method in ['core.pause_torrents', 'core.resume_torrents']) {
      expect(
        web.to(method).single.params.single,
        unorderedEquals(['hash1', 'hash2']),
        reason: method,
      );
    }
    await closeDelugePage(tester);
  });

  testWidgets('no row keeps its own menu while a selection is made, and '
      'Cancel gives it back', (tester) async {
    await _selectBoth(tester);
    expect(find.byType(PopupMenuButton<String>), findsNothing);

    await tester.tap(find.byKey(_cancel));
    await tester.pumpAndSettle();
    expect(find.byKey(_stop), findsNothing);
    expect(find.byType(PopupMenuButton<String>), findsNWidgets(2));
    await closeDelugePage(tester);
  });

  testWidgets('removing several counts them, and clears the selection', (
    tester,
  ) async {
    final web = await _selectBoth(tester);
    web.on('core.remove_torrents', const <Object?>[]);

    await tester.tap(find.byKey(_delete));
    await tester.pumpAndSettle();
    expect(find.text('Remove 2 torrents?'), findsOneWidget);
    await tester.tap(find.text('Remove torrents').last);
    await tester.pumpAndSettle();

    expect(web.to('core.remove_torrents').single.params, [
      unorderedEquals(['hash1', 'hash2']),
      false,
    ]);
    expect(find.text('Removed 2 torrents'), findsOneWidget);
    expect(find.byKey(_delete), findsNothing);
    await closeDelugePage(tester);
  });

  testWidgets('a torrent Deluge would not remove keeps the selection', (
    tester,
  ) async {
    final web = await _selectBoth(tester);
    web.on('core.remove_torrents', const [
      ['hash2', 'Torrent is busy'],
    ]);

    await tester.tap(find.byKey(_delete));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove torrents').last);
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Could not remove the torrents'),
      findsOneWidget,
    );
    expect(find.byKey(_delete), findsOneWidget);
    await closeDelugePage(tester);
  });

  test('the selection is the queue\'s own, by connection', () {
    expect(
      selectedDelugeHashesProvider('a'),
      isNot(selectedDelugeHashesProvider('b')),
    );
  });
}
