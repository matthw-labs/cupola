import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/truenas/domain/truenas_update.dart';

import '../../../test_helpers/fixtures.dart';

void main() {
  group('25.10 update.status', () {
    TrueNasUpdateState? read(String fixture) =>
        updateStateFromStatus(jsonFixtureMap('truenas/$fixture.json'));

    test('NORMAL with no new version is up to date', () {
      expect(read('update_status_up_to_date'), isA<TrueNasUpToDate>());
    });

    test('NORMAL with a new version is available, with its version', () {
      final state = read('update_status_available');
      expect(state, isA<TrueNasUpdateAvailable>());
      expect((state as TrueNasUpdateAvailable).version, '25.10.1');
    });

    test('a download in progress is downloading, with its percent', () {
      final state = read('update_status_downloading');
      expect(state, isA<TrueNasUpdateDownloading>());
      final downloading = state as TrueNasUpdateDownloading;
      expect(downloading.version, '25.10.1');
      expect(downloading.percent, 40);
    });

    test('a download with no percent yet has none', () {
      final state = updateStateFromStatus({
        'code': 'NORMAL',
        'update_download_progress': {'percent': null, 'version': '25.10.1'},
      });
      expect(state, isA<TrueNasUpdateDownloading>());
      expect((state as TrueNasUpdateDownloading).percent, isNull);
    });

    test(
      'a fetch reported past 100 has finished, not clamped into a download',
      () {
        final state = updateStateFromStatus({
          'code': 'NORMAL',
          'status': {
            'new_version': {
              'version': '25.10.1',
              'manifest': {'train': 'STABLE'},
            },
          },
          'update_download_progress': {'percent': 104.6, 'version': '25.10.1'},
        });
        expect(state, isA<TrueNasUpdateAvailable>());
      },
    );

    test('EREBOOTREQUIRED is a restart, not a failure', () {
      expect(
        read('update_status_restart_required'),
        isA<TrueNasUpdateRestartNeeded>(),
      );
    });

    test('any other ERROR is a failed check, with the reason unprefixed', () {
      final state = read('update_status_check_failed');
      expect(state, isA<TrueNasUpdateCheckFailed>());
      expect(
        (state as TrueNasUpdateCheckFailed).reason,
        'No releases match specified update profile',
      );
    });

    test('an ERROR with no reason is a failed check with none', () {
      final state = updateStateFromStatus({'code': 'ERROR'});
      expect(state, isA<TrueNasUpdateCheckFailed>());
      expect((state as TrueNasUpdateCheckFailed).reason, isNull);
    });

    test('an unknown code reads in sentence case, never raw', () {
      final state = read('update_status_unknown_code');
      expect(state, isA<TrueNasUpdateOther>());
      expect((state as TrueNasUpdateOther).text, 'Maintenance window');
    });

    test('an answer that is not an object is no state', () {
      expect(updateStateFromStatus(null), isNull);
      expect(updateStateFromStatus(true), isNull);
      expect(updateStateFromStatus({'status': null}), isNull);
    });
  });

  group('25.04 update.check_available', () {
    TrueNasUpdateState? read(String fixture) =>
        updateStateFromCheckAvailable(jsonFixtureMap('truenas/$fixture.json'));

    test('AVAILABLE carries the version', () {
      final state = read('update_check_25_04_available');
      expect(state, isA<TrueNasUpdateAvailable>());
      expect((state as TrueNasUpdateAvailable).version, '25.04.2.6');
    });

    test('UNAVAILABLE is up to date', () {
      expect(read('update_check_25_04_unavailable'), isA<TrueNasUpToDate>());
    });

    test('REBOOT_REQUIRED is a restart, not blank', () {
      expect(
        read('update_check_25_04_reboot_required'),
        isA<TrueNasUpdateRestartNeeded>(),
      );
    });

    test('HA_UNAVAILABLE is a failed check', () {
      expect(
        read('update_check_25_04_ha_unavailable'),
        isA<TrueNasUpdateCheckFailed>(),
      );
    });

    test('an unknown status reads in sentence case', () {
      expect(
        updateStateFromCheckAvailable({'status': 'SOMETHING_NEW'}),
        isA<TrueNasUpdateOther>().having(
          (state) => state.text,
          'text',
          'Something new',
        ),
      );
    });

    test('no status is no state', () {
      expect(updateStateFromCheckAvailable(const {}), isNull);
      expect(updateStateFromCheckAvailable(null), isNull);
    });
  });

  group('TrueNasInstallJob percent', () {
    TrueNasInstallJob job(double percent) => TrueNasInstallJob.fromJson({
      'id': 1,
      'state': 'RUNNING',
      'progress': {'percent': percent},
      'arguments': [{}],
    })!;

    test('99.6 reads 99, never 100 before the install is done', () {
      expect(job(99.6).percent, 99);
    });

    test('100 reads 100, and 40.4 reads 40', () {
      expect(job(100).percent, 100);
      expect(job(40.4).percent, 40);
    });
  });

  group('sentenceCaseCode', () {
    test('lowercases, spaces the underscores, capitalises the first word', () {
      expect(sentenceCaseCode('HA_UNAVAILABLE'), 'Ha unavailable');
      expect(sentenceCaseCode('  '), 'Unknown');
    });
  });
}
