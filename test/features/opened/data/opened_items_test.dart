import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/opened/data/opened_items.dart';
import 'package:cupola/features/opened/domain/opened_item.dart';

const _magnet = 'magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567';

final _torrent = ascii.encode('d8:announce3:udp4:infod4:name1:aee');

/// Hands [location] over as every platform does, and says whether anything
/// in the app took it.
Future<bool> _push(String location) async {
  final answer = await TestDefaultBinaryMessengerBinding
      .instance
      .defaultBinaryMessenger
      .handlePlatformMessage(
        'flutter/navigation',
        const JSONMethodCodec().encodeMethodCall(
          MethodCall('pushRouteInformation', {'location': location}),
        ),
        null,
      );
  return const JSONMethodCodec().decodeEnvelope(answer!) as bool;
}

/// What the router does with a route nobody took before it.
class _Router with WidgetsBindingObserver {
  final heard = <String>[];

  @override
  Future<bool> didPushRouteInformation(RouteInformation routeInformation) {
    heard.add(routeInformation.uri.toString());
    return SynchronousFuture(true);
  }
}

Matcher _refuses(OpenedRefusalReason reason) =>
    isA<OpenedRefusal>().having((item) => item.reason, 'reason', reason);

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  group('what the system hands over', () {
    late ProviderContainer container;
    late _Router router;

    setUp(() {
      container = ProviderContainer(
        overrides: [
          openedFileReaderProvider.overrideWithValue(
            (uri) async => OpenedFile(
              kind: DownloadKind.torrent,
              name: uri.pathSegments.last,
              bytes: _torrent,
            ),
          ),
        ],
      );
      container.listen(openedItemsProvider, (_, _) {});
      router = _Router();
      binding.addObserver(router);
    });

    tearDown(() {
      binding.removeObserver(router);
      container.dispose();
    });

    test('a magnet link is kept, and never reaches the router', () async {
      expect(await _push(_magnet), isTrue);

      expect(router.heard, isEmpty);
      final item = container.read(openedItemsProvider).single as OpenedMagnet;
      expect(item.link, _magnet);
    });

    test('a file is read and kept, and never reaches the router', () async {
      await _push('file:///tmp/Inbox/a.torrent');
      await _push('content://downloads/b.torrent');
      await pumpEventQueue();

      expect(router.heard, isEmpty);
      expect(
        container.read(openedItemsProvider).map((i) => (i as OpenedFile).name),
        ['a.torrent', 'b.torrent'],
      );
    });

    test('a place in the app is left to the router', () async {
      await _push('cupola://invite?url=https://seerr.test');
      await _push('/activity');

      expect(router.heard, [
        'cupola://invite?url=https://seerr.test',
        '/activity',
      ]);
      expect(container.read(openedItemsProvider), isEmpty);
    });

    test('is taken once, the oldest first', () async {
      await _push('$_magnet&dn=one');
      await _push('$_magnet&dn=two');
      final items = container.read(openedItemsProvider.notifier);

      expect((items.take()! as OpenedMagnet).name, 'one');
      expect((items.take()! as OpenedMagnet).name, 'two');
      expect(items.take(), isNull);
      expect(container.read(openedItemsProvider), isEmpty);
    });

    test('goes to the router again once nothing listens', () async {
      container.dispose();
      await _push(_magnet);
      expect(router.heard, [_magnet]);
    });
  });

  group('a file on Android', () {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final uri = Uri.parse('content://downloads/12');
    late List<MethodCall> calls;

    void answer(Future<Object?> Function() reply) =>
        messenger.setMockMethodCallHandler(openedChannel, (call) {
          calls.add(call);
          return reply();
        });

    setUp(() {
      calls = [];
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
    });

    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      messenger.setMockMethodCallHandler(openedChannel, null);
    });

    test('is read by the activity, up to the limit', () async {
      answer(() async => {'name': 'debian.torrent', 'bytes': _torrent});
      final item = await readOpenedFile(uri) as OpenedFile;

      expect(item.name, 'debian.torrent');
      expect(item.bytes, _torrent);
      expect(calls.single.method, 'read');
      expect(calls.single.arguments, {
        'uri': 'content://downloads/12',
        'limit': openedFileLimit,
      });
    });

    test('without a name is still read', () async {
      answer(() async => {'name': null, 'bytes': _torrent});
      final item = await readOpenedFile(uri) as OpenedFile;
      expect(item.name, 'download.torrent');
    });

    test('too large says so', () async {
      answer(() async => throw PlatformException(code: 'too_large'));
      expect(await readOpenedFile(uri), _refuses(OpenedRefusalReason.tooLarge));
    });

    test('that cannot be read says so', () async {
      answer(() async => throw PlatformException(code: 'unreadable'));
      expect(
        await readOpenedFile(uri),
        _refuses(OpenedRefusalReason.unreadable),
      );

      answer(() async => null);
      expect(
        await readOpenedFile(uri),
        _refuses(OpenedRefusalReason.unreadable),
      );

      messenger.setMockMethodCallHandler(openedChannel, null);
      expect(
        await readOpenedFile(uri),
        _refuses(OpenedRefusalReason.unreadable),
      );
    });

    test('is never opened by its path, which any app can name', () async {
      final folder = Directory.systemTemp.createTempSync('opened');
      addTearDown(() => folder.deleteSync(recursive: true));
      final file = File('${folder.path}/a.torrent')..writeAsBytesSync(_torrent);

      expect(
        await readOpenedFile(file.uri),
        _refuses(OpenedRefusalReason.unreadable),
      );
    });
  });

  group('a file on iOS', () {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late Directory folder;

    setUp(() {
      folder = Directory.systemTemp.createTempSync('opened');
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    });
    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      messenger.setMockMethodCallHandler(openedChannel, null);
      folder.deleteSync(recursive: true);
    });

    test("is read by the app's Swift, and never touched from here", () async {
      // Files opens the person's own file. One kept in a folder called Inbox
      // looks like the copies iOS makes, and is not ours to delete.
      Directory('${folder.path}/Inbox').createSync();
      final file = File('${folder.path}/Inbox/Big Buck Bunny.torrent')
        ..writeAsBytesSync(_torrent);
      MethodCall? asked;
      messenger.setMockMethodCallHandler(openedChannel, (call) async {
        asked = call;
        return {'name': 'Big Buck Bunny.torrent', 'bytes': _torrent};
      });

      final item = await readOpenedFile(file.uri) as OpenedFile;

      expect(item.name, 'Big Buck Bunny.torrent');
      expect(item.bytes, _torrent);
      expect(asked!.method, 'read');
      expect(asked!.arguments, {
        'uri': file.uri.toString(),
        'limit': openedFileLimit,
      });
      expect(file.existsSync(), isTrue);
    });

    test('that iOS does not let us read says so', () async {
      messenger.setMockMethodCallHandler(
        openedChannel,
        (_) async => throw PlatformException(code: 'unreadable'),
      );
      expect(
        await readOpenedFile(folder.uri.resolve('a.torrent')),
        _refuses(OpenedRefusalReason.unreadable),
      );
    });
  });

  group('a file on the Mac', () {
    late Directory folder;

    setUp(() => folder = Directory.systemTemp.createTempSync('opened'));
    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      folder.deleteSync(recursive: true);
    });

    File inbox(String name) {
      Directory('${folder.path}/tmp-Inbox').createSync();
      return File('${folder.path}/tmp-Inbox/$name')..writeAsBytesSync(_torrent);
    }

    test("that is the user's own stays where it is", () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final file = inbox('a.torrent');

      expect(await readOpenedFile(file.uri), isA<OpenedFile>());
      expect(file.existsSync(), isTrue);
    });

    test('that is gone, or names another computer, says it could not be '
        'read', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      for (final uri in [
        folder.uri.resolve('gone.torrent'),
        Uri.parse('file://nas.local/share/a.torrent'),
      ]) {
        expect(
          await readOpenedFile(uri),
          _refuses(OpenedRefusalReason.unreadable),
          reason: '$uri',
        );
      }
    });

    test('too large is not read into memory', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final file = File('${folder.path}/a.torrent');
      // Sparse: the length is all that is asked of it.
      file.openSync(mode: FileMode.write)
        ..truncateSync(openedFileLimit + 1)
        ..closeSync();

      expect(
        await readOpenedFile(file.uri),
        _refuses(OpenedRefusalReason.tooLarge),
      );
    });
  });

  group('the platforms are told what Cupola opens', () {
    // Without these the system never offers Cupola for a link or a file, and
    // nothing in the app can tell.
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    final activity = File(
      'android/app/src/main/kotlin/com/matthwlabs/cupola/MainActivity.kt',
    ).readAsStringSync();
    final macDelegate = File(
      'macos/Runner/AppDelegate.swift',
    ).readAsStringSync();

    test('Android', () {
      expect(manifest, contains('<data android:scheme="magnet"/>'));
      for (final kind in DownloadKind.values) {
        expect(manifest, contains('"application/x-${_mime(kind)}"'));
        expect(
          manifest,
          contains(
            r'pathPattern=".*\\.'
            '${kind.name}"',
          ),
        );
      }
      // The channel the activity answers on, and the one refusal it names.
      expect(activity, contains('"${openedChannel.name}"'));
      expect(activity, contains('"too_large"'));
    });

    for (final platform in ['ios', 'macos']) {
      test(platform, () {
        final plist = File('$platform/Runner/Info.plist').readAsStringSync();
        expect(plist, contains('<string>magnet</string>'));
        for (final kind in DownloadKind.values) {
          expect(plist, contains('<string>${kind.name}</string>'));
          // Declared, and listed among what the app opens.
          final type = switch (kind) {
            DownloadKind.torrent => 'org.bittorrent.torrent',
            DownloadKind.nzb => 'com.matthwlabs.cupola.nzb',
          };
          expect('<string>$type</string>'.allMatches(plist), hasLength(2));
        }
      });
    }

    test('the Mac runner hands them over', () {
      expect(macDelegate, contains('"magnet"'));
      expect(macDelegate, contains('isFileURL'));
    });
  });
}

String _mime(DownloadKind kind) => switch (kind) {
  DownloadKind.torrent => 'bittorrent',
  DownloadKind.nzb => 'nzb',
};
