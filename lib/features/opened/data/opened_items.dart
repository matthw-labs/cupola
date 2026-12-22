import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/features/opened/domain/opened_item.dart';

/// What the system opened Cupola with, waiting to be shown: the oldest first.
///
/// Every platform hands a link or a file over as a route
/// (`pushRouteInformation`), the way it does `cupola://`. This hears it before
/// the router does and keeps it, so the page the user is on stays where it is
/// and the add form opens over it. It has to be watched above the `Router`
/// widget: observers are asked in the order they were added, and the first
/// that takes a route ends the round.
///
/// In memory only. A link tapped before the first run is over waits here until
/// there is a shell to show it (`OpenedItemHost`).
final openedItemsProvider =
    NotifierProvider<OpenedItemsNotifier, List<OpenedItem>>(
      OpenedItemsNotifier.new,
    );

class OpenedItemsNotifier extends Notifier<List<OpenedItem>>
    with WidgetsBindingObserver {
  @override
  List<OpenedItem> build() {
    WidgetsBinding.instance.addObserver(this);
    ref.onDispose(() => WidgetsBinding.instance.removeObserver(this));
    return const [];
  }

  @override
  Future<bool> didPushRouteInformation(RouteInformation routeInformation) {
    final uri = routeInformation.uri;
    if (!isOpenedUri(uri)) return SynchronousFuture(false);
    unawaited(open(uri));
    return SynchronousFuture(true);
  }

  /// Reads what [uri] names and keeps it.
  Future<void> open(Uri uri) async {
    final item = isMagnetUri(uri)
        ? openedMagnet(uri)
        : await ref.read(openedFileReaderProvider)(uri);
    if (!ref.mounted) return;
    state = [...state, item];
  }

  /// The oldest one waiting, gone from here once taken.
  OpenedItem? take() {
    if (state.isEmpty) return null;
    final first = state.first;
    state = state.sublist(1);
    return first;
  }
}

/// Reads the file at a `file:` or `content:` address.
typedef ReadOpenedFile = Future<OpenedItem> Function(Uri uri);

final openedFileReaderProvider = Provider<ReadOpenedFile>(
  (ref) => readOpenedFile,
);

/// Asked for a file only the system's own API can read: what is behind a
/// `content:` address on Android (`MainActivity.readOpened`), and on iOS the
/// person's own file, opened in place (`OpenedFilesChannel`).
const openedChannel = MethodChannel('cupola/opened');

/// The refusal both answer a file past the limit with.
const _tooLarge = 'too_large';

@visibleForTesting
Future<OpenedItem> readOpenedFile(Uri uri) async {
  try {
    return uri.isScheme('content') ||
            defaultTargetPlatform == TargetPlatform.iOS
        ? await _readThroughSystem(uri)
        : await _readFile(uri);
  } on PlatformException catch (error) {
    return OpenedRefusal(
      error.code == _tooLarge
          ? OpenedRefusalReason.tooLarge
          : OpenedRefusalReason.unreadable,
    );
  } on MissingPluginException {
    return const OpenedRefusal(OpenedRefusalReason.unreadable);
  } on IOException {
    return const OpenedRefusal(OpenedRefusalReason.unreadable);
  } on UnsupportedError {
    // A `file:` address that names another computer.
    return const OpenedRefusal(OpenedRefusalReason.unreadable);
  }
}

Future<OpenedItem> _readThroughSystem(Uri uri) async {
  final answer = await openedChannel.invokeMapMethod<String, Object?>('read', {
    'uri': uri.toString(),
    'limit': openedFileLimit,
  });
  final bytes = answer?['bytes'];
  if (bytes is! Uint8List) {
    return const OpenedRefusal(OpenedRefusalReason.unreadable);
  }
  return openedFile(name: answer?['name'] as String? ?? '', bytes: bytes);
}

/// Reads the file at [uri] on the Mac, which opens the user's own and leaves it
/// readable. It is left alone.
Future<OpenedItem> _readFile(Uri uri) async {
  // Never on Android, where any app can name a path in an intent it sends
  // here, Cupola's own preferences included.
  if (defaultTargetPlatform == TargetPlatform.android) {
    return const OpenedRefusal(OpenedRefusalReason.unreadable);
  }
  final file = File.fromUri(uri);
  if (await file.length() > openedFileLimit) {
    return const OpenedRefusal(OpenedRefusalReason.tooLarge);
  }
  return openedFile(
    name: uri.pathSegments.lastOrNull ?? '',
    bytes: await file.readAsBytes(),
  );
}
