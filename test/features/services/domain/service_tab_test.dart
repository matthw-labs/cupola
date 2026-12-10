import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

void main() {
  group('serviceTabs', () {
    test('every service in the registry has a bar, TrueNAS included', () {
      // Exhaustive, so a service added to the registry cannot ship without a
      // bar. TrueNAS has five tabs: its sections are views of them.
      for (final service in ServiceKey.values) {
        expect(tabsFor(service), isNotNull, reason: service.name);
      }
      expect(tabsFor(ServiceKey.truenas), [
        ServiceTab.overview,
        ServiceTab.apps,
        ServiceTab.storage,
        ServiceTab.protection,
        ServiceTab.system,
      ]);
    });

    test('Overview is always first', () {
      // Opening a service always lands on Overview, and it alone carries the
      // identity block and the readouts. A bar that started anywhere else
      // would put a user somewhere they did not ask to be.
      for (final entry in serviceTabs.entries) {
        expect(entry.value.first, ServiceTab.overview, reason: entry.key.name);
      }
    });

    test('no bar exceeds six tabs', () {
      // Past six the bar stops being a bar. Three of the answered decisions
      // exist to hold this line: Lidarr merged Artists and Albums, Bazarr
      // folded Blacklist into History, Prowlarr moved Apps into its own
      // settings page, so a seventh entry here means one of them was undone.
      for (final entry in serviceTabs.entries) {
        expect(
          entry.value.length,
          lessThanOrEqualTo(6),
          reason: entry.key.name,
        );
      }
    });

    test('no service repeats a tab', () {
      for (final entry in serviceTabs.entries) {
        expect(
          entry.value.toSet().length,
          entry.value.length,
          reason: entry.key.name,
        );
      }
    });

    test('segments are unique and URL-safe', () {
      final segments = <String>{};
      for (final tab in ServiceTab.values) {
        expect(segments.add(tab.segment), isTrue, reason: tab.name);
        expect(
          RegExp(r'^[a-z0-9-]+$').hasMatch(tab.segment),
          isTrue,
          reason: '${tab.name} -> ${tab.segment}',
        );
      }
    });

    test('a segment resolves back to its tab', () {
      for (final tab in ServiceTab.values) {
        expect(ServiceTab.fromSegment(tab.segment), tab);
      }
      expect(ServiceTab.fromSegment('not-a-tab'), isNull);
    });

    test('the labels English does not title-case are spelled out', () {
      // The reason this vocabulary exists. A breadcrumb that title-cases the
      // path segment prints `Vms` and `Rss`, which is how nobody writes them
      // and how no other surface in the app said them.
      expect(ServiceTab.vms.label, 'VMs');
      expect(ServiceTab.rss.label, 'RSS');
      expect(ServiceTab.proxyHosts.label, 'Proxy hosts');
      expect(ServiceTab.accessLists.label, 'Access lists');
      expect(ServiceTab.auditLog.label, 'Audit log');
    });

    test('SABnzbd orders Feeds after Servers, as NZBGet does', () {
      expect(tabsFor(ServiceKey.sabnzbd), [
        ServiceTab.overview,
        ServiceTab.queue,
        ServiceTab.history,
        ServiceTab.servers,
        ServiceTab.feeds,
      ]);
    });

    test('the four arrs share one bar, exactly', () {
      // Same record types in the same order, so a user who has learned Radarr
      // has learned Sonarr.
      final radarr = tabsFor(ServiceKey.radarr);
      for (final service in [
        ServiceKey.sonarr,
        ServiceKey.lidarr,
        ServiceKey.readarr,
      ]) {
        expect(tabsFor(service), radarr, reason: service.name);
      }
    });
  });

  group('readsInWell', () {
    // Pinned tab by tab, so a new tab or a changed screen is a decision here.
    // True: a column of rows, read top to bottom, in the reading well.
    // False: a poster wall, a grid, a terminal, the Overview's two columns,
    // and TrueNAS's System hub (a grid of tiles).
    test('every tab is decided', () {
      final inWell = {
        for (final tab in ServiceTab.values)
          if (tab.readsInWell) tab,
      };
      final outOfWell = ServiceTab.values.toSet().difference(inWell);
      expect(outOfWell, {
        ServiceTab.overview,
        ServiceTab.library,
        ServiceTab.series,
        ServiceTab.movies,
        ServiceTab.terminal,
        ServiceTab.system,
      });
    });

    test('the lists of rows read in the well', () {
      for (final tab in [
        ServiceTab.requests,
        ServiceTab.calendar,
        ServiceTab.queue,
        ServiceTab.wanted,
        ServiceTab.history,
        ServiceTab.providers,
        ServiceTab.rss,
        ServiceTab.indexers,
        ServiceTab.stacks,
        ServiceTab.live,
        ServiceTab.violations,
        ServiceTab.libraries,
        ServiceTab.proxyHosts,
        ServiceTab.apps,
      ]) {
        expect(tab.readsInWell, isTrue, reason: tab.name);
      }
    });
  });
}
