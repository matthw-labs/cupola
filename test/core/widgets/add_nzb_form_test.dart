import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import 'package:cupola/core/widgets/widgets.dart';

/// The host the form is pushed onto: a button that opens it as a page and
/// records what it pops with.
Widget _host({
  required ProviderListenable<AsyncValue<List<String>>> categoriesProvider,
  required ProviderListenable<PickNzbFile> pickerProvider,
  required List<AddNzbFormResult?> results,
}) => ProviderScope(
  retry: (_, _) => null,
  child: MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: FilledButton(
            onPressed: () async {
              final result = await Navigator.of(context).push<AddNzbFormResult>(
                MaterialPageRoute(
                  builder: (_) => Scaffold(
                    body: AddNzbForm(
                      categoriesProvider: categoriesProvider,
                      pickerProvider: pickerProvider,
                    ),
                  ),
                ),
              );
              results.add(result);
            },
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  ),
);

Future<List<AddNzbFormResult?>> _open(
  WidgetTester tester, {
  required ProviderListenable<AsyncValue<List<String>>> categoriesProvider,
  required ProviderListenable<PickNzbFile> pickerProvider,
}) async {
  final results = <AddNzbFormResult?>[];
  await tester.pumpWidget(
    _host(
      categoriesProvider: categoriesProvider,
      pickerProvider: pickerProvider,
      results: results,
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
  return results;
}

Provider<PickNzbFile> _noPicker() => Provider<PickNzbFile>(
  (ref) =>
      () async => null,
);

void main() {
  testWidgets('the URL path returns the trimmed URL and the category', (
    tester,
  ) async {
    final categories = FutureProvider<List<String>>(
      (ref) async => const ['movies', 'tv'],
    );
    final results = await _open(
      tester,
      categoriesProvider: categories,
      pickerProvider: _noPicker(),
    );

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('tv').last);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextFormField),
      ' https://indexer.example.com/get/42.nzb ',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Add NZB'));
    await tester.pumpAndSettle();

    expect(results, hasLength(1));
    expect(results.single!.url, 'https://indexer.example.com/get/42.nzb');
    expect(results.single!.file, isNull);
    expect(results.single!.category, 'tv');
  });

  testWidgets('the file path returns the picked name and bytes', (
    tester,
  ) async {
    final categories = FutureProvider<List<String>>(
      (ref) async => const <String>[],
    );
    final picker = Provider<PickNzbFile>(
      (ref) =>
          () async => const PickedNzbFile(
            name: 'Local.Release.nzb',
            bytes: [60, 110, 122],
          ),
    );
    final results = await _open(
      tester,
      categoriesProvider: categories,
      pickerProvider: picker,
    );

    await tester.tap(find.text('Pick an .nzb file'));
    await tester.pumpAndSettle();
    expect(find.text('Local.Release.nzb'), findsOneWidget);
    expect(find.text('Pick an .nzb file'), findsNothing);

    await tester.tap(find.widgetWithText(FilledButton, 'Add NZB'));
    await tester.pumpAndSettle();

    expect(results, hasLength(1));
    expect(results.single!.url, isNull);
    expect(results.single!.file!.name, 'Local.Release.nzb');
    expect(results.single!.file!.bytes, [60, 110, 122]);
    expect(results.single!.category, isNull);
  });

  testWidgets('categories arriving while the form is open appear', (
    tester,
  ) async {
    // The watch lesson: a read-once form stays blind to a fetch that lands
    // while it is open, so the dropdown must be driven by the watch.
    final gate = Completer<List<String>>();
    final categories = FutureProvider<List<String>>((ref) => gate.future);
    await _open(
      tester,
      categoriesProvider: categories,
      pickerProvider: _noPicker(),
    );

    expect(find.text('Loading categories…'), findsOneWidget);
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);

    gate.complete(const ['movies']);
    await tester.pumpAndSettle();

    expect(find.text('Loading categories…'), findsNothing);
    expect(find.byType(DropdownButtonFormField<String>), findsOneWidget);
  });

  testWidgets('a failed categories read hides the dropdown and still '
      'submits without a category', (tester) async {
    final categories = FutureProvider<List<String>>(
      (ref) async => throw StateError('unreachable'),
    );
    final results = await _open(
      tester,
      categoriesProvider: categories,
      pickerProvider: _noPicker(),
    );

    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
    expect(find.text('Loading categories…'), findsNothing);

    await tester.enterText(
      find.byType(TextFormField),
      'https://indexer.example.com/get/42.nzb',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Add NZB'));
    await tester.pumpAndSettle();

    expect(results, hasLength(1));
    expect(results.single!.url, 'https://indexer.example.com/get/42.nzb');
    expect(results.single!.category, isNull);
  });

  testWidgets('an empty categories read hides the dropdown and still '
      'submits without a category', (tester) async {
    final categories = FutureProvider<List<String>>(
      (ref) async => const <String>[],
    );
    final results = await _open(
      tester,
      categoriesProvider: categories,
      pickerProvider: _noPicker(),
    );

    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
    expect(find.text('Loading categories…'), findsNothing);

    await tester.enterText(
      find.byType(TextFormField),
      'https://indexer.example.com/get/42.nzb',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Add NZB'));
    await tester.pumpAndSettle();

    expect(results, hasLength(1));
    expect(results.single!.url, 'https://indexer.example.com/get/42.nzb');
    expect(results.single!.category, isNull);
  });

  testWidgets('an empty URL does not submit', (tester) async {
    final categories = FutureProvider<List<String>>(
      (ref) async => const <String>[],
    );
    final results = await _open(
      tester,
      categoriesProvider: categories,
      pickerProvider: _noPicker(),
    );

    await tester.tap(find.widgetWithText(FilledButton, 'Add NZB'));
    await tester.pumpAndSettle();

    expect(find.text('Required'), findsOneWidget);
    expect(results, isEmpty);
    expect(find.byType(AddNzbForm), findsOneWidget);
  });
}
