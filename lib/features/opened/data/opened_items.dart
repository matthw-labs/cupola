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

/// Asked for the content behind a `content:` address, which only Android's own
/// API can read (`MainActivity.readOpened`).
const openedChannel = MethodChannel('cupola/opened');

/// The refusal `MainActivity.readOpened` answers a file past the limit with.
const _tooLarge = 'too_large';

@visibleForTesting
Future<OpenedItem> readOpenedFile(Uri uri) async {
  try {
    return uri.isScheme('content')
        ? await _readContent(uri)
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

Future<OpenedItem> _readContent(Uri uri) async {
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

Future<OpenedItem> _readFile(Uri uri) async {
  // Never on Android, where any app can name a path in an intent it sends
  // here, Cupola's own preferences included. The systems that hand over a
  // `file:` address are the ones that let nobody else choose it.
  if (defaultTargetPlatform == TargetPlatform.android) {
    return const OpenedRefusal(OpenedRefusalReason.unreadable);
  }
  final file = File.fromUri(uri);
  try {
    if (await file.length() > openedFileLimit) {
      return const OpenedRefusal(OpenedRefusalReason.tooLarge);
    }
    return openedFile(
      name: uri.pathSegments.lastOrNull ?? '',
      bytes: await file.readAsBytes(),
    );
  } finally {
    await _discardInboxCopy(file);
  }
}

/// iOS opens a copy it made for Cupola, in an `Inbox` folder of the app's own
/// that nothing else ever empties. The Mac opens the user's own file, which is
/// left alone.
Future<void> _discardInboxCopy(File file) async {
  if (defaultTargetPlatform != TargetPlatform.iOS) return;
  if (!file.parent.path.endsWith('Inbox')) return;
  try {
    await file.delete();
  } on FileSystemException {
    // Still there: a few kilobytes, and not worth a word.
  }
}
