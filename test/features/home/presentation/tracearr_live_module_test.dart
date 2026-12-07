/// Tracearr Live on the Home: off until the person adds it, four rows with the
/// transcodes first, and the shared states of a module whose source did not
/// answer or is only reachable at home.
library;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:cupola/core/capability/audience.dart';
import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/widgets/app_bottom_sheet.dart';
import 'package:cupola/features/home/domain/home_module.dart';
import 'package:cupola/features/home/presentation/widgets/tracearr_live_module.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/service_only_at_home.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';
import 'package:cupola/features/tracearr/domain/models/tracearr_enums.dart';
import 'package:cupola/features/tracearr/domain/models/tracearr_playback.dart';
import 'package:cupola/features/tracearr/domain/models/tracearr_stream.dart';
import 'package:cupola/features/tracearr/presentation/tracearr_live_provider.dart';
import 'package:cupola/features/tracearr/presentation/tracearr_person_provider.dart';
import 'package:cupola/features/tracearr/presentation/tracearr_session_sheet.dart';

import '../../../test_helpers/settings_scope.dart';

TracearrStream _stream(
  String id,
  String title, {
  String person = 'Anna',
  String device = 'Living Room TV',
  bool transcode = false,
  String? videoDecision,
  String? audioDecision = 'directplay',
  int? progressMs = 600000,
  int? durationMs = 2400000,
  int? bitrate,
  String? codec,
  int? height,
  TracearrStreamState state = TracearrStreamState.playing,
}) => TracearrStream(
  id: id,
  person: TracearrPerson(name: person),
  media: TracearrMedia(
    type: TracearrMediaType.movie,
    title: title,
    durationMs: durationMs,
  ),
  device: TracearrDevice(device: device),
  quality: TracearrQuality(
    isTranscode: transcode,
    videoDecision: videoDecision == null
        ? null
        : TracearrDecision.fromWire(videoDecision),
    audioDecision: audioDecision == null
        ? null
        : TracearrDecision.fromWire(audioDecision),
    bitrate: bitrate,
    output: TracearrMediaFormat(videoCodecDisplay: codec, height: height),
  ),
  state: state,
  progressMs: progressMs ?? 0,
);

TracearrStreams _streams(List<TracearrStream> rows) => TracearrStreams(
  streams: rows,
  summary: TracearrStreamSummary(
    total: rows.length,
    transcodes: rows.where((row) => row.quality.isTranscode).length,
  ),
);

class _ScriptedLive extends TracearrLiveNotifier {
  _ScriptedLive(this.data);

  final TracearrStreams data;

  @override
  Future<TracearrStreams> build() async => data;
}

class _FailedLive extends TracearrLiveNotifier {
  _FailedLive(this.error);

  final Object error;

  @override
  Future<TracearrStreams> build() async {
    throw error;
  }
}

/// Succeeds once, then fails: a real error arriving over a snapshot the Home
/// already drew.
class _FlakyLive extends TracearrLiveNotifier {
  _FlakyLive(this.first, this.error);

  static int builds = 0;

  final TracearrStreams first;
  final Object error;

  @override
  Future<TracearrStreams> build() async {
    builds++;
    if (builds == 1) return first;
    throw error;
  }
}

