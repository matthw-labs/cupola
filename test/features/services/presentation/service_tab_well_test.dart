import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_breakpoints.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/service_list_page.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/services/presentation/service_tab_scaffold.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';

/// A list tab's first row, drawn inside a [ServiceTabScaffold] at [width].
///
/// The list is a real [ServiceListPage], so this measures what a service tab
/// draws, not a stand-in for it.
Future<double> _firstRowLeft(
  WidgetTester tester, {
  required double width,
  required ServiceTab tab,
}) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentSettingsProvider.overrideWith((ref) => const SettingsModel()),
      ],
      child: MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(
          body: ServiceTabScaffold(
            service: ServiceKey.radarr,
            tab: tab,
            child: ServiceListPage<String>.unsummarised(
              service: ServiceKey.radarr,
              value: const AsyncData(['first']),
              serviceName: 'Radarr',
              emptyIcon: Symbols.inbox_rounded,
              emptyTitle: 'Nothing here',
              emptyMessage: 'Nothing to show.',
              onRetry: () {},
              rowBuilder: (item) =>
                  SizedBox(key: ValueKey(item), height: 72, child: Text(item)),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();

  return tester.getTopLeft(find.byKey(const ValueKey('first'))).dx;
}

void main() {
  group('a list tab in the reading well', () {
    testWidgets(
      'on a wide window its rows stand at the well, plus the gutter',
      (tester) async {
        const width = 1280.0;
        final left = await _firstRowLeft(
          tester,
          width: width,
          tab: ServiceTab.queue,
        );

        expect(left, AppBreakpoints.wellInset(width) + AppSpacing.gutter);
        expect(left, greaterThan(AppSpacing.gutter));
      },
    );

    testWidgets('on a phone its rows stand at the gutter', (tester) async {
      final left = await _firstRowLeft(
        tester,
        width: 390,
        tab: ServiceTab.queue,
      );

      expect(left, AppSpacing.gutter);
    });

    testWidgets('a tab that is a wall keeps its rows at the gutter', (
      tester,
    ) async {
      final left = await _firstRowLeft(
        tester,
        width: 1280,
        tab: ServiceTab.library,
      );

      expect(left, AppSpacing.gutter);
    });
  });
}
