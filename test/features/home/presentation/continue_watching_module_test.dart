// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/features/home/data/resume.dart';
import 'package:cupola/features/home/presentation/widgets/continue_watching_module.dart';
import 'package:cupola/features/services/domain/source_coverage.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/stream/domain/models/stream_item.dart';

import '../../../test_helpers/settings_scope.dart';

const _episode = StreamItem(
  id: 'e1',
  title: 'The Second Cycle',
  subtitle: 'Cosmos Laundromat\u00A0· S2\u00A0E3',
  kind: StreamItemKind.episode,
  posterPath: null,
  year: null,
  runtimeMs: 1500000,
  isPlayed: false,
  resumeOffsetMs: 1200000,
  unplayedChildCount: null,
  seasonNumber: 2,
  episodeNumber: 3,
);

/// Continue watching on the Home: what was started and not finished.
void main() {
  Future<void> pump(
    WidgetTester tester,
    HomeResume resume, {
    List<ServiceKey> configured = const [ServiceKey.jellyfin],
  }) async {
    tester.view.physicalSize = const Size(1170, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...await settingsScopeOverrides(configured: configured),
          homeResumeProvider.overrideWith((ref) async => resume),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme(),
          home: const Scaffold(
            body: SingleChildScrollView(child: HomeContinueWatchingModule()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the series, the episode, how long is left', (tester) async {
    await pump(tester, (
      rows: [
        (
          service: ServiceKey.jellyfin,
          instanceId: 'jellyfin',
          connectionName: null,
          item: _episode,
          also: const <ResumeCopy>[],
        ),
      ],
      coverage: SourceCoverage.answeredBy(ServiceKey.jellyfin),
      viewerMissing: const [],
    ));
    expect(find.text('Continue watching'), findsOne);
    expect(find.text('Jellyfin'), findsOne);
    expect(find.text('Cosmos Laundromat'), findsOne);
    expect(find.text('S2\u00A0E3\u00A0· The Second Cycle'), findsOne);
    expect(find.text('5\u00A0min left'), findsOne);
  });

  testWidgets('a Jellyfin that does not know who you are asks, once', (
    tester,
  ) async {
    await pump(tester, (
      rows: const [],
      coverage: SourceCoverage.none,
      viewerMissing: const ['jellyfin'],
    ));
    expect(find.text('Which Jellyfin user are you?'), findsOne);
    expect(
      find.text('A server key sees every user; pick yours once'),
      findsOne,
    );
  });

  testWidgets('nothing in progress and every server answered: no module', (
    tester,
  ) async {
    await pump(tester, (
      rows: const [],
      coverage: SourceCoverage.answeredBy(ServiceKey.jellyfin),
      viewerMissing: const [],
    ));
    expect(find.text('Continue watching'), findsNothing);
  });

  testWidgets('a title on two servers names both in its subtitle', (
    tester,
  ) async {
    await pump(
      tester,
      (
        rows: [
          (
            service: ServiceKey.emby,
            instanceId: 'emby',
            connectionName: null,
            item: _episode,
            also: const <ResumeCopy>[
              (
                service: ServiceKey.jellyfin,
                instanceId: 'jellyfin',
                connectionName: null,
              ),
            ],
          ),
        ],
        coverage: SourceCoverage.merge([
          SourceCoverage.answeredBy(ServiceKey.jellyfin),
          SourceCoverage.answeredBy(ServiceKey.emby),
        ]),
        viewerMissing: const [],
      ),
      configured: const [ServiceKey.jellyfin, ServiceKey.emby],
    );
    final both = [
      for (final service in mediaServers)
        if (service == ServiceKey.jellyfin || service == ServiceKey.emby)
          service.title,
    ].join(dotSeparator);
    expect(find.text(both), findsOne);
    expect(find.text('Cosmos Laundromat'), findsOne);
  });

  testWidgets('three titles on three servers draw three rows', (tester) async {
    final spring = StreamItem(
      id: 'spring',
      title: 'Spring',
      subtitle: '2019',
      kind: StreamItemKind.movie,
      posterPath: null,
      year: 2019,
      runtimeMs: 2400000,
      isPlayed: false,
      resumeOffsetMs: 360000,
      unplayedChildCount: null,
    );
    const sintel = StreamItem(
      id: 'sintel',
      title: 'Sintel',
      subtitle: '2010',
      kind: StreamItemKind.movie,
      posterPath: null,
      year: 2010,
      runtimeMs: 900000,
      isPlayed: false,
      resumeOffsetMs: 360000,
      unplayedChildCount: null,
    );
    await pump(
      tester,
      (
        rows: [
          (
            service: ServiceKey.emby,
            instanceId: 'emby',
            connectionName: null,
            item: _episode,
            also: const <ResumeCopy>[
              (
                service: ServiceKey.jellyfin,
                instanceId: 'jellyfin',
                connectionName: null,
              ),
            ],
          ),
          (
            service: ServiceKey.plex,
            instanceId: 'plex',
            connectionName: null,
            item: sintel,
            also: const <ResumeCopy>[],
          ),
          (
            service: ServiceKey.jellyfin,
            instanceId: 'jellyfin',
            connectionName: null,
            item: spring,
            also: const <ResumeCopy>[],
          ),
        ],
        coverage: SourceCoverage.none,
        viewerMissing: const [],
      ),
      configured: const [ServiceKey.jellyfin, ServiceKey.emby, ServiceKey.plex],
    );
    expect(find.text('Cosmos Laundromat'), findsOne);
    expect(find.text('Sintel'), findsOne);
    expect(find.text('Spring'), findsOne);
  });
}
