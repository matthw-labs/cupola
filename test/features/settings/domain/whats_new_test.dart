import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/settings/domain/whats_new.dart';

void main() {
  group('whatsNewLines', () {
    test('trims, drops empty lines and a leading dash or star', () {
      const text =
          '- Tracearr Live on Home\n\n* Downloads scan better\n'
          '  Search keeps its place  \n\n';
      expect(whatsNewLines(text), [
        'Tracearr Live on Home',
        'Downloads scan better',
        'Search keeps its place',
      ]);
    });

    test('an empty text has no lines', () {
      expect(whatsNewLines(''), isEmpty);
      expect(whatsNewLines('\n  \n'), isEmpty);
    });
  });

  group('whatsNewOnHome', () {
    WhatsNewStep step({
      int? seenBuild,
      int build = 4,
      bool hasNotes = true,
      bool onboardedAtStartup = true,
    }) => whatsNewOnHome(
      seenBuild: seenBuild,
      build: build,
      hasNotes: hasNotes,
      onboardedAtStartup: onboardedAtStartup,
    );

    test('a fresh install (not onboarded at startup) records silently', () {
      expect(
        step(seenBuild: null, onboardedAtStartup: false),
        WhatsNewStep.storeOnly,
      );
    });

    test('an upgrade with no stored build shows its notes once', () {
      expect(
        step(seenBuild: null, onboardedAtStartup: true),
        WhatsNewStep.show,
      );
    });

    test('an upgrade with no stored build and no notes records silently', () {
      expect(
        step(seenBuild: null, hasNotes: false, onboardedAtStartup: true),
        WhatsNewStep.storeOnly,
      );
    });

    test('an older stored build with notes shows once', () {
      expect(step(seenBuild: 3), WhatsNewStep.show);
    });

    test('an older stored build without notes records and shows nothing', () {
      expect(step(seenBuild: 3, hasNotes: false), WhatsNewStep.storeOnly);
    });

    test('the same build, or a downgrade, does nothing', () {
      expect(step(seenBuild: 4), WhatsNewStep.nothing);
      expect(step(seenBuild: 5), WhatsNewStep.nothing);
    });
  });
}
