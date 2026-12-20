import 'dart:async';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/features/qbittorrent/data/qbittorrent_service.dart';
import 'package:cupola/features/qbittorrent/data/qbittorrent_sync.dart';
import 'package:cupola/features/qbittorrent/domain/models/torrent.dart';
import 'package:cupola/features/qbittorrent/domain/models/transfer_info.dart';
import 'package:cupola/features/qbittorrent/domain/picked_torrent_file.dart';
import 'package:cupola/features/qbittorrent/presentation/qbittorrent_provider.dart';
import 'package:cupola/features/qbittorrent/presentation/widgets/add_torrent_button.dart';

void main() {
  Color inkOf(WidgetTester tester, Finder finder) {
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: finder, matching: find.byType(RichText)).first,
    );
    return paragraph.text.style!.color!;
  }

  double contrast(Color a, Color b) {
    final la = a.computeLuminance();
    final lb = b.computeLuminance();
    final hi = la > lb ? la : lb;
    final lo = la > lb ? lb : la;
    return (hi + 0.05) / (lo + 0.05);
  }

  for (final (name, theme) in [
    ('light', AppTheme.lightTheme()),
    ('dark', AppTheme.darkTheme()),
  ]) {
    // The label's `labelLarge` style carried the theme's text colour and
    // overrode the button's foreground: near-black on qBittorrent blue in
    // light theme, beside a white + glyph.
    testWidgets('the submit label and glyph share one legible ink ($name)', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: theme,
            home: const Scaffold(body: Center(child: AddTorrentButton())),
          ),
        ),
      );
      await tester.tap(find.byType(AddTorrentButton));
      await tester.pumpAndSettle();

      final submit = find.byType(FilledButton);
      expect(submit, findsOneWidget);
      final label = inkOf(
        tester,
        find.descendant(of: submit, matching: find.text('Add torrent')),
      );
      final glyph = inkOf(
        tester,
        find.descendant(of: submit, matching: find.byIcon(Symbols.add_rounded)),
      );

      // The ink button: the theme's primary under its on-ink, never the
      // client's colour (the brand book: the primary is ink).
      expect(label, glyph);
      expect(label, theme.colorScheme.onPrimary);
      expect(
        contrast(label, theme.colorScheme.primary),
        greaterThanOrEqualTo(4.5),
      );
    });
  }

  group('an add whose reply was lost', () {
    Future<_AddingQbittorrent> open(
      WidgetTester tester,
      _AddingQbittorrent service,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [qbittorrentServiceProvider.overrideWithValue(service)],
          child: MaterialApp(
            theme: AppTheme.darkTheme(),
            home: const Scaffold(body: Center(child: AddTorrentButton())),
          ),
        ),
      );
      await tester.tap(find.byType(AddTorrentButton));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Magnet / URL'),
        'magnet:?xt=urn:btih:new',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Add torrent'));
      await tester.pumpAndSettle();
      return service;
    }

    testWidgets('that the list shows is said to be added, and the sheet '
        'closes', (tester) async {
      final service = _AddingQbittorrent(
        landOnFailure: true,
        failure: _timedOut(),
      );
      await open(tester, service);

      expect(find.byType(Form), findsNothing);
      expect(find.text('Torrent added'), findsOneWidget);
      expect(find.textContaining('Could not add the torrent'), findsNothing);
    });

    testWidgets('that the list does not show is reported as not added', (
      tester,
    ) async {
      final service = _AddingQbittorrent(failure: _timedOut());
      await open(tester, service);

      expect(find.byType(Form), findsOneWidget);
      expect(find.textContaining('Could not add the torrent.'), findsOneWidget);
      expect(find.textContaining('may still have been added'), findsNothing);
    });

    testWidgets('that cannot be read back says it may still have been '
        'added', (tester) async {
      final service = _AddingQbittorrent(
        failure: _timedOut(),
        listUnreadable: true,
      );
      await open(tester, service);

      expect(find.byType(Form), findsOneWidget);
      expect(find.textContaining('may still have been added'), findsOneWidget);
    });
  });

  group('the add sheet lets go of what it made', () {
    // Three field controllers and the picked-files notifier were created each
    // time the sheet opened and never disposed.
    ({List<Object> created, List<Object> disposed}) track() {
      final created = <Object>[];
      final disposed = <Object>[];
      void record(ObjectEvent event) {
        final object = event.object;
        if (object is! TextEditingController &&
            object is! ValueNotifier<List<PickedTorrentFile>>) {
          return;
        }
        if (event is ObjectCreated) created.add(object);
        if (event is ObjectDisposed) disposed.add(object);
      }

      FlutterMemoryAllocations.instance.addListener(record);
      addTearDown(
        () => FlutterMemoryAllocations.instance.removeListener(record),
      );
      return (created: created, disposed: disposed);
    }

    Future<_AddingQbittorrent> open(WidgetTester tester) async {
      final service = _AddingQbittorrent();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [qbittorrentServiceProvider.overrideWithValue(service)],
          child: MaterialApp(
            theme: AppTheme.darkTheme(),
            home: const Scaffold(body: Center(child: AddTorrentButton())),
          ),
        ),
      );
      await tester.tap(find.byType(AddTorrentButton));
      await tester.pumpAndSettle();
      return service;
    }

    testWidgets('when it is closed without adding', (tester) async {
      final made = track();
      await open(tester);
      expect(made.created, hasLength(4));

      Navigator.of(tester.element(find.byType(Form))).pop();
      await tester.pumpAndSettle();

      expect(find.byType(Form), findsNothing);
      expect(made.disposed, unorderedEquals(made.created));
    });

    testWidgets('when it adds, and the page still says so', (tester) async {
      final made = track();
      final service = await open(tester);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Magnet / URL'),
        'magnet:?xt=urn:btih:abc',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Add torrent'));
      await tester.pumpAndSettle();

      expect(service.added, ['magnet:?xt=urn:btih:abc']);
      expect(find.byType(Form), findsNothing);
      expect(find.text('Torrent added'), findsOneWidget);
      expect(made.disposed, unorderedEquals(made.created));
    });

    testWidgets('a second tap while the add is in flight sends nothing', (
      tester,
    ) async {
      final gate = Completer<void>();
      final service = _AddingQbittorrent(addGate: gate);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [qbittorrentServiceProvider.overrideWithValue(service)],
          child: MaterialApp(
            theme: AppTheme.darkTheme(),
            home: const Scaffold(body: Center(child: AddTorrentButton())),
          ),
        ),
      );
      await tester.tap(find.byType(AddTorrentButton));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Magnet / URL'),
        'magnet:?xt=urn:btih:abc',
      );

      await tester.tap(find.widgetWithText(FilledButton, 'Add torrent'));
      await tester.pump();
      // The submit is in flight: the button is disabled, so this tap is a
      // no-op rather than a second racing write.
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Add torrent'),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Add torrent'));
      await tester.pump();

      gate.complete();
      await tester.pumpAndSettle();
      expect(service.added, ['magnet:?xt=urn:btih:abc']);
    });

    testWidgets('sends every picked file with its own name and bytes', (
      tester,
    ) async {
      final original = FilePickerPlatform.instance;
      addTearDown(() => FilePickerPlatform.instance = original);
      FilePickerPlatform.instance = _FakePicker([
        _PickedFile('one.torrent', Uint8List.fromList([1, 2, 3])),
        _PickedFile('two.torrent', Uint8List.fromList([4, 5])),
      ]);

      final service = await open(tester);
      await tester.tap(
        find.widgetWithText(OutlinedButton, 'Pick .torrent files'),
      );
      await tester.pumpAndSettle();
      expect(find.text('one.torrent'), findsOneWidget);
      expect(find.text('two.torrent'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Add torrent'));
      await tester.pumpAndSettle();

      expect(service.addedFiles.map((f) => f.name), [
        'one.torrent',
        'two.torrent',
      ]);
      expect(service.addedFiles.map((f) => f.bytes), [
        [1, 2, 3],
        [4, 5],
      ]);
      expect(service.added, isEmpty);
    });
  });
}

