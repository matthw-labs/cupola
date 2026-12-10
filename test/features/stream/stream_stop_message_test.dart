/// A confirmed stop still goes ahead when the page goes away while its
/// message is in flight: the stop was the user's decision, the message only
/// a courtesy before it.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/features/jellyfin/data/jellyfin_client.dart';
import 'package:cupola/features/jellyfin/presentation/jellyfin_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/stream/domain/models/stream_session.dart';
import 'package:cupola/features/stream/domain/stream_server_client.dart';
import 'package:cupola/features/stream/presentation/stream_connection_provider.dart';
import 'package:cupola/features/stream/presentation/widgets/stream_now_playing_section.dart';

import '../../test_helpers/tooltip_finders.dart';

const _session = StreamSession(
  id: 's-1',
  userName: 'Anna',
  title: 'Sintel',
  subtitle: null,
  deviceLabel: 'Living room TV',
  posterPath: null,
  playMethod: StreamPlayMethod.directPlay,
  transcodeReasons: [],
  bitrate: null,
  bitrateIsNominal: true,
  progress: 0.4,
  isPaused: false,
  remaining: Duration(minutes: 9),
);

/// The remote control whose message is held in flight by the test.
class _Remote implements JellyfinClient {
  final gate = Completer<void>();

  @override
  Future<void> sendMessage(
    String sessionId, {
    required String text,
    String header = '',
    int timeoutMs = 0,
  }) => gate.future;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The stop client, recording the stops it is asked for.
class _StopServer implements StreamServerClient {
  final stops = <String>[];

  @override
  Future<void> stopSession(String sessionId) async => stops.add(sessionId);

  @override
  Future<List<StreamSession>> getSessions() async => const [];

  @override
  StreamImageSource? imageFor(String posterPath, {int? width}) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('a stop confirmed with a message survives the page going away '
      'while the message fails', (tester) async {
    final remote = _Remote();
    final server = _StopServer();
    tester.view.physicalSize = const Size(500, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          jellyfinClientForProvider.overrideWith((ref, instanceId) => remote),
          streamClientForProvider.overrideWith((ref, key) => server),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme(),
          themeAnimationDuration: Duration.zero,
          home: const Scaffold(
            body: StreamNowPlayingSection(
              service: ServiceKey.jellyfin,
              sessions: AsyncData([_session]),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byUiTooltip('Stop this playback'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Dinner in ten minutes');
    await tester.tap(find.widgetWithText(FilledButton, 'Stop playback'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Back out of the page while the message is still in flight, then let
    // the message fail.
    await tester.pumpWidget(const SizedBox.shrink());
    remote.gate.completeError(Exception('the player did not answer'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));

    expect(server.stops, ['s-1']);
  });
}
