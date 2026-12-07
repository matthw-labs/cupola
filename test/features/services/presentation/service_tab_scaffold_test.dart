import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/glass_app_bar.dart';
import 'package:cupola/core/widgets/service_tab_bar.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/services/presentation/service_home_screen.dart';
import 'package:cupola/features/services/presentation/service_tab_scaffold.dart';
import 'package:cupola/features/qbittorrent/presentation/widgets/qbittorrent_actions_bar.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';

void main() {
  group('serviceTabOf / isServiceTabRoot', () {
    test('reads the tab off the path', () {
      expect(
        serviceTabOf(ServiceKey.radarr, '/stack/radarr/library'),
        ServiceTab.library,
      );
      expect(
        serviceTabOf(ServiceKey.radarr, '/stack/radarr/library/movie/42'),
        ServiceTab.library,
      );
    });

    test('a tab another service owns is not this service\'s', () {
      // `rss` is a qBittorrent view. A link naming it under Radarr is not a
      // place on Radarr, and answering with the tab would light a bar entry
      // that does not exist.
      expect(serviceTabOf(ServiceKey.radarr, '/stack/radarr/rss'), isNull);
      expect(
        serviceTabOf(ServiceKey.qbittorrent, '/stack/qbittorrent/rss'),
        ServiceTab.rss,
      );
    });

    test('another service\'s path is not read as this one\'s', () {
      expect(serviceTabOf(ServiceKey.radarr, '/stack/sonarr/library'), isNull);
      expect(serviceTabOf(ServiceKey.radarr, '/stack/radarr'), isNull);
      expect(serviceTabOf(ServiceKey.radarr, '/stack'), isNull);
    });

    test('a tab root is three segments; a pushed page is more', () {
      // The band the shell draws asks exactly this question, because it cannot
      // be covered by the page that wants it gone.
      expect(
        isServiceTabRoot(ServiceKey.radarr, '/stack/radarr/library'),
        isTrue,
      );
      expect(
        isServiceTabRoot(ServiceKey.radarr, '/stack/radarr/library/movie/42'),
        isFalse,
      );
    });

    test(
      'TrueNAS storage is a tab root; its pool is a page pushed from it',
      () {
        expect(
          serviceTabOf(ServiceKey.truenas, '/stack/truenas/storage'),
          ServiceTab.storage,
        );
        expect(
          isServiceTabRoot(ServiceKey.truenas, '/stack/truenas/storage'),
          isTrue,
        );
        expect(
          isServiceTabRoot(
            ServiceKey.truenas,
            '/stack/truenas/storage/pool/tank',
          ),
          isFalse,
        );
      },
    );
  });

  group('ServiceTabScaffold', () {
    // The inset a notched iPhone or a cutout Android hands the app. Zero on
    // the default test surface, which is the whole reason the bar could sit an
    // inset too high for as long as it did.
    const topInset = 47.0;

    Future<void> pump(
      WidgetTester tester,
      ServiceKey service, {
      double inset = 0,
    }) => tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(padding: EdgeInsets.only(top: inset)),
            child: Scaffold(
              body: ServiceTabScaffold(
                service: service,
                tab: ServiceTab.overview,
                child: const Text('tab content'),
              ),
            ),
          ),
        ),
      ),
    );

    /// The whole chrome as the shell draws it: the band over the bar over the
    /// tab's own page, which is the only arrangement that can be asked whether
    /// the two bands overlap.
    Future<void> pumpUnderTheBand(
      WidgetTester tester, {
      required double inset,
    }) => tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentSettingsProvider.overrideWith((ref) => const SettingsModel()),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(padding: EdgeInsets.only(top: inset)),
              child: Scaffold(
                body: ServiceHomeScreen(
                  service: ServiceKey.radarr,
                  child: const ServiceTabScaffold(
                    service: ServiceKey.radarr,
                    tab: ServiceTab.overview,
                    child: Text('tab content'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    Rect bandRect(WidgetTester tester) => tester.getRect(
      find.ancestor(
        of: find.byKey(const ValueKey('service-home-title-radarr')),
        matching: find.byType(GlassSurface),
      ),
    );

    Rect barRect(WidgetTester tester) => tester.getRect(
      find.ancestor(
        of: find.byType(ServiceTabBar),
        matching: find.byType(GlassSurface),
      ),
    );

    testWidgets('draws the bar over the tab\'s content', (tester) async {
      await pump(tester, ServiceKey.radarr);

      expect(find.text('tab content'), findsOneWidget);
      expect(find.byType(ServiceTabBar), findsOneWidget);
    });

    testWidgets('the bar sits under the shell\'s band, not over it', (
      tester,
    ) async {
      // The service app bar is drawn by the shell above every branch; this one
      // is drawn by the branch. They stack, they do not overlap.
      await pump(tester, ServiceKey.radarr);

      expect(tester.getTopLeft(find.byType(ServiceTabBar)).dy, kToolbarHeight);
    });

    testWidgets('the top inset pushes the bar down with the band', (
      tester,
    ) async {
      // The band consumes the inset, so it is drawn an inset lower than
      // `kToolbarHeight` alone would say. A bar pinned to the bare constant
      // ends up underneath it by exactly the inset, on every notched iPhone
      // and every cutout Android, invisibly, because a test surface with no
      // inset cannot tell the two numbers apart.
      await pump(tester, ServiceKey.radarr, inset: topInset);

      expect(
        tester.getTopLeft(find.byType(ServiceTabBar)).dy,
        topInset + kToolbarHeight,
      );
    });

    testWidgets('the band and the bar meet, on a surface with an inset', (
      tester,
    ) async {
      await pumpUnderTheBand(tester, inset: topInset);

      final band = bandRect(tester);
      final bar = barRect(tester);

      // Flush: the bar starts exactly where the band ends. Not less: that is
      // the overlap, and not more, which would be a strip of unclaimed
      // gradient between two bands that read as one surface.
      expect(band.bottom, topInset + kToolbarHeight);
      expect(bar.top, band.bottom);
      expect(bar.overlaps(band), isFalse);

      // And the pair ends where every hosted screen reserves room to: its own
      // inset (from a `SafeArea` or from `MediaQuery`) plus the chrome height
      // the router hands it as `topPadding`.
      expect(bar.bottom, topInset + kToolbarHeight + ServiceTabBar.height);
    });

    testWidgets('with no inset the two still meet', (tester) async {
      // The regression this replaces: the pair was only ever flush here.
      await pumpUnderTheBand(tester, inset: 0);

      expect(barRect(tester).top, bandRect(tester).bottom);
      expect(bandRect(tester).bottom, kToolbarHeight);
    });

    testWidgets('TrueNAS draws its bar and its tab content', (tester) async {
      await pump(tester, ServiceKey.truenas);

      expect(find.text('tab content'), findsOneWidget);
      expect(find.byType(ServiceTabBar), findsOneWidget);
    });
  });

  group('on a desktop window the tab row is the header', () {
    Future<void> pumpDesktop(
      WidgetTester tester,
      ServiceKey service, {
      ServiceTab tab = ServiceTab.overview,
    }) => tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentSettingsProvider.overrideWith((ref) => const SettingsModel()),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(
            body: ServiceHomeScreen(
              service: service,
              child: ServiceTabScaffold(
                service: service,
                tab: tab,
                // Full-size, like every hosted screen: the shell's Stack takes
                // the size of this child.
                child: const SizedBox.expand(child: Text('tab content')),
              ),
            ),
          ),
        ),
      ),
    );

    testWidgets('no band: the bar sits at the top and names the service', (
      tester,
    ) async {
      await _onPlatform(TargetPlatform.macOS, () async {
        await pumpDesktop(tester, ServiceKey.radarr);

        expect(
          find.byKey(const ValueKey('service-home-title-radarr')),
          findsNothing,
        );
        expect(tester.getTopLeft(find.byType(ServiceTabBar)).dy, 0);
        expect(
          find.byKey(const ValueKey('service-bar-title-radarr')),
          findsOneWidget,
        );
      });
    });

    testWidgets('the service name is the page heading', (tester) async {
      await _onPlatform(TargetPlatform.macOS, () async {
        final semantics = tester.ensureSemantics();
        try {
          await pumpDesktop(tester, ServiceKey.radarr);
          final data = tester
              .getSemantics(
                find.byKey(const ValueKey('service-bar-title-radarr')),
              )
              .getSemanticsData();
          expect(data.flagsCollection.isHeader, isTrue);
        } finally {
          semantics.dispose();
        }
      });
    });

    testWidgets('a service\'s own instrument moves into the row', (
      tester,
    ) async {
      await _onPlatform(TargetPlatform.macOS, () async {
        await pumpDesktop(tester, ServiceKey.qbittorrent);

        expect(
          find.descendant(
            of: find.byType(ServiceTabBar),
            matching: find.byType(QbittorrentActionsBar),
          ),
          findsOneWidget,
        );
      });
    });

    testWidgets('TrueNAS has a tab row, so the row is its header', (
      tester,
    ) async {
      await _onPlatform(TargetPlatform.macOS, () async {
        await pumpDesktop(tester, ServiceKey.truenas);

        expect(find.byType(ServiceTabBar), findsOneWidget);
        expect(
          find.byKey(const ValueKey('service-home-title-truenas')),
          findsNothing,
        );
      });
    });

    testWidgets(
      'the hosted screen\'s first line sits under the bar, with air',
      (tester) async {
        // A hosted screen reserves the phone's band and bar, whatever window it
        // is in. On the desktop the band is not drawn, so the first line must
        // land under the bar, not 56pt lower, where the band would be: and
        // `AppSpacing.md` below the bar's edge, so the opaque header does not
        // sit glued to the first line.
        await _onPlatform(TargetPlatform.macOS, () async {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                currentSettingsProvider.overrideWith(
                  (ref) => const SettingsModel(),
                ),
              ],
              child: MaterialApp(
                theme: AppTheme.darkTheme(),
                home: const Scaffold(
                  body: ServiceTabScaffold(
                    service: ServiceKey.radarr,
                    tab: ServiceTab.overview,
                    child: SizedBox.expand(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            height: kToolbarHeight + ServiceTabBar.height,
                          ),
                          Text('first line'),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );

          expect(
            tester.getTopLeft(find.text('first line')).dy,
            ServiceTabBar.height + AppSpacing.md,
          );
        });
      },
    );

    testWidgets('narrowed into the phone layout, the band comes back', (
      tester,
    ) async {
      await _onPlatform(TargetPlatform.macOS, () async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1200, 800);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await pumpDesktop(tester, ServiceKey.radarr);
        expect(
          find.byKey(const ValueKey('service-home-title-radarr')),
          findsNothing,
        );

        tester.view.physicalSize = const Size(600, 800);
        await tester.pump();

        expect(
          find.byKey(const ValueKey('service-home-title-radarr')),
          findsOneWidget,
        );
        expect(
          tester.getTopLeft(find.byType(ServiceTabBar)).dy,
          kToolbarHeight,
        );
      });
    });
  });
}

/// Runs [body] as if the app were on [platform], and always puts it back
/// inside the body, since the binding checks foundation debug variables before
/// any tear-down runs.
Future<void> _onPlatform(
  TargetPlatform platform,
  Future<void> Function() body,
) async {
  debugDefaultTargetPlatformOverride = platform;
  try {
    await body();
  } finally {
    debugDefaultTargetPlatformOverride = null;
  }
}
