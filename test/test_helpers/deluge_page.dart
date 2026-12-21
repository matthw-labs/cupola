import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/models/service_kpi.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/features/deluge/data/deluge_client.dart';
import 'package:cupola/features/deluge/presentation/deluge_provider.dart';
import 'package:cupola/features/services/domain/service_summary.dart';
import 'package:cupola/features/services/presentation/service_kpi_provider.dart';
import 'package:cupola/features/services/presentation/services_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';

import 'fake_deluge_web.dart';
import 'settings_scope.dart';

const gib = 1024 * 1024 * 1024;

/// The settings of an app with one Deluge in it.
final delugeConfigured = settingsWith(
  delugeUrl: 'https://nas.local:8112',
  delugePassword: 'hunter2',
);

/// The hash of the torrent [delugeRow] makes for [id].
String delugeHash(int id) => 'hash$id';

/// One torrent as `web.update_ui` lists it: 40% of 1 GiB while it downloads,
/// all of it otherwise. [more] is any field of the wire, over those.
MapEntry<String, Object?> delugeRow(
  int id, {
  String? name,
  String state = 'Downloading',
  Map<String, Object?> more = const {},
}) {
  final incoming = state == 'Downloading';
  return MapEntry(delugeHash(id), {
    'name': name ?? '${incoming ? 'Download' : 'Seed'} $id',
    'state': state,
    'message': 'OK',
    'progress': incoming ? 40.0 : 100.0,
    'total_size': gib,
    'total_wanted': gib,
    'total_remaining': incoming ? 512 * 1024 * 1024 : 0,
    'download_payload_rate': incoming ? 2048 * 1024 : 0,
    'upload_payload_rate': 0,
    'eta': 0,
    'ratio': 1.0,
    'queue': incoming ? id : -1,
    'is_finished': !incoming,
    'max_download_speed': -1,
    'max_upload_speed': -1,
    'num_peers': incoming ? 4 : 0,
    'label': '',
    ...more,
  });
}

/// A Deluge holding [torrents], whose Label plugin keeps [labels], or is off
/// when they are null.
FakeDelugeWeb delugeHolding(
  List<MapEntry<String, Object?>> torrents, {
  List<String>? labels = const [],
  Map<String, Object?> stats = const {'free_space': 5 * gib},
  Map<String, Object?> config = const {},
}) {
  final list = Map.fromEntries(torrents);
  final settings = {
    ...delugeFixture('config_values')! as Map<String, dynamic>,
    ...config,
  };
  return FakeDelugeWeb()
    ..reply(
      'web.update_ui',
      (_) => {
        'connected': true,
        'torrents': list,
        'filters': {
          'label': ?switch (labels) {
            null => null,
            final names => [
              ['All', list.length],
              ['', 0],
              for (final name in names) [name, 0],
            ],
          },
        },
        'stats': stats,
      },
    )
    ..reply('core.get_torrents_status', (_) => list)
    ..on('core.get_config_values', settings)
    ..on('core.get_listen_port', 58291)
    ..on('core.get_session_status', const {
      'total_payload_download': 0,
      'total_payload_upload': 0,
    })
    ..on('core.get_session_state', list.keys.toList());
}

/// The app's own client over [web], and everything around the page that would
/// otherwise ask another service.
List<Override> delugeOverrides(
  FakeDelugeWeb web, {
  ServiceSummaryStatus status = ServiceSummaryStatus.online,
}) => [
  currentSettingsProvider.overrideWith((ref) => delugeConfigured),
  delugeClientProvider.overrideWith((ref) {
    final client = DelugeClient(
      url: 'https://nas.local:8112',
      password: 'hunter2',
      dio: web.dio(),
    );
    ref.onDispose(client.close);
    return client;
  }),
  serviceSummaryProvider.overrideWith(
    (ref, service) async => ServiceSummary(
      service: service,
      status: status,
      host: 'nas.local',
      version: status == ServiceSummaryStatus.online ? '2.2.0' : null,
    ),
  ),
  serviceKpiProvider.overrideWith((ref, service) async => const <ServiceKpi>[]),
];

/// Draws [page] over [web] and waits for the first read.
Future<ProviderContainer> pumpDelugePage(
  WidgetTester tester,
  FakeDelugeWeb web,
  Widget page, {
  List<Override> overrides = const [],
  Size? size,
}) async {
  if (size != null) {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
  }
  await tester.pumpWidget(
    ProviderScope(
      // A second page in one test is another app, not this one redrawn.
      key: UniqueKey(),
      retry: (_, _) => null,
      overrides: [...delugeOverrides(web), ...overrides],
      child: MaterialApp(theme: AppTheme.darkTheme(), home: page),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byWidget(page)));
}

/// Lets the page go, and with it the polls and toasts it left running.
Future<void> closeDelugePage(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 10));
}
