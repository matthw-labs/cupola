import 'package:flutter_test/flutter_test.dart';
import 'package:cupola/features/services/domain/services_semantics.dart';

void main() {
  group('a line made for the eye, spoken', () {
    test('a figure nobody answered is unavailable, never a dash', () {
      expect(joinSpokenParts(['Session ratio', '—']), startsWith('Session'));
      expect(joinSpokenParts(['Session ratio', '—']), endsWith('unavailable'));
      expect(joinSpokenParts(['Stopped', 'Ratio —']), endsWith('unavailable'));
    });

    test('a dash inside a title is the title’s', () {
      const title = 'Alien \u2014 The Cut';
      expect(joinSpokenParts([title, 'tv']), '$title, tv');
    });

    test('a dash among dotted facts names nothing, and is left out', () {
      expect(
        spokenFromDotted('torrent\u00A0· private\u00A0· —'),
        'torrent, private',
      );
      expect(spokenFromDotted('next 7 days\u00A0· —'), 'next 7 days');
    });

    test('sentences and fragments each end once', () {
      expect(
        joinSpokenSentences([
          'Dune is stuck at 47%',
          'Nothing has arrived for 2 days.',
          null,
          'qBittorrent',
          'Last scrub: —',
        ]),
        'Dune is stuck at 47 percent. Nothing has arrived for 2 days. '
        'qBittorrent. Last scrub: unavailable',
      );
    });
  });

  group('serviceMatrixCellValue', () {
    test('leads with reachability, then the signal, then the host', () {
      expect(
        serviceMatrixCellValue(
          statusLabel: 'Online',
          signalSpoken: 'Missing 12',
          host: 'radarr.local:7878',
        ),
        'Online, Missing 12, radarr.local:7878',
      );
    });

    test('drops the signal while the metric is still resolving', () {
      expect(
        serviceMatrixCellValue(
          statusLabel: 'Checking',
          signalSpoken: null,
          host: 'radarr.local:7878',
        ),
        'Checking, radarr.local:7878',
      );
    });

    test('says only the state when a service has no host configured', () {
      expect(
        serviceMatrixCellValue(
          statusLabel: 'Offline',
          signalSpoken: null,
          host: '',
        ),
        'Offline',
      );
    });
  });

  group('serviceDomainBandValue', () {
    test('a band announces its size and nothing else', () {
      // It used to carry the offline services too, because a folded band was a
      // strip of bare glyphs and an unlit tile says nothing to a screen reader.
      // The compact cards that replaced the strip are labelled nodes of their
      // own, so repeating it here would say "Lidarr did not answer." twice on
      // the way into the band.
      expect(serviceDomainBandValue(serviceCount: 6), '6 services');
    });

    test('agrees in number', () {
      expect(serviceDomainBandValue(serviceCount: 1), '1 service');
    });
  });

  group('servicesSectionOfflineMessage', () {
    test('shares the band sentence but names fewer sources', () {
      // It sits in a 176pt rail as a footnote to a band the user has already
      // scrolled past, not across the full width as the primary warning.
      expect(
        servicesSectionOfflineMessage(const ['Radarr', 'Sonarr', 'Lidarr']),
        "Radarr, Sonarr and 1 other did not answer.",
      );
    });
  });

  group('servicesAlertBandMessage', () {
    test('a single offender is named on its own', () {
      expect(servicesAlertBandMessage(['Dockge']), "Dockge did not answer.");
    });

    test('two are joined with "and", not a trailing comma', () {
      expect(
        servicesAlertBandMessage(['Dockge', 'TrueNAS']),
        "Dockge and TrueNAS did not answer.",
      );
    });

    test('three are listed in full', () {
      expect(
        servicesAlertBandMessage(['Dockge', 'TrueNAS', 'Unraid']),
        "Dockge, TrueNAS and Unraid did not answer.",
      );
    });

    test('more than three fold into "and n others"', () {
      expect(
        servicesAlertBandMessage([
          'Dockge',
          'TrueNAS',
          'Unraid',
          'Bazarr',
          'Prowlarr',
        ]),
        "Dockge, TrueNAS, Unraid and 2 others did not answer.",
      );
    });

    test('exactly one hidden offender is singular', () {
      expect(
        servicesAlertBandMessage(['Dockge', 'TrueNAS', 'Unraid', 'Bazarr']),
        "Dockge, TrueNAS, Unraid and 1 other did not answer.",
      );
    });

    test('an empty list produces no sentence at all', () {
      // The band renders nothing in this state; a stray "did not answer."
      // would be worse than silence.
      expect(servicesAlertBandMessage([]), isEmpty);
      expect(servicesAlertBandMessage(['', '   ']), isEmpty);
    });
  });

  test('a band away from home counts the services only at home once', () {
    expect(
      serviceDomainHealthLine(
        clean: 0,
        total: 2,
        qualifiers: const [
          'Radarr needs you',
          'Sonarr needs you',
          'Lidarr checking',
        ],
        onlyAtHome: 4,
      ),
      '0 of 2 clean\u00A0· Radarr needs you\u00A0· Sonarr needs you\u00A0· 1 other\u00A0· '
      '4 only at home',
    );
  });

  group('addServiceLine', () {
    test('one name stands alone', () {
      expect(addServiceLine(['Bazarr']), 'Bazarr');
    });

    test('two names join with and', () {
      expect(addServiceLine(['Bazarr', 'Readarr']), 'Bazarr and Readarr');
    });

    test('three names list with commas and then and', () {
      expect(
        addServiceLine(['Bazarr', 'Readarr', 'Plex']),
        'Bazarr, Readarr and Plex',
      );
    });

    test('four names name two and count the two left', () {
      expect(
        addServiceLine(['Bazarr', 'Readarr', 'Plex', 'Emby']),
        'Bazarr, Readarr and 2 more',
      );
    });

    test('fourteen names name the first two and count the twelve after', () {
      expect(
        addServiceLine([
          'Seerr',
          'Transmission',
          'TrueNAS',
          'Dockge',
          'Prowlarr',
          'Readarr',
          'SABnzbd',
          'NZBGet',
          'Unraid',
          'Proxy Manager',
          'Jellyfin',
          'Plex',
          'Emby',
          'Tracearr',
        ]),
        'Seerr, Transmission and 12 more',
      );
    });

    test('no name leaves nothing to say', () {
      expect(addServiceLine(const []), isEmpty);
    });
  });
}
