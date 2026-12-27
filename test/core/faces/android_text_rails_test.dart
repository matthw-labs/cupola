import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/service_overview.dart';
import 'package:cupola/features/discover/presentation/widgets/discover_cast_list.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../../test_helpers/android_text_scaler.dart';
import '../../test_helpers/app_fonts.dart';
import '../../test_helpers/settings_scope.dart';

/// The last line under a picture, at Android's reading sizes, in the app's own
/// faces.
///
/// A rail that scrolls sideways cuts what goes past its foot, and says nothing
/// of it: grown as if its captions were one tall letter, it lost the year under
/// a poster and the part under an actor from the second step of the slider on.
void main() {
  setUpAll(loadAppFonts);

  final rails = <String, (Widget, String)>{
    'the year under a poster': (
      ServicePosterRail<int>(
        service: ServiceKey.radarr,
        items: const [1],
        idOf: (id) => id,
        titleOf: (_) => 'To Kill a Mockingbird',
        imagesOf: (_) => const [],
        captionOf: (_) => '1962',
        onTap: (_, _, _) {},
      ),
      '1962',
    ),
    'the part an actor plays': (
      const DiscoverCastList(
        cast: [
          (
            id: 1,
            name: 'Edward Norton',
            character: 'Robert Paulson the First',
            profilePath: null,
          ),
        ],
      ),
      'Robert Paulson the First',
    ),
  };

  for (final MapEntry(key: what, value: (rail, line)) in rails.entries) {
    for (final step in [1.15, 1.3, 1.5, 1.8, 2.0]) {
      testWidgets('$what is whole at $step', (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [...await settingsScopeOverrides()],
            child: MaterialApp(
              theme: AppTheme.darkTheme(),
              home: MediaQuery(
                data: MediaQueryData(textScaler: AndroidTextScaler(step)),
                // The app's own line height rule (`main.dart`).
                child: DefaultTextHeightBehavior(
                  textHeightBehavior: const TextHeightBehavior(
                    applyHeightToFirstAscent: false,
                    applyHeightToLastDescent: false,
                  ),
                  child: Scaffold(
                    body: Align(alignment: Alignment.topLeft, child: rail),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(
          tester.getRect(find.text(line)).bottom,
          lessThanOrEqualTo(tester.getRect(find.byType(ListView)).bottom),
        );
      });
    }
  }
}
