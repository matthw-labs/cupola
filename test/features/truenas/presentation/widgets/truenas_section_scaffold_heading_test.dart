import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/page_title.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/truenas/domain/truenas_view.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_section_scaffold.dart';

import '../../../../test_helpers/tooltip_finders.dart';

const _title = 'Pools and datasets';
const _barTitle = ValueKey('page-title-in-bar');

/// A pushed page: a long list under the scaffold, no version banner (that
/// banner reads the connection, and this test is about the heading).
Widget _pushed({Widget? body}) => ProviderScope(
  child: MaterialApp(
    theme: AppTheme.darkTheme(),
    home: TrueNasSectionScaffold(
      title: _title,
      subtitle: 'Eight rows, newest first',
      showVersionBanner: false,
      body:
          body ??
          ListView(
            children: [
              for (var i = 0; i < 80; i++)
                SizedBox(height: 56, child: Text('Row $i')),
            ],
          ),
    ),
  ),
);

/// The same body, hosted over the tabs: the page under [TrueNasTabHost].
Widget _hosted() => ProviderScope(
  child: MaterialApp(
    theme: AppTheme.darkTheme(),
    home: Scaffold(
      body: TrueNasTabHost(
        tab: ServiceTab.storage,
        view: TrueNasView.pools,
        topPadding: 0,
        child: const TrueNasSectionScaffold(
          title: _title,
          showVersionBanner: false,
          body: SizedBox.shrink(),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('at rest the name is in the page once and not in the bar', (
    tester,
  ) async {
    await tester.pumpWidget(_pushed());
    await tester.pumpAndSettle();

    expect(find.text(_title), findsOneWidget);
    expect(find.byKey(_barTitle), findsNothing);
  });

  testWidgets(
    'scrolled past the heading, the name moves to the bar and is said once',
    (tester) async {
      await tester.pumpWidget(_pushed());
      await tester.pumpAndSettle();

      await tester.drag(find.text('Row 0'), const Offset(0, -300));
      await tester.pumpAndSettle();

      // The heading has scrolled out of the sliver and is not built any more.
      expect(find.byType(PageTitle), findsNothing);
      // The bar says the name once, and nothing else on the page does.
      expect(find.byKey(_barTitle), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(_barTitle)).data, _title);
      expect(find.text(_title), findsOneWidget);
    },
  );

  testWidgets('scrolling back to the top hides the name in the bar again', (
    tester,
  ) async {
    await tester.pumpWidget(_pushed());
    await tester.pumpAndSettle();

    await tester.drag(find.text('Row 0'), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.byKey(_barTitle), findsOneWidget);

    await tester.drag(find.text('Row 5'), const Offset(0, 600));
    await tester.pumpAndSettle();

    expect(find.byKey(_barTitle), findsNothing);
    expect(find.text(_title), findsOneWidget);
  });

  testWidgets('a list in a pushed page still refreshes on pull at the top', (
    tester,
  ) async {
    var refreshed = 0;
    await tester.pumpWidget(
      _pushed(
        body: RefreshIndicator(
          onRefresh: () async => refreshed++,
          child: ListView(
            children: [
              for (var i = 0; i < 40; i++)
                SizedBox(height: 56, child: Text('Row $i')),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.drag(find.text('Row 0'), const Offset(0, 200));
    await tester.pumpAndSettle();

    expect(refreshed, 1);
  });

  testWidgets('a hosted scaffold keeps its fixed layout, with no nested view', (
    tester,
  ) async {
    await tester.pumpWidget(_hosted());
    await tester.pumpAndSettle();

    expect(find.byType(NestedScrollView), findsNothing);
    expect(find.byType(PageTitle), findsNothing);
  });

  testWidgets(
    'a hosted Shares root draws its protocol tabs under the views bar',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.darkTheme(),
            home: DefaultTabController(
              length: 3,
              child: Scaffold(
                body: TrueNasTabHost(
                  tab: ServiceTab.storage,
                  view: TrueNasView.shares,
                  topPadding: 0,
                  child: TrueNasSectionScaffold(
                    title: 'Shares',
                    showVersionBanner: false,
                    appBarBottom: const TabBar(
                      tabs: [
                        Tab(text: 'SMB'),
                        Tab(text: 'NFS'),
                        Tab(text: 'iSCSI'),
                      ],
                    ),
                    body: const TabBarView(
                      children: [
                        SizedBox.shrink(),
                        SizedBox.shrink(),
                        SizedBox.shrink(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('SMB'), findsOneWidget);
      expect(find.text('NFS'), findsOneWidget);
      expect(find.text('iSCSI'), findsOneWidget);
      expect(find.text('Shares'), findsOneWidget);
    },
  );

  testWidgets(
    'a hosted Apps root draws its Update all action beside the views bar',
    (tester) async {
      var tapped = 0;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.darkTheme(),
            home: Scaffold(
              body: TrueNasTabHost(
                tab: ServiceTab.apps,
                view: TrueNasView.apps,
                topPadding: 0,
                child: TrueNasSectionScaffold(
                  title: 'Apps',
                  showVersionBanner: false,
                  actions: [
                    IconButton(
                      tooltip: 'Update all (2)',
                      icon: const Icon(Symbols.system_update_alt_rounded),
                      onPressed: () => tapped++,
                    ),
                  ],
                  body: const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byUiTooltip('Update all (2)'), findsOneWidget);
      await tester.tap(find.byUiTooltip('Update all (2)'));
      expect(tapped, 1);
    },
  );
}