/// Hands the picker's files back without a native dialog.
class _FakePicker extends FilePickerPlatform {
  _FakePicker(this.files);

  final List<PlatformFile> files;

  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => files;
}

base class _PickedFile extends PlatformFile {
  _PickedFile(this.name, this._bytes);

  @override
  final String name;
  final Uint8List _bytes;

  @override
  Future<Uint8List> readAsBytes() async => _bytes;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

DioException _timedOut() => DioException(
  requestOptions: RequestOptions(path: '/api/v2/torrents/add'),
  type: DioExceptionType.receiveTimeout,
);

Torrent _torrent(String hash) => Torrent(
  hash: hash,
  name: hash,
  size: 1024,
  progress: 0,
  state: 'downloading',
  parsedState: TorrentState.fromString('downloading'),
  dlSpeed: 0,
  upSpeed: 0,
  eta: 0,
  category: '',
  tracker: '',
  tags: const [],
  ratio: 0,
  addedOn: 0,
  completed: 0,
  leechers: 0,
  seeders: 0,
  lastActivity: 0,
);

/// Records the links an add handed qBittorrent. Its list is what the read-back
/// sees: an add with [landOnFailure] puts the torrent there before it fails.
class _AddingQbittorrent implements QbittorrentService {
  _AddingQbittorrent({
    this.failure,
    this.landOnFailure = false,
    this.listUnreadable = false,
    this.addGate,
  });

  final added = <String>[];
  final addedFiles = <({String name, List<int> bytes})>[];
  final Object? failure;
  final bool landOnFailure;
  final bool listUnreadable;
  final Completer<void>? addGate;
  final _held = <Torrent>[];

  @override
  Future<QbittorrentMainData> mainData() async {
    if (listUnreadable) throw _timedOut();
    return QbittorrentMainData(
      torrents: List.of(_held),
      transfer: TransferInfo.fromJson(const {}),
    );
  }

  @override
  Future<void> addTorrentUrl(
    String url, {
    String? category,
    String? savePath,
  }) async {
    added.add(url);
    if (addGate case final gate?) await gate.future;
    if (landOnFailure) _held.add(_torrent('new'));
    if (failure != null) throw failure!;
  }

  @override
  Future<void> addTorrentFiles(
    List<MultipartFile> files, {
    String? category,
    String? savePath,
  }) async {
    for (final f in files) {
      final chunks = await f.finalize().toList();
      addedFiles.add((
        name: f.filename!,
        bytes: chunks.expand((c) => c).toList(),
      ));
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
