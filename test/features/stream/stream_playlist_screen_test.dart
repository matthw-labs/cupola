import 'package:dio/dio.dart' show CancelToken, DioException, RequestOptions;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:go_router/go_router.dart';

import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/features/jellyfin/presentation/jellyfin_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/stream/domain/models/stream_item.dart';
import 'package:cupola/features/stream/domain/models/stream_playlist_page.dart';
import 'package:cupola/features/stream/domain/stream_server_client.dart';
import 'package:cupola/features/stream/presentation/stream_playlist_screen.dart';
import 'package:cupola/features/stream/presentation/widgets/stream_playlist_entry_row.dart';

import '../../test_helpers/settings_scope.dart';

/// A media server that answers playlist pages by start index, and says so in
/// `requested` so a case can assert the offsets the screen walked.
class _PlaylistServer implements StreamServerClient {
  _PlaylistServer(this.pages);

  final Map<int, StreamPlaylistPage> pages;
  final List<int> requested = [];

  @override
  Future<StreamPlaylistPage> getPlaylistPage({
    required String playlistId,
    int startIndex = 0,
    int limit = 50,
    CancelToken? cancelToken,
  }) async {
    requested.add(startIndex);
    return pages[startIndex] ??
        StreamPlaylistPage.empty(startIndex: startIndex);
  }

  @override
  StreamImageSource? imageFor(String posterPath, {int? width}) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

StreamItem _item(String id, String title) => StreamItem(
  id: id,
  title: title,
  subtitle: null,
  kind: StreamItemKind.movie,
  posterPath: null,
  year: 2016,
  runtimeMs: 7200000,
  isPlayed: false,
  resumeOffsetMs: null,
  unplayedChildCount: null,
);

StreamPlaylistPage _page(
  List<StreamItem> items, {
  required int nextStartIndex,
  required bool hasMore,
  int? totalCount,
}) => StreamPlaylistPage(
  items: items,
  nextStartIndex: nextStartIndex,
  hasMore: hasMore,
  totalCount: totalCount,
);

Future<void> _pumpPlaylist(
  WidgetTester tester,
  _PlaylistServer server, {
  ServiceKey service = ServiceKey.jellyfin,
  String? title = 'Film night',
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentSettingsProvider.overrideWith(
          (ref) => settingsWithServices(const [
            ServiceKey.jellyfin,
            ServiceKey.emby,
            ServiceKey.plex,
          ]),
        ),
        jellyfinServerProvider.overrideWithValue(server),
      ],
      child: MaterialApp(
        home: StreamPlaylistScreen(
          service: service,
          playlistId: 'pl-1',
          playlistTitle: title,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('a playlist page', () {
    testWidgets('draws the entries in order under the playlist name', (
      tester,
    ) async {
      final server = _PlaylistServer({
        0: _page(
          [
            _item('a', 'Arrival'),
            _item('b', 'Solaris'),
            _item('c', 'Interstellar'),
          ],
          nextStartIndex: 3,
          hasMore: false,
          totalCount: 3,
        ),
      });

      await _pumpPlaylist(tester, server);

      expect(find.text('Film night'), findsOneWidget);
      expect(find.text('3 items'), findsOneWidget);
      expect(find.byType(StreamPlaylistEntryRow), findsNWidgets(3));
      expect(find.text('Arrival'), findsOneWidget);
      expect(find.text('Solaris'), findsOneWidget);
      expect(find.text('Interstellar'), findsOneWidget);
      // The order is stated, not only arranged.
      expect(find.text('1'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(server.requested, [0]);
    });

    testWidgets('a paged count with no server total reads as a floor', (
      tester,
    ) async {
      final server = _PlaylistServer({
        0: _page(
          [for (var i = 0; i < 50; i++) _item('a$i', 'Entry $i')],
          nextStartIndex: 50,
          hasMore: true,
        ),
      });

      // A full first page counted at fifty by the server, with more behind
      // it and no total said: the header must floor, never total.
      await _pumpPlaylist(tester, server);

      expect(find.text('50+ items'), findsOneWidget);
    });

    testWidgets('an empty playlist says so, with no count of entries', (
      tester,
    ) async {
      final server = _PlaylistServer({
        0: _page(const [], nextStartIndex: 0, hasMore: false, totalCount: 0),
      });

      await _pumpPlaylist(tester, server);

      expect(find.text('This playlist is empty'), findsOneWidget);
      expect(find.text('0 items'), findsOneWidget);
    });

    testWidgets('a failed read is the failure state, not an empty playlist', (
      tester,
    ) async {
      final server = _PlaylistServer({
        0: StreamPlaylistPage.failed(
          startIndex: 0,
          error: DioException(
            requestOptions: RequestOptions(path: '/Items'),
            message: 'connection refused',
          ),
        ),
      });

      await _pumpPlaylist(tester, server);

      expect(find.text('This playlist is empty'), findsNothing);
      expect(find.text('—'), findsOneWidget);
      expect(find.textContaining('Retry'), findsWidgets);
    });

    testWidgets('walks past a page that came back with no rows', (
      tester,
    ) async {
      final server = _PlaylistServer({
        0: _page(const [], nextStartIndex: 50, hasMore: true),
        50: _page(
          [_item('b', 'Solaris')],
          nextStartIndex: 51,
          hasMore: false,
          totalCount: 51,
        ),
      });

      await _pumpPlaylist(tester, server);

      expect(server.requested, [0, 50]);
      expect(find.text('Solaris'), findsOneWidget);
      expect(find.text('This playlist is empty'), findsNothing);
    });

    testWidgets('an entry row speaks one sentence and opens its title', (
      tester,
    ) async {
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => Scaffold(
              body: StreamPlaylistEntryRow(
                service: ServiceKey.jellyfin,
                item: _item('a', 'Arrival'),
                position: 1,
              ),
            ),
          ),
          GoRoute(
            path: '${ServiceRoutes.jellyfinItemBase}/:id',
            builder: (context, state) => Text('item ${state.uri}'),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...await settingsScopeOverrides(
              configured: const [ServiceKey.jellyfin],
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      // One spoken sentence: the entry, its title and its facts, as a button,
      // with the tap on the same node.
      expect(
        tester.getSemantics(find.text('Arrival')),
        isSemantics(
          label: 'Entry 1, Arrival, 2016, 2\u00A0h',
          isButton: true,
          hasTapAction: true,
        ),
      );

      await tester.tap(find.text('Arrival'));
      await tester.pumpAndSettle();

      expect(
        find.text('item ${ServiceRoutes.jellyfinItemBase}/a'),
        findsOneWidget,
      );
    });

    testWidgets('a deep link with no name calls it a playlist', (tester) async {
      final server = _PlaylistServer({
        0: _page(const [], nextStartIndex: 0, hasMore: false, totalCount: 0),
      });

      await _pumpPlaylist(tester, server, title: null);

      expect(find.text('Playlist'), findsOneWidget);
    });
  });
}
