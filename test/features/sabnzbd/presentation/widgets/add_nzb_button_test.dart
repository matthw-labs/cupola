import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/models/service_kpi.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/sabnzbd/data/sabnzbd_client.dart';
import 'package:cupola/features/sabnzbd/presentation/sabnzbd_provider.dart';
import 'package:cupola/features/sabnzbd/presentation/widgets/add_nzb_button.dart';
import 'package:cupola/features/services/domain/service_summary.dart';
import 'package:cupola/features/services/presentation/services_provider.dart';
import 'package:cupola/features/services/presentation/service_kpi_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';

import '../../../../test_helpers/settings_scope.dart';
import '../../../../test_helpers/tooltip_finders.dart';

final _configured = settingsWith(
  sabnzbdUrl: 'http://sab.local:8080',
  sabnzbdApiKey: 'key',
);

List<Override> _ambient() => [
  serviceSummaryProvider.overrideWith(
    (ref, service) async => ServiceSummary(
      service: service,
      status: ServiceSummaryStatus.online,
      host: 'sab.local:8080',
      version: '4.2.0',
    ),
  ),
  serviceKpiProvider.overrideWith((ref, service) async => const <ServiceKpi>[]),
];

/// The band's one button, in the shell the header gives it.
Widget _host({required List<Override> overrides, SettingsModel? settings}) =>
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        currentSettingsProvider.overrideWith((ref) => settings ?? _configured),
        ..._ambient(),
        ...overrides,
      ],
      child: const MaterialApp(
        home: Scaffold(body: Center(child: SabnzbdAddButton())),
      ),
    );

