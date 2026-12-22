import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/router.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/features/opened/data/opened_items.dart';
import 'package:cupola/features/opened/domain/opened_item.dart';
import 'package:cupola/features/opened/presentation/add_to_sheet.dart';
import 'package:cupola/features/opened/presentation/opened_item_host.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/main.dart';

import '../../../test_helpers/demo_artwork.dart';
import '../../../test_helpers/profiles/profiles.dart';
import '../../../test_helpers/recorded_pictures.dart';

const _magnet =
    'magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567'
    '&dn=Ubuntu+26.04+Desktop';

final _torrent = ascii.encode('d8:announce3:udp4:infod4:name1:aee');
final _nzb = utf8.encode('<nzb></nzb>');

/// The whole app on a profile, and what the platform hands it.
class _App {
  _App(this.tester, this.harness, this.container);

  final WidgetTester tester;
  final ProfileHarness harness;
  final ProviderContainer container;

  String get place =>
      container.read(routerProvider).routerDelegate.state.uri.path;

  /// Hands [location] over as every platform does, with the app open.
  Future<void> open(String location) async {
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'flutter/navigation',
      const JSONMethodCodec().encodeMethodCall(
        MethodCall('pushRouteInformation', {'location': location}),
      ),
      null,
    );
    await harness.settle(tester);
  }

  Future<void> tap(Finder finder) async {
    await tester.tap(finder);
    await harness.settle(tester);
  }
}

/// Runs [body] on the app opened on [profile]. [file] is what reading any
/// file gives, and [before] a link that came before the app was drawn.
Future<void> _onApp(
  WidgetTester tester,
  ConfigProfile profile,
  Future<void> Function(_App app) body, {
  OpenedItem? file,
  String? before,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final harness = await ProfileHarness.start(
    profile,
    overrides: [
      if (file != null)
        openedFileReaderProvider.overrideWithValue((uri) async => file),
    ],
  );
  harness.network.followFakeTime(tester.binding);
  final container = ProviderContainer(overrides: harness.overrides);
  if (before != null) {
    await container.read(openedItemsProvider.notifier).open(Uri.parse(before));
  }
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const CupolaApp()),
  );
  await harness.settle(tester);
  try {
    await body(_App(tester, harness, container));
  } finally {
    // Whatever happened: the app hears links until its container goes, and
    // would take the next test's.
    await harness.unmount(tester);
    container.dispose();
    await tester.pump(const Duration(seconds: 1));
  }
}

/// The text of the field labelled [label].
String _field(WidgetTester tester, String label) => tester
    .widget<EditableText>(
      find.descendant(
        of: find.ancestor(
          of: find.text(label),
          matching: find.byType(TextField),
        ),
        matching: find.byType(EditableText),
      ),
    )
    .controller
    .text;

