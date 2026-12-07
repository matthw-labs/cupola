// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/features/services/domain/service_summary.dart';
import 'package:cupola/features/services/presentation/service_matrix.dart';
import 'package:cupola/features/services/presentation/services_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';

import '../../../test_helpers/fake_secure_settings_store.dart';

const _radarr = ServiceInstance(
  id: 'radarr',
  service: ServiceKey.radarr,
  url: 'https://radarr.lan:7878',
  credential: 'k',
);

/// The readout as a phone shows it, with the reading size [textScale] set on
/// the app (the matrix then reads it through its own clamp).
Future<void> _pump(WidgetTester tester, {required double textScale}) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      secureSettingsStoreProvider.overrideWithValue(FakeSecureSettingsStore()),
      currentSettingsProvider.overrideWith(
        (ref) => const SettingsModel(instances: [_radarr]),
      ),
      instanceSummaryProvider((
        service: _radarr.service,
        instanceId: _radarr.id,
      )).overrideWith(
        (ref) async => const ServiceSummary(
          service: ServiceKey.radarr,
          status: ServiceSummaryStatus.online,
          host: 'somewhere',
          version: '5.0',
        ),
      ),
    ],
  );
  addTearDown(container.dispose);

  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const Scaffold(
          body: SingleChildScrollView(
            child: ServiceMatrix(role: ServiceMatrixRole.readout),
          ),
        ),
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: AppTheme.darkTheme(),
        routerConfig: router,
        // The app root installs this; the compact cell is measured against it.
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: DefaultTextHeightBehavior(
            textHeightBehavior: const TextHeightBehavior(
              applyHeightToFirstAscent: false,
              applyHeightToLastDescent: false,
            ),
            child: child ?? const SizedBox.shrink(),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _cell() => find.byKey(const ValueKey('service-matrix-cell-radarr'));

/// The status dot: the only circle-shaped box in the cell.
Finder _dot() => find.descendant(
  of: _cell(),
  matching: find.byWidgetPredicate(
    (w) =>
        w is Container &&
        w.decoration is BoxDecoration &&
        (w.decoration! as BoxDecoration).shape == BoxShape.circle,
  ),
);

/// The first line of the figures beside the dot: the text right of the dot
/// that sits highest.
RenderParagraph _firstFiguresLine(WidgetTester tester) {
  final dotRight = tester.getRect(_dot()).right;
  RenderParagraph? best;
  double bestTop = double.infinity;
  for (final element
      in find
          .descendant(of: _cell(), matching: find.byType(RichText))
          .evaluate()) {
    final render = element.renderObject! as RenderParagraph;
    final rect = render.localToGlobal(Offset.zero) & render.size;
    if (rect.left > dotRight && rect.top < bestTop) {
      best = render;
      bestTop = rect.top;
    }
  }
  expect(best, isNotNull, reason: 'no figures text beside the dot');
  return best!;
}

void main() {
  testWidgets('the dot is 7pt at the reading size', (tester) async {
    await _pump(tester, textScale: 1);

    expect(tester.getSize(_dot()).width, 7);
    expect(tester.getSize(_dot()).height, 7);
  });

  testWidgets('the dot centres on the first line of figures at 200%', (
    tester,
  ) async {
    await _pump(tester, textScale: 2);

    final dotCentre = tester.getCenter(_dot());
    final line = _firstFiguresLine(tester);
    final box = line
        .getBoxesForSelection(
          const TextSelection(baseOffset: 0, extentOffset: 1),
        )
        .first;
    final lineCentre = line.localToGlobal(box.toRect().center);

    expect((dotCentre.dy - lineCentre.dy).abs(), lessThanOrEqualTo(2));
    expect(tester.getSize(_dot()).width, greaterThan(7));
  });
}
