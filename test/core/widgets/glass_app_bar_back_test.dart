import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/glass_app_bar.dart';

void main() {
  for (final platform in [
    TargetPlatform.iOS,
    TargetPlatform.android,
    TargetPlatform.macOS,
  ]) {
    testWidgets(
      'a bar with a page to pop draws the shared chevron on $platform',
      (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        // Reset before the framework checks its foundation variables at the end.
        addTearDown(() => debugDefaultTargetPlatformOverride = null);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme(),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const Scaffold(
                        appBar: GlassAppBar(title: Text('Second')),
                      ),
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(find.byIcon(Symbols.chevron_left_rounded), findsOneWidget);
        expect(find.byType(BackButton), findsNothing);
        expect(find.byType(BackButtonIcon), findsNothing);
        debugDefaultTargetPlatformOverride = null;
      },
    );
  }

  testWidgets(
    'a route that implies no dismissal draws no back, as Flutter would not',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () =>
                    Navigator.of(context).push(_NoDismissalRoute()),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Beside'), findsOneWidget);
      expect(find.byIcon(Symbols.chevron_left_rounded), findsNothing);
    },
  );
}

/// A page shown beside its list, like a settings section: it can pop, but the
/// list is the way back, so its bar implies no dismissal.
class _NoDismissalRoute extends MaterialPageRoute<void> {
  _NoDismissalRoute()
    : super(
        builder: (_) =>
            const Scaffold(appBar: GlassAppBar(title: Text('Beside'))),
      );

  @override
  bool get impliesAppBarDismissal => false;
}
