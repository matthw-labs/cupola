import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/features/activity/presentation/widgets/service_wanted_row.dart';
import 'package:cupola/features/readarr/data/readarr_service.dart';
import 'package:cupola/features/readarr/presentation/readarr_activity_screen.dart';
import 'package:cupola/features/readarr/presentation/readarr_provider.dart';
import 'package:cupola/features/services/domain/wanted_view.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';

import '../../../test_helpers/fake_api_client.dart';
import '../../../test_helpers/tooltip_finders.dart';

const _home = ServiceInstance(
  id: 'readarr',
  service: ServiceKey.readarr,
  url: 'http://readarr.lan:8787',
  credential: 'key-home',
);

/// A Readarr whose two wanted lists are scripted, and which records the books
/// a search was asked for.
class _ScriptedReadarr extends ReadarrService {
  _ScriptedReadarr() : super(FakeApiClient());

  final searched = <int>[];
  var missingCalls = 0;
  var cutoffCalls = 0;

  @override
  Future<List<dynamic>> getAllMissing({
    Map<String, dynamic>? queryParameters,
  }) async {
    missingCalls++;
    return [
      {
        'id': 11,
        'authorId': 3,
        'title': 'Orbital',
        'author': {'id': 3, 'authorName': 'Samantha Harvey'},
        'releaseDate': '2020-01-01',
      },
    ];
  }

  @override
  Future<List<dynamic>> getAllCutoff({
    Map<String, dynamic>? queryParameters,
  }) async {
    cutoffCalls++;
    return [
      {
        'id': 12,
        'authorId': 3,
        'title': 'The Western Wind',
        'author': {'id': 3, 'authorName': 'Samantha Harvey'},
        'quality': {
          'quality': {'name': 'epub'},
        },
      },
    ];
  }

  @override
  Future<void> searchBooks(List<int> bookIds) async {
    searched.addAll(bookIds);
  }
}

Future<_ScriptedReadarr> _pump(WidgetTester tester, {WantedView? view}) async {
  final service = _ScriptedReadarr();
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        currentSettingsProvider.overrideWith(
          (ref) => const SettingsModel(instances: [_home]),
        ),
        initialActiveInstancesProvider.overrideWithValue(const {}),
        readarrServiceProvider.overrideWithValue(service),
      ],
      child: MaterialApp(
        theme: AppTheme.darkTheme(),
        themeAnimationDuration: Duration.zero,
        home: ReadarrActivityScreen(
          mode: ReadarrActivityMode.wanted,
          view: view,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return service;
}

void main() {
  testWidgets('opens on Missing and lists what Readarr is missing', (
    tester,
  ) async {
    final service = await _pump(tester);

    expect(service.missingCalls, 1);
    expect(service.cutoffCalls, 0);
    expect(find.text('Missing'), findsOneWidget);
    expect(find.text('Cutoff unmet'), findsOneWidget);
    expect(find.text('Orbital'), findsOneWidget);
    expect(find.byType(ServiceWantedRow), findsOneWidget);
  });

  testWidgets('Cutoff unmet is a pill that reads the other list', (
    tester,
  ) async {
    final service = await _pump(tester);

    await tester.tap(find.text('Cutoff unmet'));
    await tester.pumpAndSettle();

    expect(service.cutoffCalls, 1);
    expect(find.text('The Western Wind'), findsOneWidget);
    expect(find.text('Orbital'), findsNothing);
    // The row says what the book holds, as the other cutoff rows do.
    expect(find.textContaining('epub'), findsOneWidget);
  });

  testWidgets('the location can open it on Cutoff unmet, as the other three '
      'do', (tester) async {
    final service = await _pump(tester, view: WantedView.cutoff);

    expect(service.cutoffCalls, 1);
    expect(service.missingCalls, 0);
    expect(find.text('The Western Wind'), findsOneWidget);
  });

  testWidgets('a row offers the automatic search alone: Readarr has no '
      'interactive one', (tester) async {
    final service = await _pump(tester);

    // One mechanism is a button, not a menu of one: the tap runs it.
    expect(find.byUiTooltip('Search options'), findsNothing);
    expect(find.byUiTooltip('Choose a release'), findsNothing);

    await tester.tap(find.byUiTooltip('Automatic search').first);
    await tester.pumpAndSettle();

    expect(service.searched, [11]);
    expect(find.text('Readarr is searching for this book'), findsOneWidget);
  });
}
