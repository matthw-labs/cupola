import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/appearance_channel.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';

import '../test_helpers/settings_scope.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('cupola/appearance');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  // Platform calls are delivered on a later turn of the event queue; a few
  // turns, so the delivery is not raced.
  Future<void> settle() async {
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  test('sends setTheme with the theme name for each mode', () async {
    for (final mode in AppThemeMode.values) {
      await AppearanceChannel.set(mode);
    }

    expect(calls.map((c) => c.method), everyElement('setTheme'));
    expect(calls.map((c) => c.arguments), ['system', 'light', 'dark']);
  });

  test('a missing native handler does not throw', () async {
    messenger.setMockMethodCallHandler(channel, null);

    await expectLater(AppearanceChannel.set(AppThemeMode.dark), completes);
  });

  group('appearanceKeeperProvider', () {
    test(
      'sends the stored theme once at start, the new one on each change, and nothing on a rebuild with the same theme',
      () async {
        final container = ProviderContainer(
          overrides: await settingsScopeOverrides(
            customize: (s) => s.copyWith(themeMode: AppThemeMode.light),
          ),
        );
        addTearDown(container.dispose);

        // The app root watches the keeper; reading it again is a rebuild.
        container.read(appearanceKeeperProvider);
        await settle();
        expect(calls.map((c) => c.method), ['setTheme']);
        expect(calls.single.arguments, 'light');

        container.read(appearanceKeeperProvider);
        await settle();
        expect(calls, hasLength(1));

        await container
            .read(settingsProvider.notifier)
            .update((s) => s.copyWith(themeMode: AppThemeMode.dark));
        expect(container.read(appThemeModeProvider), AppThemeMode.dark);
        await settle();
        expect(calls.map((c) => c.arguments), ['light', 'dark']);

        // A change that keeps the theme sends nothing.
        await container
            .read(settingsProvider.notifier)
            .update((s) => s.copyWith(region: 'IT'));
        container.read(appearanceKeeperProvider);
        await settle();
        expect(calls.map((c) => c.arguments), ['light', 'dark']);
      },
    );
  });
}