void main() {
  testWidgets('draws nothing on a connection that was never set up', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(overrides: const [], settings: const SettingsModel()),
    );
    await tester.pumpAndSettle();

    // The band is drawn above every tab, an unconfigured one included: a
    // control over nothing is the one thing a header must not draw.
    expect(find.byType(SabnzbdAddButton), findsOneWidget);
    expect(find.byIcon(Symbols.add_rounded), findsNothing);
    expect(find.byUiTooltip('Add NZB'), findsNothing);
  });

  testWidgets('the form shows categories the moment they arrive', (
    tester,
  ) async {
    // Regression: the form did `ref.read(sabnzbdCategoriesProvider)
    // .asData?.value` on a provider nothing else watches, so on first open it
    // was cold: the read returned AsyncLoading with no value, the dropdown was
    // hidden entirely, and the NZB was submitted with no category. The captured
    // local was never re-read either, so the dropdown stayed hidden even when
    // the fetch landed while the form was still open.
    final gate = Completer<List<String>>();
    await tester.pumpWidget(
      _host(
        overrides: [
          sabnzbdCategoriesProvider.overrideWith((ref) => gate.future),
        ],
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byUiTooltip('Add NZB'));
    await tester.pumpAndSettle();

    // Cold on open: the form says so rather than silently dropping the field.
    expect(find.text('Loading categories…'), findsOneWidget);
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);

    // The fetch lands while the form is still open, and it notices.
    gate.complete(const ['*', 'movies', 'tv']);
    await tester.pumpAndSettle();

    expect(find.text('Loading categories…'), findsNothing);
    expect(find.byType(DropdownButtonFormField<String>), findsOneWidget);
  });

  testWidgets('a category-less SABnzbd shows no dropdown at all', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        overrides: [
          sabnzbdCategoriesProvider.overrideWith(
            (ref) async => const <String>[],
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byUiTooltip('Add NZB'));
    await tester.pumpAndSettle();

    expect(find.text('Add NZB'), findsWidgets);
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
    expect(find.text('Loading categories…'), findsNothing);
  });

  testWidgets('closes on Add, sends the URL and the category, and lets its '
      'field go', (tester) async {
    // The form owns its field's controller, so it lives exactly as long as the
    // field: disposing it when `showDialog` returned is what made the old
    // dialog fail while closing, on Add and on Cancel alike.
    final created = <Object>[];
    final disposed = <Object>[];
    void record(ObjectEvent event) {
      if (event.object is! TextEditingController) return;
      if (event is ObjectCreated) created.add(event.object);
      if (event is ObjectDisposed) disposed.add(event.object);
    }

    FlutterMemoryAllocations.instance.addListener(record);
    addTearDown(() => FlutterMemoryAllocations.instance.removeListener(record));

    final client = _AddingSabnzbd();
    await tester.pumpWidget(
      _host(
        overrides: [
          sabnzbdClientProvider.overrideWith((ref) => client),
          sabnzbdCategoriesProvider.overrideWith(
            (ref) async => const ['movies'],
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byUiTooltip('Add NZB'));
    await tester.pumpAndSettle();

    final field = find.byType(TextFormField);
    final controller = tester.widget<TextFormField>(field).controller;
    expect(created, contains(controller));

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('movies').last);
    await tester.pumpAndSettle();

    await tester.enterText(field, ' https://indexer.example.com/get/42.nzb ');
    await tester.tap(find.widgetWithText(FilledButton, 'Add NZB'));
    await tester.pumpAndSettle();

    expect(find.byType(AppBottomSheet), findsNothing);
    expect(client.added, [
      (url: 'https://indexer.example.com/get/42.nzb', category: 'movies'),
    ]);
    expect(find.text('NZB added'), findsOneWidget);
    expect(disposed, contains(controller));
  });

  testWidgets('a picked .nzb travels as the file itself, with its category', (
    tester,
  ) async {
    final client = _AddingSabnzbd();
    await tester.pumpWidget(
      _host(
        overrides: [
          sabnzbdClientProvider.overrideWith((ref) => client),
          sabnzbdCategoriesProvider.overrideWith(
            (ref) async => const ['movies'],
          ),
          pickSabnzbdNzbFileProvider.overrideWithValue(
            () async => PickedNzbFile(
              name: 'Local.Release.nzb',
              bytes: const [60, 110, 122],
            ),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byUiTooltip('Add NZB'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Pick an .nzb file'));
    await tester.pumpAndSettle();

    // The picked file replaces the URL as the thing being added.
    expect(find.text('Local.Release.nzb'), findsOneWidget);
    expect(find.text('Pick an .nzb file'), findsNothing);

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('movies').last);
    await tester.pumpAndSettle();

    // No URL typed: the file is the content, so nothing is required of it.
    await tester.tap(find.widgetWithText(FilledButton, 'Add NZB'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(client.addedFiles, hasLength(1));
    expect(client.addedFiles.single.name, 'Local.Release.nzb');
    expect(client.addedFiles.single.bytes, [60, 110, 122]);
    expect(client.addedFiles.single.category, 'movies');
    expect(client.added, isEmpty);
    expect(find.text('NZB added'), findsOneWidget);
  });

  testWidgets('a URL is required while no file is picked', (tester) async {
    final client = _AddingSabnzbd();
    await tester.pumpWidget(
      _host(
        overrides: [
          sabnzbdClientProvider.overrideWith((ref) => client),
          sabnzbdCategoriesProvider.overrideWith(
            (ref) async => const <String>[],
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byUiTooltip('Add NZB'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Add NZB'));
    await tester.pumpAndSettle();

    expect(find.text('Required'), findsOneWidget);
    expect(client.added, isEmpty);
    expect(client.addedFiles, isEmpty);
    expect(find.byType(AppBottomSheet), findsOneWidget);
  });
}

/// Records what an add handed SABnzbd.
class _AddingSabnzbd implements SabnzbdClient {
  final added = <({String url, String? category})>[];
  final addedFiles = <({String name, List<int> bytes, String? category})>[];

  @override
  Future<void> addUrl(
    String nzbUrl, {
    String? category,
    int priority = 0,
  }) async {
    added.add((url: nzbUrl, category: category));
  }

  @override
  Future<List<String>> addFile(
    String fileName,
    List<int> bytes, {
    String? category,
  }) async {
    addedFiles.add((name: fileName, bytes: bytes, category: category));
    return const ['nzo_uploaded'];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