void main() {
  // Once for the file: a picture still on its way when a test ends is asked
  // for again in the next one.
  setUpAll(() {
    useDemoArtworkFiles();
    // And one with no address goes to the package's own cache, which needs a
    // plugin a test does not have.
    CachedNetworkImageProvider.defaultCacheManager = RecordedPictures();
  });

  testWidgets('with one torrent client, a magnet link opens its form filled '
      'in, over the page the user is on', (tester) async {
    await _onApp(tester, Profiles.p1, (app) async {
      app.container.read(routerProvider).go(ServiceRoutes.activity);
      await app.harness.settle(tester);
      await app.open(_magnet);

      expect(find.byType(AddToSheet), findsNothing);
      expect(find.text('Ubuntu 26.04 Desktop'), findsOneWidget);
      expect(_field(tester, 'Magnet / URL'), _magnet);
      expect(app.place, ServiceRoutes.activity);

      // Nothing is sent until the user says so.
      Iterable<String> adds() => app.harness.network.requests
          .map((r) => r.path)
          .where((path) => path.endsWith('/torrents/add'));
      expect(adds(), isEmpty);
      await app.tap(find.widgetWithText(FilledButton, 'Add torrent'));
      expect(adds(), hasLength(1));
      expect(app.place, ServiceRoutes.activity);
    });
  });

  testWidgets('a .torrent opens the form with the file in it', (tester) async {
    await _onApp(
      tester,
      Profiles.p1,
      file: OpenedFile(
        kind: DownloadKind.torrent,
        name: 'debian.torrent',
        bytes: _torrent,
      ),
      (app) async {
        await app.open('file:///tmp/Inbox/debian.torrent');
        expect(find.text('debian.torrent'), findsOneWidget);
        expect(_field(tester, 'Magnet / URL'), isEmpty);
        expect(
          find.widgetWithText(FilledButton, 'Add torrent'),
          findsOneWidget,
        );
      },
    );
  });

  testWidgets('an .nzb opens the Usenet client and sends the file', (
    tester,
  ) async {
    await _onApp(
      tester,
      Profiles.p1,
      file: OpenedFile(kind: DownloadKind.nzb, name: 'a.nzb', bytes: _nzb),
      (app) async {
        await app.open('content://downloads/12');
        expect(find.text('a.nzb'), findsOneWidget);

        await app.tap(find.widgetWithText(FilledButton, 'Add NZB'));
        final sent = app.harness.network.requests.where(
          (r) => r.query['mode'] == 'addfile' || r.body.contains('addfile'),
        );
        expect(sent.single.body, contains('<nzb></nzb>'));
      },
    );
  });

  testWidgets('with two torrent clients, the user says which, and its form '
      'opens on it', (tester) async {
    await _onApp(tester, Profiles.p4, (app) async {
      await app.open(_magnet);

      expect(find.byType(AddToSheet), findsOneWidget);
      expect(find.text('Add torrent'), findsOneWidget);
      expect(find.text('Ubuntu 26.04 Desktop'), findsOneWidget);
      Finder row(ServiceKey client) => find.descendant(
        of: find.byType(AddToSheet),
        matching: find.text(client.title),
      );
      expect(row(ServiceKey.qbittorrent), findsOneWidget);

      await app.tap(row(ServiceKey.transmission));
      expect(find.byType(AddToSheet), findsNothing);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Ubuntu 26.04 Desktop'),
        ),
        findsOneWidget,
      );
      expect(_field(tester, 'Magnet link or .torrent URL'), _magnet);
    });
  });

  testWidgets('with two connections of one client, they are told apart by '
      'name, and the one picked is put in view', (tester) async {
    await _onApp(tester, Profiles.p1, (app) async {
      final settings = app.container.read(settingsProvider.notifier);
      await settings.update((current) {
        final home = current.instancesOf(ServiceKey.qbittorrent).single;
        return current
            .copyWithInstance(home.copyWith(label: 'Home'))
            .copyWithInstance(
              ServiceInstance(
                id: 'qbittorrent-seedbox',
                service: ServiceKey.qbittorrent,
                label: 'Seedbox',
                url: home.url,
                username: home.username,
                credential: home.credential,
              ),
            );
      });
      await app.harness.settle(tester);
      String? inView() => app.container
          .read(activeInstanceProvider(ServiceKey.qbittorrent))
          ?.label;
      expect(inView(), 'Home');

      await app.open(_magnet);
      await app.tap(
        find.descendant(
          of: find.byType(AddToSheet),
          matching: find.text('Seedbox'),
        ),
      );
      expect(_field(tester, 'Magnet / URL'), _magnet);
      expect(inView(), 'Seedbox');
    });
  });

  testWidgets('Transmission is sent the .torrent it was opened with', (
    tester,
  ) async {
    await _onApp(
      tester,
      Profiles.p4,
      file: OpenedFile(
        kind: DownloadKind.torrent,
        name: 'debian.torrent',
        bytes: _torrent,
      ),
      (app) async {
        await app.open('content://downloads/12');
        await app.tap(
          find.descendant(
            of: find.byType(AddToSheet),
            matching: find.text(ServiceKey.transmission.title),
          ),
        );
        // There is nothing left to choose but where it goes.
        expect(find.text('debian.torrent'), findsOneWidget);
        expect(find.text('Magnet link or .torrent URL'), findsNothing);
        expect(find.text('Choose a .torrent file'), findsNothing);

        await app.tap(find.widgetWithText(FilledButton, 'Add'));
        final sent = app.harness.network.requests
            .map((r) => r.json)
            .whereType<Map<String, dynamic>>()
            .where((body) => body['method'] == 'torrent-add')
            .single;
        expect(
          (sent['arguments'] as Map<String, dynamic>)['metainfo'],
          base64Encode(_torrent),
        );
      },
    );
  });

  group('Deluge', () {
    final home = Profiles.p4.withConnection(WorldConnections.deluge);
    final row = find.descendant(
      of: find.byType(AddToSheet),
      matching: find.text(ServiceKey.deluge.title),
    );

    testWidgets('is a third torrent client to pick, and its form opens on the '
        'magnet link', (tester) async {
      await _onApp(tester, home, (app) async {
        await app.open(_magnet);
        await app.tap(row);

        expect(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('Ubuntu 26.04 Desktop'),
          ),
          findsOneWidget,
        );
        expect(_field(tester, 'Magnet link or .torrent URL'), _magnet);
      });
    });

    testWidgets('is sent the .torrent it was opened with', (tester) async {
      await _onApp(
        tester,
        home,
        file: OpenedFile(
          kind: DownloadKind.torrent,
          name: 'debian.torrent',
          bytes: _torrent,
        ),
        (app) async {
          await app.open('content://downloads/12');
          await app.tap(row);
          expect(find.text('debian.torrent'), findsOneWidget);
          expect(find.text('Magnet link or .torrent URL'), findsNothing);

          await app.tap(find.widgetWithText(FilledButton, 'Add'));
          final sent = app.harness.network.requests
              .map((r) => r.json)
              .whereType<Map<String, dynamic>>()
              .where((body) => body['method'] == 'core.add_torrent_file')
              .single;
          expect(sent['params'], contains(base64Encode(_torrent)));
        },
      );
    });
  });

  testWidgets('closing the picker adds nothing and opens nothing', (
    tester,
  ) async {
    await _onApp(tester, Profiles.p4, (app) async {
      final place = app.place;
      await app.open(_magnet);
      Navigator.of(tester.element(find.byType(AddToSheet))).pop();
      await app.harness.settle(tester);

      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Ubuntu 26.04 Desktop'), findsNothing);
      expect(app.place, place);
    });
  });

  testWidgets('with no torrent client, it offers to set one up', (
    tester,
  ) async {
    await _onApp(tester, Profiles.p3, (app) async {
      await app.open(_magnet);
      expect(find.text(nothingToAddTo(DownloadKind.torrent)), findsOneWidget);

      await app.tap(
        find.descendant(
          of: find.byType(AddToSheet),
          matching: find.text(ServiceKey.qbittorrent.title),
        ),
      );
      expect(app.place, ServiceRoutes.setUp(ServiceKey.qbittorrent));
    });
  });

  testWidgets('a household member is told who adds, and reads no client', (
    tester,
  ) async {
    await _onApp(tester, Profiles.p2, (app) async {
      await app.open(_magnet);

      expect(find.byType(AddToSheet), findsNothing);
      expect(find.textContaining('Whoever runs the server'), findsOneWidget);
      for (final client in DownloadKind.torrent.clients) {
        expect(find.textContaining(client.title), findsNothing);
      }
    });
  });

  testWidgets('one that is not a download says so and opens nothing', (
    tester,
  ) async {
    await _onApp(tester, Profiles.p1, (app) async {
      await app.open('magnet:?xt=urn:ed2k:31D6CFE0D16AE931B73C59D7E0C089C0');
      expect(
        find.text(OpenedRefusalReason.notATorrentLink.sentence),
        findsOneWidget,
      );
      expect(find.widgetWithText(FilledButton, 'Add torrent'), findsNothing);
    });
  });

  testWidgets('a second link waits for the first form to close', (
    tester,
  ) async {
    await _onApp(tester, Profiles.p1, (app) async {
      await app.open(_magnet);
      await app.open(_magnet.replaceFirst('Ubuntu+26.04+Desktop', 'Debian+14'));
      expect(find.text('Ubuntu 26.04 Desktop'), findsOneWidget);
      expect(find.text('Debian 14'), findsNothing);

      Navigator.of(
        tester.element(find.widgetWithText(FilledButton, 'Add torrent')),
      ).pop();
      await app.harness.settle(tester);
      expect(find.text('Ubuntu 26.04 Desktop'), findsNothing);
      expect(find.text('Debian 14'), findsOneWidget);
    });
  });

  testWidgets('a link that came before the shell is shown once there is '
      'one', (tester) async {
    await _onApp(tester, Profiles.p1, before: _magnet, (app) async {
      expect(find.text('Ubuntu 26.04 Desktop'), findsOneWidget);
      expect(app.container.read(openedItemsProvider), isEmpty);
    });
  });
}
