import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/settings/domain/feedback_diagnostics.dart';
import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';

/// The feedback mail's block: what it says, and what it can never say.
void main() {
  group('feedbackDiagnostics', () {
    test('the block for two Radarr, one Sonarr, System, iOS', () {
      final body = feedbackDiagnostics(
        release: '1.3.0-beta',
        build: 4,
        operatingSystem: 'ios',
        operatingSystemVersion: '18.4',
        deviceClass: 'phone',
        theme: AppThemeMode.system,
        services: const {ServiceKey.radarr: 2, ServiceKey.sonarr: 1},
        demo: false,
      );

      expect(
        body,
        '\n\n'
        'About this app (you can delete this):\n'
        'Cupola 1.3.0-beta (4)\n'
        'Platform: iOS 18.4 (phone)\n'
        'Theme: System\n'
        'Services: Radarr ×2, Sonarr',
      );
    });

    test('a household member\'s app names no service, Seerr included', () {
      final body = feedbackDiagnostics(
        release: '1.3.0-beta',
        build: 4,
        operatingSystem: 'ios',
        operatingSystemVersion: '18.4',
        deviceClass: 'phone',
        theme: AppThemeMode.system,
        services: const {ServiceKey.seerr: 1, ServiceKey.jellyfin: 1},
        demo: false,
        householdMember: true,
      );

      expect(
        body,
        '\n\n'
        'About this app (you can delete this):\n'
        'Cupola 1.3.0-beta (4)\n'
        'Platform: iOS 18.4 (phone)\n'
        'Theme: System\n'
        "A household member's app",
      );
      expect(body, isNot(contains('Seerr')));
      expect(body, isNot(contains('Services')));
    });

    test('no services reads None, and no platform line off a platform', () {
      final body = feedbackDiagnostics(
        release: '1.3.0-beta',
        build: 4,
        theme: AppThemeMode.dark,
        services: const {},
        demo: false,
      );

      expect(
        body,
        '\n\n'
        'About this app (you can delete this):\n'
        'Cupola 1.3.0-beta (4)\n'
        'Theme: Dark\n'
        'Services: None',
      );
    });

    test('the demo is its own last line', () {
      final body = feedbackDiagnostics(
        release: '1.3.0-beta',
        build: 4,
        operatingSystem: 'macos',
        operatingSystemVersion: '15.0',
        theme: AppThemeMode.light,
        services: const {},
        demo: true,
      );

      expect(body.split('\n').last, 'Demo');
      expect(body, contains('Platform: macOS 15.0'));
      expect(body, isNot(contains('(phone)')));
    });

    test('a connection with a label, a URL, a key and an account never '
        'appears in the block', () {
      final settings = SettingsModel(
        instances: const [
          ServiceInstance(
            id: 'radarr-a',
            service: ServiceKey.radarr,
            label: 'matt at home',
            url: 'https://192.168.1.5:7878',
            credential: 'apikey-secret-value',
          ),
          ServiceInstance(
            id: 'radarr-b',
            service: ServiceKey.radarr,
            label: 'matt away',
            url: 'https://radarr.example.net',
            credential: 'apikey-other-value',
          ),
          ServiceInstance(
            id: 'jellyfin',
            service: ServiceKey.jellyfin,
            label: 'matt',
            url: 'http://192.168.1.9:8096',
            credential: 'apikey-jelly',
          ),
          // Not configured: no address, so it does not count.
          ServiceInstance(
            id: 'sonarr',
            service: ServiceKey.sonarr,
            label: 'matt',
            url: '',
            credential: 'apikey-sonarr',
          ),
        ],
      );

      final body = feedbackDiagnostics(
        release: '1.3.0-beta',
        build: 4,
        operatingSystem: 'android',
        operatingSystemVersion: '15',
        deviceClass: 'tablet',
        theme: AppThemeMode.system,
        services: feedbackServiceCounts(settings),
        demo: false,
      );

      for (final leak in const [
        'matt',
        '192.168.1.5',
        'https://',
        'apikey',
        'radarr.example.net',
        'secret',
      ]) {
        expect(body, isNot(contains(leak)), reason: 'leaked "$leak"');
      }
      expect(
        body,
        endsWith('Services: Radarr ×2, Jellyfin'),
        reason: 'the unconfigured Sonarr is left out',
      );
      expect(body, contains('Platform: Android 15 (tablet)'));
    });
  });

  group('feedbackMailUri', () {
    test('the subject and body are percent-encoded, a space is %20', () {
      const body =
          '\n\nAbout this app (you can delete this):\nCupola 1.3.0 (4)';
      final uri = feedbackMailUri(body);
      final text = uri.toString();

      expect(
        text,
        startsWith(
          'mailto:matthw.labs@gmail.com?subject=Cupola%20feedback&body=',
        ),
      );
      expect(text, contains('%20'));
      expect(text, isNot(contains('+')), reason: 'mail shows + literally');
      expect(text, isNot(contains('%25')), reason: 'no double encoding');
      expect(uri.queryParameters['subject'], 'Cupola feedback');
      expect(uri.queryParameters['body'], body);
    });

    test('the encoded body keeps the symbols the block uses', () {
      final uri = feedbackMailUri('Services: Radarr ×2, Sonarr');
      expect(uri.queryParameters['body'], 'Services: Radarr ×2, Sonarr');
      expect(uri.toString(), contains('%C3%97'));
    });
  });

  group('feedbackServiceCounts', () {
    test('counts configured connections only, in registry order', () {
      final settings = SettingsModel(
        instances: const [
          ServiceInstance(
            id: 'jellyfin',
            service: ServiceKey.jellyfin,
            url: 'http://j.local:8096',
            credential: 'k',
          ),
          ServiceInstance(
            id: 'sonarr',
            service: ServiceKey.sonarr,
            url: 'http://s.local:8989',
            credential: 'k',
          ),
          ServiceInstance(
            id: 'radarr-1',
            service: ServiceKey.radarr,
            url: 'http://r.local:7878',
            credential: 'k',
          ),
          ServiceInstance(
            id: 'radarr-2',
            service: ServiceKey.radarr,
            url: 'http://r2.local:7878',
            credential: 'k',
          ),
        ],
      );

      expect(feedbackServiceCounts(settings), {
        ServiceKey.radarr: 2,
        ServiceKey.sonarr: 1,
        ServiceKey.jellyfin: 1,
      });
    });
  });
}
