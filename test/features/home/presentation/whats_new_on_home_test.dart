// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:cupola/core/app_identity.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/demo/in_demo.dart';
import 'package:cupola/features/home/presentation/whats_new_on_home.dart';
import 'package:cupola/features/onboarding/data/onboarding_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/data/whats_new_provider.dart';
import 'package:cupola/features/settings/domain/whats_new.dart';

/// Serves one changelog, the way the app's bundle serves its assets.
class _Bundle extends AssetBundle {
  _Bundle(this.notes);

  final String notes;

  @override
  Future<ByteData> load(String key) => throw UnimplementedError();

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    if (key == 'fastlane/metadata/android/en-US/changelogs/$kAppBuild.txt') {
      return notes;
    }
    throw FlutterError('no asset $key');
  }
}

const _notes = '- Tracearr Live on Home\n- Search keeps its place\n';

Future<SharedPreferences> _prefs(Map<String, Object> stored) async {
  SharedPreferences.setMockInitialValues(stored);
  return SharedPreferences.getInstance();
}

/// [startupOnboarded] is onboarding at startup, and [onboardedNow] whether it is
/// complete on the Home: a person can finish onboarding in the same run.
Future<void> _pump(
  WidgetTester tester, {
  required SharedPreferences prefs,
  bool demo = false,
  String notes = _notes,
  bool startupOnboarded = true,
  bool? onboardedNow,
}) async {
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      initialOnboardingCompletedProvider.overrideWithValue(startupOnboarded),
      whatsNewBundleProvider.overrideWithValue(_Bundle(notes)),
      inDemoProvider.overrideWithValue(demo),
    ],
  );
  addTearDown(container.dispose);
  if (onboardedNow != null) {
    container.read(onboardingCompletedProvider.notifier).state = onboardedNow;
  }
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.darkTheme(),
        home: const WhatsNewOnHome(child: Text('home')),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('WhatsNewOnHome', () {
    testWidgets('an older build with notes shows the sheet once, then records '
        'the build', (tester) async {
      final prefs = await _prefs({kWhatsNewSeenBuildKey: kAppBuild - 1});

      await _pump(tester, prefs: prefs);

      expect(find.text("What's new in $kAppRelease"), findsOneWidget);
      expect(find.text('Tracearr Live on Home'), findsOneWidget);
      expect(prefs.getInt(kWhatsNewSeenBuildKey), kAppBuild);

      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text("What's new in $kAppRelease"), findsNothing);
    });

    testWidgets('onboarding not finished: nothing is shown or recorded', (
      tester,
    ) async {
      final prefs = await _prefs({});

      await _pump(tester, prefs: prefs, startupOnboarded: false);

      expect(find.text("What's new in $kAppRelease"), findsNothing);
      expect(prefs.getInt(kWhatsNewSeenBuildKey), isNull);
    });

    testWidgets('a fresh install that finishes onboarding in this run still '
        'records silently', (tester) async {
      final prefs = await _prefs({});

      await _pump(
        tester,
        prefs: prefs,
        startupOnboarded: false,
        onboardedNow: true,
      );

      expect(find.text("What's new in $kAppRelease"), findsNothing);
      expect(prefs.getInt(kWhatsNewSeenBuildKey), kAppBuild);
    });

    testWidgets('an upgrade with no stored build shows its notes once', (
      tester,
    ) async {
      final prefs = await _prefs({});

      await _pump(tester, prefs: prefs);

      expect(find.text("What's new in $kAppRelease"), findsOneWidget);
      expect(prefs.getInt(kWhatsNewSeenBuildKey), kAppBuild);
    });

    testWidgets('the demo shows nothing and stores nothing', (tester) async {
      final prefs = await _prefs({kWhatsNewSeenBuildKey: kAppBuild - 1});

      await _pump(tester, prefs: prefs, demo: true);

      expect(find.text("What's new in $kAppRelease"), findsNothing);
      expect(prefs.getInt(kWhatsNewSeenBuildKey), kAppBuild - 1);
    });

    testWidgets('a build without notes records it and shows nothing', (
      tester,
    ) async {
      final prefs = await _prefs({kWhatsNewSeenBuildKey: kAppBuild - 1});

      await _pump(tester, prefs: prefs, notes: '');

      expect(find.text("What's new in $kAppRelease"), findsNothing);
      expect(prefs.getInt(kWhatsNewSeenBuildKey), kAppBuild);
    });
  });
}
