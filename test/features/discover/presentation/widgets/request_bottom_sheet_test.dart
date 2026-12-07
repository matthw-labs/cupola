import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/widgets/app_bottom_sheet.dart';
import 'package:cupola/core/utils/byte_format.dart';
import 'package:cupola/core/widgets/fault_note.dart';
import 'package:cupola/core/widgets/selection_pills.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/features/discover/data/seerr_service.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/discover/presentation/request_form_provider.dart';
import 'package:cupola/features/discover/presentation/widgets/request_bottom_sheet.dart';
import 'package:cupola/features/media/presentation/media_parts.dart';

import '../../../../test_helpers/settings_scope.dart';
import '../../../../test_helpers/fake_services.dart' as shared;

void main() {
  group('RequestBottomSheet rendering', () {
    testWidgets('shows loading indicator while form is initializing', (
      tester,
    ) async {
      await _pumpSheetDirect(tester, service: _DelayedFakeSeerr());
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Submit request'), findsNothing);
    });

    testWidgets('shows error when no servers are configured', (tester) async {
      await _pumpSheetDirect(
        tester,
        service: _FakeSeerr(radarrServers: const []),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Seerr answered, but it has no Radarr server set up, so a request '
          "has nowhere to go. Add one in Seerr's settings.",
        ),
        findsOneWidget,
      );
      expect(find.text('Submit request'), findsNothing);
      // An answer, not silence: the note is amber, never red.
      expect(find.byType(FaultNote), findsOneWidget);
      final glyph = tester.widget<Icon>(
        find.descendant(
          of: find.byType(FaultNote),
          matching: find.byType(Icon),
        ),
      );
      final scheme = Theme.of(
        tester.element(find.byType(FaultNote)),
      ).colorScheme;
      expect(
        glyph.color,
        isNot(
          statusToneColor(
            scheme,
            StatusTone.error,
            surface: scheme.surfaceContainer,
          ),
        ),
      );
    });

    testWidgets('renders the quality profile row and the submit button', (
      tester,
    ) async {
      await _pumpSheetDirect(tester, service: _movieService());
      await tester.pumpAndSettle();

      expect(find.text('Request movie'), findsOneWidget);
      expect(find.text('Quality profile'), findsOneWidget);
      expect(find.text('Submit request'), findsOneWidget);
    });

    testWidgets('hides the server pills when only one server exists', (
      tester,
    ) async {
      await _pumpSheetDirect(tester, service: _movieService());
      await tester.pumpAndSettle();

      expect(find.text('Server'), findsNothing);
      expect(find.text('Quality profile'), findsOneWidget);
    });

    testWidgets('shows the server pills when multiple servers exist', (
      tester,
    ) async {
      await _pumpSheetDirect(
        tester,
        service: _movieService(multipleServers: true),
      );
      await tester.pumpAndSettle();

      expect(find.text('Server'), findsOneWidget);
    });

    testWidgets('shows the root folder row when root folders are available', (
      tester,
    ) async {
      await _pumpSheetDirect(tester, service: _movieService());
      await tester.pumpAndSettle();

      expect(find.text('Root folder'), findsOneWidget);
    });
  });

  group('RequestBottomSheet interactions', () {
    testWidgets('calls onRequestComplete after successful submit', (
      tester,
    ) async {
      var requestCompleteCount = 0;

      await _pumpSheetOnRoute(
        tester,
        service: _movieService(),
        onRequestComplete: () => requestCompleteCount += 1,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Submit request'));
      await tester.pumpAndSettle();

      expect(requestCompleteCount, 1);
      expect(find.text('LauncherPage'), findsOneWidget);
    });

    testWidgets(
      "the operator's sheet speaks the add sheet's grammar: the server as "
      'pills, where the title lands as rows that open the value sheet',
      (tester) async {
        final service = _FakeSeerr(
          radarrServers: const [
            {'id': 1, 'name': 'Main'},
            {'id': 2, 'name': 'UHD', 'is4k': true},
          ],
          radarrProfilesByServer: const {
            1: {
              'profiles': [
                {'id': 5, 'name': 'HD-1080p'},
                {'id': 6, 'name': 'Any'},
              ],
              'rootFolders': [
                {'path': '/movies', 'freeSpace': 12400000000000},
                {'path': '/archive'},
              ],
            },
            2: {
              'profiles': [
                {'id': 8, 'name': 'Ultra-HD'},
              ],
              'rootFolders': [
                {'path': '/movies-4k'},
              ],
            },
          },
        );
        await _pumpSheetDirect(tester, service: service);
        await tester.pumpAndSettle();

        expect(find.byType(DropdownButtonFormField<int>), findsNothing);
        expect(find.byType(DropdownButtonFormField<String>), findsNothing);
        expect(find.byType(SelectionPills<SeerrServer>), findsOneWidget);
        expect(find.byType(MediaValueRow), findsNWidgets(2));
        expect(find.text('HD-1080p'), findsOneWidget);
        expect(find.text('/movies'), findsOneWidget);
        expect(
          find.text('${formatBytes(12400000000000)} free'),
          findsOneWidget,
        );

        // The 4K server, named as such, brings its own profile and folder.
        await tester.tap(find.text('UHD\u00A0· 4K'));
        await tester.pumpAndSettle();
        expect(find.text('Ultra-HD'), findsOneWidget);
        expect(find.text('/movies-4k'), findsOneWidget);
        await tester.tap(find.text('Main'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Quality profile'));
        await tester.pumpAndSettle();
        expect(find.text('Currently HD-1080p'), findsOneWidget);
        await tester.tap(find.text('Any'));
        await tester.pumpAndSettle();
        expect(find.text('Any'), findsOneWidget);

        await tester.tap(find.text('Root folder'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('/archive'));
        await tester.pumpAndSettle();
        // A folder Seerr gave no free space for says none.
        expect(find.textContaining(' free'), findsNothing);

        await tester.tap(find.text('Submit request'));
        await tester.pumpAndSettle();

        expect(service.lastCreateRequestCall, containsPair('serverId', 1));
        expect(service.lastCreateRequestCall, containsPair('profileId', 6));
        expect(
          service.lastCreateRequestCall,
          containsPair('rootFolder', '/archive'),
        );
      },
    );

    testWidgets('shows a snackbar when submit fails', (tester) async {
      await _pumpSheetDirect(
        tester,
        service: _FakeSeerr(
          radarrServers: const [
            {'id': 1, 'name': 'Main'},
          ],
          radarrProfilesByServer: const {
            1: {
              'profiles': [
                {'id': 5, 'name': 'HD-1080p'},
              ],
              'rootFolders': [
                {'path': '/movies'},
              ],
            },
          },
          throwOnCreateRequest: true,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Submit request'));
      await tester.pumpAndSettle();

      // What did not happen, then why in the classified words: an error
      // nobody can attribute is a request that did not complete, never the
      // exception's own text.
      expect(
        find.text(
          'Could not send the request. The request to Seerr did not '
          'complete.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Exception'), findsNothing);
    });

    testWidgets('shows the tv request title for tv media', (tester) async {
      await _pumpSheetDirect(tester, service: _tvService(), mediaType: 'tv');
      await tester.pumpAndSettle();

      expect(find.text('Request series'), findsOneWidget);
    });
  });
}

_FakeSeerr _movieService({bool multipleServers = false}) {
  return _FakeSeerr(
    radarrServers: multipleServers
        ? const [
            {'id': 1, 'name': 'Main'},
            {'id': 2, 'name': 'Backup'},
          ]
        : const [
            {'id': 1, 'name': 'Main'},
          ],
    radarrProfilesByServer: const {
      1: {
        'profiles': [
          {'id': 5, 'name': 'HD-1080p'},
        ],
        'rootFolders': [
          {'path': '/movies'},
        ],
      },
      2: {
        'profiles': [
          {'id': 8, 'name': '4K'},
        ],
        'rootFolders': [
          {'path': '/movies-4k'},
        ],
      },
    },
  );
}

_FakeSeerr _tvService() {
  return _FakeSeerr(
    sonarrServers: const [
      {'id': 9, 'name': 'TV Main'},
    ],
    sonarrProfilesByServer: const {
      9: {
        'profiles': [
          {'id': 11, 'name': 'HD-TV'},
        ],
        'rootFolders': [
          {'path': '/tv'},
        ],
      },
    },
  );
}

Future<void> _pumpSheetDirect(
  WidgetTester tester, {
  required SeerrService service,
  int mediaId = 123,
  String mediaType = 'movie',
  VoidCallback? onRequestComplete,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        seerrServiceProvider.overrideWith((ref) => service),
        // The operator's key: the sheet with its pickers.
        currentSettingsProvider.overrideWith(
          (ref) => settingsWithServices(const [ServiceKey.seerr]),
        ),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 800,
            // Mirror real usage: the title lives in the shared AppBottomSheet
            // header (per media type), not inside RequestBottomSheet.
            child: AppBottomSheet(
              title: mediaType == 'tv' ? 'Request series' : 'Request movie',
              child: RequestBottomSheet(
                mediaId: mediaId,
                mediaType: mediaType,
                onRequestComplete: onRequestComplete ?? () {},
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> _pumpSheetOnRoute(
  WidgetTester tester, {
  required SeerrService service,
  int mediaId = 123,
  String mediaType = 'movie',
  VoidCallback? onRequestComplete,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        seerrServiceProvider.overrideWith((ref) => service),
        // The operator's key: the sheet with its pickers.
        currentSettingsProvider.overrideWith(
          (ref) => settingsWithServices(const [ServiceKey.seerr]),
        ),
      ],
      child: MaterialApp(
        home: _RequestSheetRouteLauncher(
          mediaId: mediaId,
          mediaType: mediaType,
          onRequestComplete: onRequestComplete ?? () {},
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

class _RequestSheetRouteLauncher extends StatefulWidget {
  const _RequestSheetRouteLauncher({
    required this.mediaId,
    required this.mediaType,
    required this.onRequestComplete,
  });

  final int mediaId;
  final String mediaType;
  final VoidCallback onRequestComplete;

  @override
  State<_RequestSheetRouteLauncher> createState() =>
      _RequestSheetRouteLauncherState();
}

class _RequestSheetRouteLauncherState
    extends State<_RequestSheetRouteLauncher> {
  bool _pushed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_pushed) return;
    _pushed = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            body: SizedBox(
              height: 800,
              child: RequestBottomSheet(
                mediaId: widget.mediaId,
                mediaType: widget.mediaType,
                onRequestComplete: widget.onRequestComplete,
              ),
            ),
          ),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: Text('LauncherPage')));
  }
}

class _DelayedFakeSeerr extends _FakeSeerr {
  @override
  Future<List<Map<String, dynamic>>> getRadarrServers() {
    return Completer<List<Map<String, dynamic>>>().future;
  }
}

class _FakeSeerr extends shared.FakeSeerrService {
  _FakeSeerr({
    this.radarrServers = const <Map<String, dynamic>>[],
    this.sonarrServers = const <Map<String, dynamic>>[],
    this.radarrProfilesByServer = const <int, Map<String, dynamic>>{},
    this.sonarrProfilesByServer = const <int, Map<String, dynamic>>{},
    this.throwOnCreateRequest = false,
  });

  final List<Map<String, dynamic>> radarrServers;
  final List<Map<String, dynamic>> sonarrServers;
  final Map<int, Map<String, dynamic>> radarrProfilesByServer;
  final Map<int, Map<String, dynamic>> sonarrProfilesByServer;
  final bool throwOnCreateRequest;

  Map<String, Object?>? lastCreateRequestCall;

  @override
  Future<List<Map<String, dynamic>>> getRadarrServers() async => radarrServers;

  @override
  Future<List<Map<String, dynamic>>> getSonarrServers() async => sonarrServers;

  @override
  Future<Map<String, dynamic>> getRadarrProfiles(int serverId) async {
    return radarrProfilesByServer[serverId] ??
        {'profiles': const [], 'rootFolders': const []};
  }

  @override
  Future<Map<String, dynamic>> getSonarrProfiles(int serverId) async {
    return sonarrProfilesByServer[serverId] ??
        {'profiles': const [], 'rootFolders': const []};
  }

  @override
  Future<void> createRequest({
    required String mediaType,
    required int mediaId,
    int? profileId,
    String? rootFolder,
    int? serverId,
    bool is4k = false,
    List<int>? seasons,
  }) async {
    if (throwOnCreateRequest) throw Exception('request failed');
    lastCreateRequestCall = {
      'mediaType': mediaType,
      'mediaId': mediaId,
      'profileId': profileId,
      'rootFolder': rootFolder,
      'serverId': serverId,
      'is4k': is4k,
      'seasons': seasons,
    };
  }
}
