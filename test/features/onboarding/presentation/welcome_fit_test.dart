/// The Welcome at rest: the claim's whole sentence is above the doors, and
/// the doors are on the screen.
///
/// The doors are pinned under the claim and the claim scrolls above them, so
/// a sentence that does not fit slides under the doors and shows only after
/// the claim is scrolled. Measured with the app's own faces and each phone's
/// safe area: with Ahem, `flutter_test`'s default, text wraps onto more lines
/// than on a phone and the answer is for a screen that does not exist.
///
/// The doors' lines are drawn only where the sentence and they both fit
/// (`OnboardingWelcome.roomForDoorLines`); where they do not, each is still
/// said as its door's hint.
///
/// Every case runs twice: the Welcome of an app that offers the demo (a
/// fourth door, `Explore a demo home`) and the one that does not.
library;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/service_ring.dart';
import 'package:cupola/core/widgets/setup_doors.dart';
import 'package:cupola/demo/demo_door.dart';
import 'package:cupola/features/onboarding/data/onboarding_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';

import '../../../test_helpers/app_fonts.dart';
import '../../../test_helpers/fake_secure_settings_store.dart';
import '../../../test_helpers/onboarding_router.dart';

/// A phone: its size, the safe area the system takes off it, and the system,
/// whose controls are not all as tall.
typedef _Phone = ({
  String name,
  Size size,
  double top,
  double bottom,
  TargetPlatform platform,
});

const _phones = <_Phone>[
  (
    name: 'iPhone 17 Pro',
    size: Size(402, 874),
    top: 62,
    bottom: 34,
    platform: TargetPlatform.iOS,
  ),
  (
    name: 'iPhone 15',
    size: Size(390, 844),
    top: 47,
    bottom: 34,
    platform: TargetPlatform.iOS,
  ),
  (
    name: 'iPhone 17 Pro Max',
    size: Size(440, 956),
    top: 62,
    bottom: 34,
    platform: TargetPlatform.iOS,
  ),
  (
    name: 'a 667pt phone',
    size: Size(390, 667),
    top: 20,
    bottom: 0,
    platform: TargetPlatform.iOS,
  ),
  (
    name: 'a small Android',
    size: Size(360, 780),
    top: 24,
    bottom: 24,
    platform: TargetPlatform.android,
  ),
  (
    name: 'an older Android',
    size: Size(360, 640),
    top: 24,
    bottom: 0,
    platform: TargetPlatform.android,
  ),
];

