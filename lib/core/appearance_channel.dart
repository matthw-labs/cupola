import 'package:flutter/services.dart';

import 'package:cupola/features/settings/domain/settings_model.dart';

/// Tells the platform which theme the app is in, so the system's own surfaces
/// that the app does not draw can agree with it: on Android, the splash screen
/// of the next cold start; on iOS, the window's style before Flutter's first
/// frame (`SceneDelegate` in `ios/Runner/AppDelegate.swift`).
///
/// Desktop and tests have no native side, so a missing handler is not an
/// error: the app simply keeps the system's appearance there.
class AppearanceChannel {
  const AppearanceChannel._();

  static const MethodChannel _channel = MethodChannel('cupola/appearance');

  /// Sends [mode] as `system`, `light` or `dark` (`AppThemeMode.name`).
  static Future<void> set(AppThemeMode mode) async {
    try {
      await _channel.invokeMethod<void>('setTheme', mode.name);
    } on MissingPluginException {
      // No native side on this platform, or a test without a mock handler.
    }
  }
}
