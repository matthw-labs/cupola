import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/inline_error_retry.dart';
import 'package:cupola/core/widgets/not_configured_placeholder.dart';
import 'package:cupola/features/qbittorrent/data/qbittorrent_client.dart';
import 'package:cupola/features/qbittorrent/data/qbittorrent_service.dart';
import 'package:cupola/features/qbittorrent/domain/models/qbittorrent_preferences.dart';
import 'package:cupola/features/qbittorrent/domain/models/transfer_info.dart';
import 'package:cupola/features/qbittorrent/presentation/qbittorrent_provider.dart';
import 'package:cupola/features/qbittorrent/presentation/qbittorrent_session_screen.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../../../test_helpers/settings_scope.dart';

TransferInfo _info({int dlLimit = 0, int upLimit = 0, bool altSpeed = false}) =>
    TransferInfo.fromJson({
      'dl_info_speed': 0,
      'up_info_speed': 0,
      'dl_info_data': 0,
      'up_info_data': 0,
      'dl_rate_limit': dlLimit,
      'up_rate_limit': upLimit,
      'use_alt_speed_limits': altSpeed,
    });

QbittorrentPreferences _prefs({
  bool queueing = true,
  int? maxActiveDownloads = 5,
  bool maxRatioEnabled = true,
  double? maxRatio = 2,
  QbittorrentRatioAction? ratioAction = QbittorrentRatioAction.pause,
  int? maxConnec = 500,
  int? maxUploads = 20,
  QbittorrentEncryption? encryption = QbittorrentEncryption.prefer,
}) => QbittorrentPreferences(
  queueingEnabled: queueing,
  maxActiveDownloads: maxActiveDownloads,
  maxActiveUploads: 3,
  maxActiveTorrents: 9,
  maxRatioEnabled: maxRatioEnabled,
  maxRatio: maxRatio,
  maxRatioAct: ratioAction,
  maxConnec: maxConnec,
  maxUploads: maxUploads,
  encryption: encryption,
);

class _RecordingQbittorrent extends QbittorrentService {
  _RecordingQbittorrent() : super(QbittorrentClient(url: 'https://qb.test'));

  final List<int> downloadLimits = [];
  final List<int> uploadLimits = [];
  int toggleCalls = 0;

  /// Every preference write, as the keys and values it carried.
  final List<Map<String, Object>> preferenceWrites = [];

  /// When set, a write throws it: the write whose outcome is unknown.
  Object? failWith;

  @override
  Future<void> setGlobalDownloadLimit(int limitBytesPerSecond) async {
    if (failWith case final error?) throw error;
    downloadLimits.add(limitBytesPerSecond);
  }

  @override
  Future<void> setGlobalUploadLimit(int limitBytesPerSecond) async {
    if (failWith case final error?) throw error;
    uploadLimits.add(limitBytesPerSecond);
  }

  @override
  Future<void> toggleAlternativeSpeedLimits() async => toggleCalls++;

  @override
  Future<void> setPreferences(Map<String, Object> values) async {
    if (failWith case final error?) throw error;
    preferenceWrites.add(values);
  }
}

Future<
  ({
    _RecordingQbittorrent service,
    List<int> reads,
    List<int> preferenceReads,
    String instanceId,
  })