/// The Welcome of a first run, on [phone], at [scale] times the reading size,
/// with or without the safe area.
Future<void> _pump(
  WidgetTester tester,
  _Phone phone, {
  double scale = 1,
  bool safeArea = true,
  required bool demo,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = phone.size;
  final padding = FakeViewPadding(
    top: safeArea ? phone.top : 0,
    bottom: safeArea ? phone.bottom : 0,
  );
  tester.view.padding = padding;
  tester.view.viewPadding = padding;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      secureSettingsStoreProvider.overrideWithValue(FakeSecureSettingsStore()),
      initialSettingsProvider.overrideWith((ref) => const SettingsModel()),
      initialOnboardingCompletedProvider.overrideWith((ref) => false),
      if (demo)
        demoDoorProvider.overrideWithValue(
          DemoDoor(enter: (_) async {}, leave: () async {}),
        ),
    ],
  );
  addTearDown(container.dispose);
  final router = onboardingRouter();
  addTearDown(router.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: AppTheme.darkTheme(),
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            // The ring's sweep never stops: settle on a still one.
            disableAnimations: true,
          ),
          // As the app wraps every page (`main.dart`): the claim's two lines
          // are 8pt taller under it than in a bare `MaterialApp`.
          child: DefaultTextHeightBehavior(
            textHeightBehavior: const TextHeightBehavior(
              applyHeightToFirstAscent: false,
              applyHeightToLastDescent: false,
            ),
            child: child!,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _body() => find.textContaining('Cupola talks straight');

Finder _lines() => find.text(SetupDoors.copyHint);

/// Where the claim scrolls is where it is cut, a gap above the doors: a
/// sentence measured against the doors themselves can lose its last line there.
void _theSentenceIsWhole(WidgetTester tester) {
  final body = tester.getRect(_body());
  final claim = tester.getRect(
    find
        .ancestor(of: _body(), matching: find.byType(SingleChildScrollView))
        .first,
  );
  expect(
    body.bottom,
    lessThanOrEqualTo(claim.bottom),
    reason: 'the sentence ends at ${body.bottom}, cut at ${claim.bottom}',
  );
}

void _doorsAreOnTheScreen(
  WidgetTester tester,
  _Phone phone,
  bool safeArea,
  List<String> labels,
) {
  final doors = tester.getRect(find.byType(SetupDoors));
  expect(doors.top, greaterThanOrEqualTo(safeArea ? phone.top : 0));
  expect(
    doors.bottom,
    lessThanOrEqualTo(phone.size.height - (safeArea ? phone.bottom : 0)),
  );
  for (final label in labels) {
    expect(
      tester.getRect(find.text(label)).bottom,
      lessThanOrEqualTo(phone.size.height),
      reason: label,
    );
  }
}

void main() {
  setUpAll(loadAppFonts);
  for (final demo in [false, true]) {
    group(demo ? 'with the demo door' : 'without the demo door', () {
      _cases(demo: demo);
    });
  }
}

void _cases({required bool demo}) {
  final doorLabels = [
    'Set up a service',
    'Copy from another device',
    'I have a Seerr account',
    if (demo) 'Explore a demo home',
  ];

  for (final phone in _phones) {
    group('on ${phone.name} (${phone.size.width.toInt()}x'
        '${phone.size.height.toInt()})', () {
      for (final safeArea in [true, false]) {
        testWidgets('at rest, the whole sentence is above the doors, '
            '${safeArea ? 'inside its safe area' : 'with no safe area'}', (
          tester,
        ) async {
          debugDefaultTargetPlatformOverride = phone.platform;
          try {
            await _pump(tester, phone, safeArea: safeArea, demo: demo);

            expect(tester.takeException(), isNull);
            _theSentenceIsWhole(tester);
            _doorsAreOnTheScreen(tester, phone, safeArea, doorLabels);
          } finally {
            debugDefaultTargetPlatformOverride = null;
          }
        });
      }

      for (final scale in [1.2, 1.4]) {
        testWidgets('at ${scale}x the sentence is still above the doors, '
            'whether or not their lines are drawn', (tester) async {
          debugDefaultTargetPlatformOverride = phone.platform;
          try {
            await _pump(tester, phone, scale: scale, demo: demo);

            expect(tester.takeException(), isNull);
            // With the ring gone there is nothing left to give: on the
            // shortest phones the claim scrolls, as at twice the size.
            if (find.byType(ServiceRing).evaluate().isNotEmpty) {
              _theSentenceIsWhole(tester);
            }
            _doorsAreOnTheScreen(tester, phone, true, doorLabels);
          } finally {
            debugDefaultTargetPlatformOverride = null;
          }
        });
      }

      testWidgets('at twice the reading size the doors are pinned on the '
          'screen and their lines are not drawn; the claim may scroll', (
        tester,
      ) async {
        debugDefaultTargetPlatformOverride = phone.platform;
        try {
          await _pump(tester, phone, scale: 2, demo: demo);

          expect(tester.takeException(), isNull);
          expect(_lines(), findsNothing);
          _doorsAreOnTheScreen(tester, phone, true, doorLabels);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });

      testWidgets('each line is said as its door\'s hint, drawn or not', (
        tester,
      ) async {
        debugDefaultTargetPlatformOverride = phone.platform;
        final handle = tester.ensureSemantics();
        try {
          await _pump(tester, phone, demo: demo);

          for (final (label, hint) in [
            ('Set up a service', SetupDoors.setUpHint),
            ('Copy from another device', SetupDoors.copyHint),
            ('I have a Seerr account', SetupDoors.signInHint),
            if (demo) ('Explore a demo home', SetupDoors.demoHint),
          ]) {
            expect(
              find.semantics.byLabel(label),
              isSemantics(isButton: true, hasTapAction: true, hint: hint),
              reason: label,
            );
          }
        } finally {
          handle.dispose();
          debugDefaultTargetPlatformOverride = null;
        }
      });
    });
  }

  group('the lines under the doors', () {
    // With the demo's door the four doors and their lines are 590pt with the
    // claim, more than the 532 a 440x956pt phone's beat has: no listed phone
    // draws them, and each is said as its door's hint.
    if (!demo) {
      testWidgets('are drawn where the sentence and they both fit: a '
          '440x956pt phone at rest', (tester) async {
        debugDefaultTargetPlatformOverride = _phones[2].platform;
        try {
          await _pump(tester, _phones[2], demo: demo);

          expect(_lines(), findsOneWidget);
          expect(find.text(SetupDoors.setUpHint), findsOneWidget);
          expect(find.text(SetupDoors.signInHint), findsOneWidget);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }

    for (final index in demo ? [0, 1, 2, 3, 4, 5] : [0, 1, 3, 4, 5]) {
      final phone = _phones[index];
      testWidgets('are left out where they do not: ${phone.name}, inside its '
          'safe area', (tester) async {
        debugDefaultTargetPlatformOverride = phone.platform;
        try {
          await _pump(tester, phone, demo: demo);

          expect(_lines(), findsNothing);
          expect(find.text(SetupDoors.setUpHint), findsNothing);
          expect(find.text(SetupDoors.signInHint), findsNothing);
          expect(find.text(SetupDoors.demoHint), findsNothing);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }
  });
}
