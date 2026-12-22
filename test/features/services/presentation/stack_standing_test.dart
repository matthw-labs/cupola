import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/services/presentation/service_matrix.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/shell/domain/stack_health.dart';

/// The band line says services that stand the same way in one clause, by the
/// names their rows carry, so the line fits a phone; the header counts what
/// the bands name.
void main() {
  group('groupedStandingClauses', () {
    test('one service is named alone', () {
      expect(
        groupedStandingClauses([(ServiceKey.truenas, StackStanding.needsYou)]),
        ['TrueNAS needs you'],
      );
    });

    test('two that need you share one clause, by their short names', () {
      expect(
        groupedStandingClauses([
          (ServiceKey.truenas, StackStanding.needsYou),
          (ServiceKey.nginxProxyManager, StackStanding.needsYou),
        ]),
        ['TrueNAS and Proxy Manager need you'],
      );
    });

    test('three or more name the first and count the rest', () {
      expect(
        groupedStandingClauses([
          (ServiceKey.radarr, StackStanding.needsYou),
          (ServiceKey.sonarr, StackStanding.needsYou),
          (ServiceKey.lidarr, StackStanding.needsYou),
        ]),
        ['Radarr and 2 others need you'],
      );
    });

    test('different standings stay apart, in first-seen order', () {
      expect(
        groupedStandingClauses([
          (ServiceKey.bazarr, StackStanding.didNotAnswer),
          (ServiceKey.radarr, StackStanding.needsYou),
          (ServiceKey.readarr, StackStanding.didNotAnswer),
        ]),
        ['Bazarr and Readarr did not answer', 'Radarr needs you'],
      );
    });

    test('clean and only-at-home are counted, never named', () {
      expect(
        groupedStandingClauses([
          (ServiceKey.radarr, StackStanding.clean),
          (ServiceKey.sonarr, StackStanding.onlyAtHome),
        ]),
        isEmpty,
      );
    });
  });

  group('StackHealth.sentenceAt(needYou:)', () {
    const health = StackHealth(
      configured: 20,
      answering: 20,
      degraded: 0,
      unreachable: 0,
      checking: 0,
      faulted: 1,
    );

    test('the bands\' count takes the place of the faults count', () {
      expect(
        health.sentenceAt(DateTime(2026), needYou: 5),
        '20 of 20 answering\u00A0· 5 need you',
      );
    });

    test('a service that timed out is said once, beside those needing you', () {
      const oneSilent = StackHealth(
        configured: 12,
        answering: 11,
        degraded: 0,
        unreachable: 0,
        checking: 0,
        stuck: 1,
      );
      expect(
        oneSilent.sentenceAt(DateTime(2026), needYou: 0),
        '11 of 12 answering\u00A0· 1 timed out',
      );
      expect(
        groupedStandingClauses([
          (ServiceKey.radarr, StackStanding.timedOut),
          (ServiceKey.sonarr, StackStanding.needsYou),
        ]),
        ['Radarr timed out', 'Sonarr needs you'],
      );
    });

    test('one service needing you is singular', () {
      expect(
        health.sentenceAt(DateTime(2026), needYou: 1),
        '20 of 20 answering\u00A0· 1 needs you',
      );
    });

    test('without the count, the line is as before', () {
      expect(
        health.sentenceAt(DateTime(2026)),
        '20 of 20 answering\u00A0· 1 fault',
      );
    });
  });
}