void main() {
  test(
    'operator only, off until the person adds it, fed by Tracearr alone',
    () {
      final module = HomeModule.tracearrLive;
      expect(module.audience, Audience.operator);
      expect(module.defaultOn, isFalse);
      expect(module.services, [ServiceKey.tracearr]);
      expect(
        HomeModule.of(Audience.requester),
        isNot(contains(HomeModule.tracearrLive)),
      );
    },
  );

  Future<List<String>> pump(
    WidgetTester tester, {
    required TracearrStreams data,
    TracearrLiveNotifier Function()? live,
    List<ServiceKey> configured = const [ServiceKey.tracearr],
    List<Override> overrides = const [],
    SettingsModel Function(SettingsModel settings)? customize,
  }) async {
    final visited = <String>[];
    tester.view.physicalSize = const Size(1170, 4200);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: ListView(children: const [HomeTracearrLiveModule()]),
          ),
        ),
        GoRoute(
          path: '/stack/:rest(.*)',
          builder: (_, state) {
            visited.add(state.uri.path);
            return const SizedBox.shrink();
          },
        ),
        GoRoute(
          path: '/stack',
          builder: (_, state) {
            visited.add(state.uri.path);
            return const SizedBox.shrink();
          },
        ),
        GoRoute(
          path: '/settings/:rest(.*)',
          builder: (_, state) {
            visited.add(state.uri.path);
            return const SizedBox.shrink();
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...await settingsScopeOverrides(
            configured: configured,
            customize: customize,
          ),
          tracearrLiveProvider.overrideWith(live ?? () => _ScriptedLive(data)),
          ...overrides,
        ],
        child: MaterialApp.router(
          theme: AppTheme.darkTheme(),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return visited;
  }

  testWidgets('the count, the transcodes, and four rows with the transcodes '
      'first and each group in Tracearr\'s order', (tester) async {
    final data = _streams([
      _stream('direct-1', 'Arrival'),
      _stream(
        'transcode-1',
        'The Lantern Keeper',
        device: 'TV',
        transcode: true,
        videoDecision: 'transcode',
        bitrate: 8200,
        codec: 'H.264',
        height: 1080,
      ),
      _stream('direct-2', 'Sintel'),
      _stream(
        'transcode-2',
        'Severance',
        transcode: true,
        videoDecision: 'transcode',
        bitrate: 4000,
        codec: 'H.264',
        height: 720,
      ),
      _stream('direct-3', 'Dune: Part Two'),
      _stream('direct-4', 'The Bear'),
    ]);

    await pump(tester, data: data);

    expect(find.text('Tracearr Live'), findsOne);
    expect(find.text('6 streams\u00A0· 2 transcodes'), findsOne);
    expect(find.text('See all 6'), findsOne);

    // Four rows: both transcodes, then the first two direct plays.
    for (final title in [
      'The Lantern Keeper',
      'Severance',
      'Arrival',
      'Sintel',
    ]) {
      expect(find.text(title), findsOne, reason: title);
    }
    expect(find.text('Dune: Part Two'), findsNothing);
    expect(find.text('The Bear'), findsNothing);

    final tops = [
      for (final title in [
        'The Lantern Keeper',
        'Severance',
        'Arrival',
        'Sintel',
      ])
        tester.getTopLeft(find.text(title)).dy,
    ];
    expect(tops, orderedEquals([...tops]..sort()));

    // What a row says: the viewer and the screen, the time left, how it
    // reaches them, and the output and bitrate Tracearr supplied.
    expect(find.text('Anna\u00A0· Living Room TV'), findsWidgets);
    expect(find.text('30\u00A0min left'), findsWidgets);
    expect(find.textContaining('8.2\u00A0Mbps', findRichText: true), findsOne);
    expect(find.textContaining('1080p H.264', findRichText: true), findsOne);
    // The time sits at the far end of the viewer line when both fit.
    final viewer = find.text('Anna\u00A0· TV');
    final time = find.text('30\u00A0min left').first;
    expect(tester.getTopLeft(time).dy, tester.getTopLeft(viewer).dy);
    expect(
      tester.getTopLeft(time).dx,
      greaterThan(tester.getTopLeft(viewer).dx),
    );
    // No bitrate or output stated: the line keeps the method alone.
    expect(find.text('See all 6'), findsOne);
  });

  testWidgets('a stream with no quality detail keeps the method alone, with '
      'no stray separator', (tester) async {
    await pump(tester, data: _streams([_stream('plain', 'Sintel')]));

    expect(find.text('Direct play', findRichText: true), findsOne);
    expect(
      find.textContaining('Direct play\u00A0·', findRichText: true),
      findsNothing,
    );
  });

  testWidgets('a row is one target, and it opens Tracearr\'s session sheet', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final data = _streams([
      _stream(
        'transcode-1',
        'The Lantern Keeper',
        transcode: true,
        videoDecision: 'transcode',
      ),
    ]);
    await pump(
      tester,
      data: data,
      overrides: [
        tracearrPersonIdProvider.overrideWith((ref, who) async => null),
      ],
    );

    expect(
      tester.getSemantics(find.text('The Lantern Keeper')),
      isSemantics(isButton: true, hasTapAction: true),
    );

    await tester.tap(find.text('The Lantern Keeper'));
    await tester.pumpAndSettle();

    expect(find.byType(AppBottomSheet), findsOne);
    expect(find.byType(TracearrSessionBody), findsOne);
    semantics.dispose();
  });

  testWidgets('nobody watching, and Tracearr answered: no module at all', (
    tester,
  ) async {
    await pump(tester, data: _streams(const []));
    expect(find.text('Tracearr Live'), findsNothing);
    expect(find.text('See all 0'), findsNothing);
  });

  testWidgets('switched on without Tracearr, it asks for Tracearr', (
    tester,
  ) async {
    await pump(tester, data: _streams(const []), configured: const []);

    expect(find.text('Set up Tracearr to see what is playing'), findsOne);
    expect(find.text('Set up Tracearr'), findsOne);
  });

  testWidgets('away from home, Tracearr is asked only there: a grey line and '
      'no Retry', (tester) async {
    await pump(
      tester,
      data: _streams(const []),
      live: () => _FailedLive(const ServiceOnlyAtHome(ServiceKey.tracearr)),
    );

    expect(find.textContaining('only works at home'), findsOne);
    expect(find.text('Retry'), findsNothing);
  });

  testWidgets('a Tracearr that did not answer keeps the module, with Retry', (
    tester,
  ) async {
    await pump(
      tester,
      data: _streams(const []),
      live: () => _FailedLive(
        const ClassifiedFailure(ServiceFailureReason.unreachable),
      ),
    );

    expect(find.textContaining('Tracearr did not answer'), findsOne);
    expect(find.text('Retry'), findsOne);
  });

  testWidgets('a failure after a good snapshot is a failure, not stale rows', (
    tester,
  ) async {
    final data = _streams([_stream('one', 'The Lantern Keeper')]);
    _FlakyLive.builds = 0;
    await pump(
      tester,
      data: data,
      live: () => _FlakyLive(
        data,
        const ClassifiedFailure(ServiceFailureReason.unreachable),
      ),
    );
    expect(find.text('The Lantern Keeper'), findsOne);
    expect(_FlakyLive.builds, 1);

    ProviderScope.containerOf(
      tester.element(find.byType(HomeTracearrLiveModule)),
    ).invalidate(tracearrLiveProvider);
    await tester.pumpAndSettle();

    expect(_FlakyLive.builds, 2);
    expect(find.textContaining('Tracearr did not answer'), findsOne);
    expect(find.text('The Lantern Keeper'), findsNothing);
  });

  testWidgets('the failure names the connection in view', (tester) async {
    const other = ServiceInstance(
      id: 'tracearr-b',
      service: ServiceKey.tracearr,
      label: 'B',
      url: 'https://tracearr-b.test',
      credential: 'key-b',
    );
    await pump(
      tester,
      data: _streams(const []),
      customize: (settings) =>
          SettingsModel(instances: [...settings.instances, other]),
      live: () => _FailedLive(
        const ClassifiedFailure(ServiceFailureReason.unreachable),
      ),
      overrides: [
        initialActiveInstancesProvider.overrideWithValue({
          ServiceKey.tracearr: other.id,
        }),
      ],
    );

    expect(find.textContaining('Tracearr B did not answer'), findsOne);
  });

  testWidgets('See all goes to Tracearr\'s Live, the page behind the count', (
    tester,
  ) async {
    final visited = await pump(
      tester,
      data: _streams([for (var i = 0; i < 5; i++) _stream('s$i', 'Title $i')]),
    );

    await tester.tap(find.text('See all 5'));
    await tester.pumpAndSettle();

    expect(visited, [ServiceRoutes.tracearrLive]);
  });

  testWidgets('a paused viewer is said, and no time is invented', (
    tester,
  ) async {
    await pump(
      tester,
      data: _streams([
        _stream(
          'paused',
          'Paused Title',
          state: TracearrStreamState.paused,
          durationMs: null,
        ),
      ]),
    );

    expect(find.text('Paused'), findsOne);
    expect(find.textContaining('left'), findsNothing);
  });

  testWidgets('a stream with no decision says Playing, not a method it did '
      'not state', (tester) async {
    await pump(
      tester,
      data: _streams([
        _stream(
          'unknown',
          'Unknown Title',
          videoDecision: null,
          audioDecision: null,
        ),
      ]),
    );

    expect(find.textContaining('Playing', findRichText: true), findsOne);
  });
}
