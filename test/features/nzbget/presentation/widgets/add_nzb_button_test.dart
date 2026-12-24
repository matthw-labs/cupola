import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/models/service_kpi.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/nzbget/data/nzbget_client.dart';
import 'package:cupola/features/nzbget/domain/models/nzbget_models.dart';
import 'package:cupola/features/nzbget/presentation/nzbget_provider.dart';
import 'package:cupola/features/nzbget/presentation/widgets/add_nzb_button.dart';
import 'package:cupola/features/services/domain/service_summary.dart';
import 'package:cupola/features/services/presentation/service_kpi_provider.dart';
import 'package:cupola/features/services/presentation/services_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';

import '../../../../test_helpers/settings_scope.dart';
import '../../../../test_helpers/tooltip_finders.dart';

final _configured = settingsWith(nzbgetUrl: 'http://nzbget.local:6789');

List<Override> _ambient() => [
  serviceSummaryProvider.overrideWith(
    (ref, service) async => ServiceSummary(
      service: service,
      status: ServiceSummaryStatus.online,
      host: 'nzbget.local:6789',
      version: '21.1',
    ),
  ),
  serviceKpiProvider.overrideWith((ref, service) async => const <ServiceKpi>[]),
];

Widget _host({required List<Override> overrides, SettingsModel? settings}) =>
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        currentSettingsProvider.overrideWith((ref) => settings ?? _configured),
        ..._ambient(),
        ...overrides,
      ],
      child: const MaterialApp(
        home: Scaffold(body: Center(child: NzbgetAddButton())),
      ),
    );

Future<_AppendingNzbget> _openAdd(
  WidgetTester tester, {
  List<Override> overrides = const [],
}) async {
  final client = _AppendingNzbget();
  await tester.pumpWidget(
    _host(
      overrides: [
        nzbgetClientProvider.overrideWith((ref) => client),
        nzbgetCategoriesProvider.overrideWith(
          (ref) async => [
            const NzbgetCategory(index: 1, name: 'movies'),
            const NzbgetCategory(index: 2, name: 'tv'),
          ],
        ),
        ...overrides,
      ],
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byUiTooltip('Add NZB'));
  await tester.pumpAndSettle();
  return client;
}

void main() {
  testWidgets('draws nothing on a connection that was never set up', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(overrides: const [], settings: const SettingsModel()),
    );
    await tester.pumpAndSettle();

    expect(find.byType(NzbgetAddButton), findsOneWidget);
    expect(find.byIcon(Symbols.add_rounded), findsNothing);
    expect(find.byUiTooltip('Add NZB'), findsNothing);
  });

  group('the add form', () {
    testWidgets('closes on Add, sends the URL and its category, and lets its '
        'field go', (tester) async {
      final fields = _trackTextControllers();
      final client = await _openAdd(tester);
      final field = find.byType(TextFormField);
      final controller = tester.widget<TextFormField>(field).controller;
      expect(fields.created, contains(controller));

      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('tv').last);
      await tester.pumpAndSettle();

      await tester.enterText(field, ' https://indexer.example.com/get/42.nzb ');
      await tester.tap(find.widgetWithText(FilledButton, 'Add NZB'));
      await tester.pumpAndSettle();

      expect(find.byType(AppBottomSheet), findsNothing);
      expect(client.appended, [
        (
          name: '42.nzb',
          content: 'https://indexer.example.com/get/42.nzb',
          category: 'tv',
        ),
      ]);
      expect(find.text('NZB added'), findsOneWidget);
      expect(fields.disposed, contains(controller));
    });

    testWidgets('closes on Cancel, sends nothing and lets its field go', (
      tester,
    ) async {
      final fields = _trackTextControllers();
      final client = await _openAdd(tester);
      final field = find.byType(TextFormField);
      final controller = tester.widget<TextFormField>(field).controller;
      expect(fields.created, contains(controller));

      await tester.enterText(field, 'https://example.com/a');
      await tester.pumpAndSettle();
      // Dismissed by tapping where the form is not: the same exit a Cancel
      // takes, and the one that used to dispose the field under the route.
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();

      expect(find.byType(AppBottomSheet), findsNothing);
      expect(client.appended, isEmpty);
      expect(fields.disposed, contains(controller));
    });

    testWidgets('a picked .nzb travels as its own content, with its name', (
      tester,
    ) async {
      const xml = '<nzb><file/></nzb>';
      final client = await _openAdd(
        tester,
        overrides: [
          pickNzbFileProvider.overrideWithValue(
            () async => PickedNzbFile(
              name: 'Local.Release.nzb',
              bytes: utf8.encode(xml),
            ),
          ),
        ],
      );

      await tester.tap(find.text('Pick an .nzb file'));
      await tester.pumpAndSettle();

      // The picked file replaces the URL as the thing being added.
      expect(find.text('Local.Release.nzb'), findsOneWidget);
      expect(find.byType(TextFormField), findsOneWidget);
      expect(find.text('Pick an .nzb file'), findsNothing);

      await tester.tap(find.widgetWithText(FilledButton, 'Add NZB'));
      await tester.pumpAndSettle();

      // NZBGet decodes base64 out of whatever is not a URL.
      expect(client.appended, [
        (
          name: 'Local.Release.nzb',
          content: base64Encode(utf8.encode(xml)),
          category: '',
        ),
      ]);
    });

    testWidgets('an indexer link that names no file leaves the name out', (
      tester,
    ) async {
      final client = await _openAdd(tester);
      const link = 'https://indexer.example.com/api?t=get&id=abc';
      await tester.enterText(find.byType(TextFormField), link);
      await tester.tap(find.widgetWithText(FilledButton, 'Add NZB'));
      await tester.pumpAndSettle();
      expect(client.appended, [(name: '', content: link, category: '')]);
    });

    testWidgets('a URL is required while no file is picked', (tester) async {
      final client = await _openAdd(tester);

      await tester.tap(find.widgetWithText(FilledButton, 'Add NZB'));
      await tester.pumpAndSettle();

      expect(find.text('Required'), findsOneWidget);
      expect(client.appended, isEmpty);
      expect(find.byType(AppBottomSheet), findsOneWidget);
    });
  });
}

/// Records what an add asked NZBGet to append.
class _AppendingNzbget implements NzbgetClient {
  final appended = <({String name, String content, String category})>[];

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #append) {
      appended.add((
        name: invocation.positionalArguments[0] as String,
        content: invocation.positionalArguments[1] as String,
        category: invocation.namedArguments[#category] as String? ?? '',
      ));
      // A real NZBID: anything above 0 is NZBGet taking the job.
      return Future<int>.value(42);
    }
    return super.noSuchMethod(invocation);
  }
}

/// The text controllers created and disposed from here to the end of the
/// test, as the framework reports them in debug builds.
({List<Object> created, List<Object> disposed}) _trackTextControllers() {
  final created = <Object>[];
  final disposed = <Object>[];
  void record(ObjectEvent event) {
    if (event.object is! TextEditingController) return;
    if (event is ObjectCreated) created.add(event.object);
    if (event is ObjectDisposed) disposed.add(event.object);
  }

  FlutterMemoryAllocations.instance.addListener(record);
  addTearDown(() => FlutterMemoryAllocations.instance.removeListener(record));
  return (created: created, disposed: disposed);
}