>
_pump(
  WidgetTester tester, {
  TransferInfo? info,
  QbittorrentPreferences? preferences,
  Object? failWith,
  Object? preferencesError,
  bool configured = true,
}) async {
  final service = _RecordingQbittorrent()..failWith = failWith;
  final reads = <int>[];
  final preferenceReads = <int>[];
  final settings = configured
      ? settingsWith(qbittorrentUrl: 'https://qb.test')
      : settingsWith();
  final instanceId =
      settings.primaryOf(ServiceKey.qbittorrent)?.id ?? 'qb-instance';
  await tester.binding.setSurfaceSize(const Size(430, 2200));
  addTearDown(() => tester.binding.setSurfaceSize(null));

  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        currentSettingsProvider.overrideWith((ref) => settings),
        activeInstanceProvider(
          ServiceKey.qbittorrent,
        ).overrideWith((ref) => settings.primaryOf(ServiceKey.qbittorrent)),
        torrentPollingProvider.overrideWith((ref) {}),
        transferInfoProvider.overrideWith((ref) async {
          reads.add(1);
          return info ?? _info();
        }),
        qbittorrentPreferencesProvider.overrideWith((ref) async {
          preferenceReads.add(1);
          if (preferencesError case final error?) throw error;
          return preferences ?? _prefs();
        }),
        qbittorrentServiceProvider.overrideWith((ref) => service),
      ],
      child: MaterialApp(
        theme: AppTheme.darkTheme(),
        home: const QbittorrentSessionScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (
    service: service,
    reads: reads,
    preferenceReads: preferenceReads,
    instanceId: instanceId,
  );
}

Finder _field() => find.descendant(
  of: find.byType(AlertDialog),
  matching: find.byType(TextField),
);

Finder _row(String title) => find.text(title);

void main() {
  testWidgets('the limits state the figures in force, in the Overview words', (
    tester,
  ) async {
    await _pump(tester, info: _info(dlLimit: 2 * 1024 * 1024));

    expect(find.text('Download limit'), findsOneWidget);
    expect(find.text('Upload limit'), findsOneWidget);
    // The session's own sentinel: `0` is no limit, and it says so rather than
    // drawing a bare zero that reads as "throttled to nothing".
    expect(find.text('2.0\u00A0MB/\u2060s'), findsOneWidget);
    expect(find.text('no limit'), findsOneWidget);
    // A row speaks its figure, not only its name: the value is the subject.
    expect(
      find.semantics.byLabel('Download limit, 2.0\u00A0MB/\u2060s'),
      findsOne,
    );
  });

  testWidgets('pulling to refresh re-reads the preferences too', (
    tester,
  ) async {
    final harness = await _pump(tester);
    final before = harness.preferenceReads.length;
    expect(before, greaterThan(0));

    // The pull's own callback: the gesture's physics are the framework's,
    // the wiring that re-reads the preferences is this page's.
    final indicator = tester.widget<RefreshIndicator>(
      find.byType(RefreshIndicator),
    );
    final refreshing = indicator.onRefresh.call();
    await tester.pump(const Duration(seconds: 1));
    await refreshing;
    await tester.pumpAndSettle();

    expect(harness.preferenceReads.length, greaterThan(before));
  });

  testWidgets('a limit is written in bytes, from the dialog KB/s', (
    tester,
  ) async {
    final harness = await _pump(tester, info: _info());

    await tester.tap(_row('Download limit'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(_field()).controller!.text, '');

    await tester.enterText(_field(), '2048');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(harness.service.downloadLimits, [2048 * 1024]);
    expect(find.textContaining('Download limit set to'), findsOneWidget);
  });

  testWidgets('the alternative speed limit is toggled from its own row', (
    tester,
  ) async {
    final harness = await _pump(tester, info: _info(altSpeed: true));

    expect(find.text('The alternative limits are in force'), findsOneWidget);
    await tester.tap(_row('Alternative speed limits'));
    await tester.pumpAndSettle();
    expect(harness.service.toggleCalls, 1);
  });

  testWidgets(
    'a write whose outcome is unknown is read back, not offered again',
    (tester) async {
      final harness = await _pump(
        tester,
        info: _info(),
        // A 5xx: the request arrived and the reply says nothing about what it
        // did, so the page reads the session again instead of resending.
        failWith: DioException(
          requestOptions: RequestOptions(path: '/transfer/setDownloadLimit'),
          response: Response<void>(
            requestOptions: RequestOptions(path: '/transfer/setDownloadLimit'),
            statusCode: 500,
          ),
        ),
      );
      final before = harness.reads.length;

      await tester.tap(_row('Upload limit'));
      await tester.pumpAndSettle();
      await tester.enterText(_field(), '512');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(harness.reads.length, greaterThan(before));
      expect(
        find.textContaining('may still have gone through'),
        findsOneWidget,
      );
    },
  );

  group('the daemon preferences', () {
    testWidgets('the four groups draw the document\'s ten settings', (
      tester,
    ) async {
      await _pump(tester);

      expect(find.text('Queueing'), findsOneWidget);
      expect(find.text('Torrent queueing'), findsOneWidget);
      expect(find.text('Active downloads'), findsOneWidget);
      expect(find.text('Active uploads'), findsOneWidget);
      expect(find.text('Active torrents'), findsOneWidget);
      expect(find.text('Seeding'), findsOneWidget);
      expect(find.text('Stop at ratio'), findsOneWidget);
      expect(find.text('Ratio limit'), findsOneWidget);
      expect(find.text('When the ratio is reached'), findsOneWidget);
      expect(find.text('Pause torrent'), findsOneWidget);
      expect(find.text('Connections'), findsOneWidget);
      expect(find.text('Connections limit'), findsOneWidget);
      expect(find.text('Upload slots'), findsOneWidget);
      expect(find.text('Privacy'), findsOneWidget);
      expect(find.text('Prefer encryption'), findsOneWidget);
    });

    testWidgets('a whole-number row writes only its own key', (tester) async {
      final harness = await _pump(tester);

      await tester.tap(_row('Active downloads'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(_field()).controller!.text, '5');
      await tester.enterText(_field(), '8');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(harness.service.preferenceWrites, [
        {'max_active_downloads': 8},
      ]);
    });

    testWidgets('the ratio row writes a double, a comma read as a point', (
      tester,
    ) async {
      final harness = await _pump(tester);

      await tester.tap(_row('Ratio limit'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(_field()).controller!.text, '2.0');
      await tester.enterText(_field(), '1,5');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(harness.service.preferenceWrites, [
        {'max_ratio': 1.5},
      ]);
    });

    testWidgets('a switch writes its boolean', (tester) async {
      final harness = await _pump(tester, preferences: _prefs(queueing: true));

      await tester.tap(_row('Torrent queueing'));
      await tester.pumpAndSettle();

      expect(harness.service.preferenceWrites, [
        {'queueing_enabled': false},
      ]);
    });

    testWidgets('the ratio action is picked in the wiki\'s words', (
      tester,
    ) async {
      final harness = await _pump(tester);

      await tester.tap(_row('When the ratio is reached'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove torrent').last);
      await tester.pumpAndSettle();

      expect(harness.service.preferenceWrites, [
        {'max_ratio_act': 1},
      ]);
    });

    testWidgets('the encryption mode is picked in the wiki\'s words', (
      tester,
    ) async {
      final harness = await _pump(tester);

      await tester.tap(_row('Encryption'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Force encryption off').last);
      await tester.pumpAndSettle();

      expect(harness.service.preferenceWrites, [
        {'encryption': 2},
      ]);
    });

    testWidgets(
      'a failing read is one line naming the connection, not the page',
      (tester) async {
        final harness = await _pump(
          tester,
          preferencesError: DioException(
            requestOptions: RequestOptions(path: '/api/v2/app/preferences'),
            type: DioExceptionType.connectionError,
          ),
        );

        // The rest of the page stands: the limits are still drawn.
        expect(find.text('Limits'), findsOneWidget);
        final line = tester.widget<InlineErrorRetry>(
          find.byType(InlineErrorRetry),
        );
        expect(line.service, ServiceKey.qbittorrent);
        expect(line.instanceId, harness.instanceId);
        expect(find.textContaining('daemon settings'), findsOneWidget);
      },
    );
  });

  testWidgets(
    'an unconfigured connection draws the placeholder, reading nothing',
    (tester) async {
      final harness = await _pump(tester, configured: false);

      expect(find.byType(NotConfiguredPlaceholder), findsOneWidget);
      expect(harness.reads, isEmpty);
      expect(harness.service.preferenceWrites, isEmpty);
      expect(find.text('Torrent queueing'), findsNothing);
    },
  );
}
