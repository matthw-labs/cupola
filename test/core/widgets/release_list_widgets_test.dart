import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/core/widgets/release_list_widgets.dart';
import '../../test_helpers/tooltip_finders.dart';

void main() {
  group('InfoChip', () {
    testWidgets('renders its icon and text', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: InfoChip(icon: Symbols.dns_rounded, text: 'NZBgeek'),
          ),
        ),
      );

      expect(find.byIcon(Symbols.dns_rounded), findsOneWidget);
      expect(find.text('NZBgeek'), findsOneWidget);
    });
  });

  group('CustomFormatChip', () {
    testWidgets('renders positive scores with a plus sign', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: CustomFormatChip(name: 'HDR', score: 10)),
        ),
      );

      expect(find.text('HDR'), findsOneWidget);
      expect(find.text('+10'), findsOneWidget);
    });

    testWidgets('renders negative scores without a plus sign', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: CustomFormatChip(name: 'BR-DISK', score: -5)),
        ),
      );

      expect(find.text('BR-DISK'), findsOneWidget);
      expect(find.text('-5'), findsOneWidget);
    });

    testWidgets('a penalty reads neutral, a reward keeps its green', (
      tester,
    ) async {
      // A negative score is the profile marking a format down, not a failure,
      // and red is reserved for a service that did not answer. The minus sign
      // carries the direction in words.
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                CustomFormatChip(name: 'BR-DISK', score: -5),
                CustomFormatChip(name: 'HDR', score: 10),
              ],
            ),
          ),
        ),
      );
      final scheme = Theme.of(
        tester.element(find.byType(CustomFormatChip).first),
      ).colorScheme;

      expect(
        tester.widget<Text>(find.text('-5')).style?.color,
        scheme.onSurfaceVariant,
      );
      expect(
        tester.widget<Text>(find.text('+10')).style?.color,
        statusToneColor(
          scheme,
          StatusTone.success,
          surface: scheme.surfaceContainerHigh,
          tintAlpha: 0.12,
        ),
      );
    });

    testWidgets('treats zero as a positive score', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: CustomFormatChip(name: 'x265', score: 0)),
        ),
      );

      expect(find.text('+0'), findsOneWidget);
    });
  });

  group('ReleaseListItem', () {
    testWidgets('renders the title and subtitle metadata', (tester) async {
      await _pumpReleaseItem(
        tester,
        release: buildRelease(
          title: 'My.Movie.2024.1080p',
          indexer: 'NZBgeek',
          size: 1073741824,
          seeders: 42,
          quality: {
            'quality': {'name': 'Bluray-1080p'},
          },
          ageMinutes: 2880,
        ),
      );

      expect(
        find.text(breakableReleaseName('My.Movie.2024.1080p')),
        findsOneWidget,
      );
      expect(find.text('NZBgeek'), findsOneWidget);
      expect(find.text('1.0\u00A0GB'), findsOneWidget);
      expect(find.text('42'), findsOneWidget);
      expect(find.textContaining('Bluray-1080p'), findsOneWidget);
      expect(find.text('2\u00A0d'), findsOneWidget);
      // A score of zero says nothing, so the row says nothing of it.
      expect(find.textContaining('+0'), findsNothing);
    });

    testWidgets('says a score beside the quality', (tester) async {
      await _pumpReleaseItem(
        tester,
        release: buildRelease(customFormatScore: 120),
      );

      expect(find.textContaining('+120'), findsOneWidget);
    });

    // A scene name has no spaces: in a proportional face it broke inside a
    // word at the edge (`UH D`). Every separator now offers the break.
    test('a scene name breaks after its separators', () {
      expect(breakableReleaseName('A.B-C_D'), 'A.\u200BB-\u200BC_\u200BD');
    });

    testWidgets('falls back to Unknown when the title is missing', (
      tester,
    ) async {
      await _pumpReleaseItem(tester, release: buildRelease(title: null));

      expect(find.text('Unknown'), findsOneWidget);
    });

    testWidgets('calls onGrab when the download button is tapped', (
      tester,
    ) async {
      var grabbed = false;

      await _pumpReleaseItem(
        tester,
        release: buildRelease(),
        onGrab: () => grabbed = true,
      );

      await tester.tap(find.byUiTooltip('Grab release'));
      await tester.pump();

      expect(grabbed, isTrue);
    });

    // Both used to measure 40 on a phone: the grab button sat in a tight 40
    // box, and the copy button's `VisualDensity.compact` took 8 off its padded
    // target. The floor is iOS's 44pt; Android's 48dp lands above it.
    testWidgets('grab and copy are reachable by a finger', (tester) async {
      await _pumpReleaseItem(tester, release: buildRelease());
      await _expandRelease(tester);

      for (final tooltip in ['Grab release', 'Copy release name']) {
        // An IconButton holds its tooltip; the copy's tooltip holds its
        // button.
        bool isButton(Widget widget) =>
            widget is IconButton || widget is ButtonStyleButton;
        final around = find.ancestor(
          of: find.byUiTooltip(tooltip),
          matching: find.byWidgetPredicate(isButton),
        );
        final size = tester.getSize(
          around.evaluate().isNotEmpty
              ? around.first
              : find
                    .descendant(
                      of: find.byUiTooltip(tooltip),
                      matching: find.byWidgetPredicate(isButton),
                    )
                    .first,
        );
        expect(size.width, greaterThanOrEqualTo(44), reason: tooltip);
        expect(size.height, greaterThanOrEqualTo(44), reason: tooltip);
      }
    }, variant: TargetPlatformVariant.mobile());

    // Only an approved release's grab is filled, in ink: the one bright
    // control of a list where most rows are refused.
    testWidgets('an approved release fills its grab and says so in green', (
      tester,
    ) async {
      await _pumpReleaseItem(
        tester,
        release: buildRelease(approved: true, rejections: const []),
      );

      final scheme = Theme.of(
        tester.element(find.byType(ReleaseListItem)),
      ).colorScheme;
      expect(_grabButtonFill(tester, 'Grab release'), scheme.primary);
      expect(
        tester.widget<Text>(find.text('Approved')).style?.color,
        _expectedTone(tester, StatusTone.success),
      );
    });

    testWidgets('a release with reservations has a quiet grab and no verdict', (
      tester,
    ) async {
      await _pumpReleaseItem(
        tester,
        release: buildRelease(approved: false, rejections: const []),
      );

      final scheme = Theme.of(
        tester.element(find.byType(ReleaseListItem)),
      ).colorScheme;
      expect(_grabButtonFill(tester, 'Grab release'), isNot(scheme.primary));
      expect(find.text('Approved'), findsNothing);
      expect(find.byIcon(Symbols.block_rounded), findsNothing);
    });

    testWidgets('shows a spinner instead of the grab button while grabbing', (
      tester,
    ) async {
      await _pumpReleaseItem(
        tester,
        release: buildRelease(),
        isGrabbing: true,
        settle: false,
      );

      expect(find.byUiTooltip('Grab release'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('shows the protocol and peer counts for torrents', (
      tester,
    ) async {
      await _pumpReleaseItem(
        tester,
        release: {
          ...buildRelease(seeders: 12),
          'protocol': 'torrent',
          'leechers': 3,
        },
      );

      expect(find.text('Torrent'), findsOneWidget);
      expect(find.text('12'), findsOneWidget);
    });

    testWidgets('shows string rejection reasons for rejected releases', (
      tester,
    ) async {
      await _pumpReleaseItem(
        tester,
        release: buildRelease(
          approved: false,
          rejections: const ['Minimum seeders not met'],
        ),
      );

      // Neutral (17/11): the *Arr read the release and refused it, which is
      // the decision engine working, not a fault. Collapsed, the row says the
      // first reason by a `block` glyph, in the neutral ink.
      final neutral = _expectedTone(tester, StatusTone.neutral);
      expect(
        tester.widget<Text>(find.text('Minimum seeders not met')).style?.color,
        neutral,
      );
      expect(
        tester.widget<Icon>(find.byIcon(Symbols.block_rounded)).color,
        neutral,
      );
      expect(find.byUiTooltip('Grab rejected release'), findsOneWidget);

      await _expandRelease(tester);

      expect(find.text('Rejection reasons'), findsOneWidget);
      expect(find.text('Minimum seeders not met'), findsOneWidget);

      // Open, the details list the reasons in the same neutral ink, with a
      // `block` glyph so they are not told apart by colour alone.
      final variant = Theme.of(
        tester.element(find.byType(ReleaseListItem)),
      ).colorScheme.onSurfaceVariant;
      expect(
        tester.widget<Text>(find.text('Minimum seeders not met')).style?.color,
        neutral,
      );
      expect(
        tester.widget<Text>(find.text('Rejection reasons')).style?.color,
        variant,
      );
      expect(find.byIcon(Symbols.error_rounded), findsNothing);
      expect(
        tester
            .widget<Icon>(
              find
                  .descendant(
                    of: find.byType(Row),
                    matching: find.byIcon(Symbols.block_rounded),
                  )
                  .last,
            )
            .color,
        neutral,
      );
    });

    testWidgets('shows object rejection reasons for rejected releases', (
      tester,
    ) async {
      await _pumpReleaseItem(
        tester,
        release: buildRelease(
          approved: false,
          rejections: const [
            {'reason': 'Protocol not allowed'},
          ],
        ),
      );

      await _expandRelease(tester);

      expect(find.text('Protocol not allowed'), findsOneWidget);
    });

    testWidgets('shows custom formats and a score badge when expanded', (
      tester,
    ) async {
      await _pumpReleaseItem(
        tester,
        release: buildRelease(
          customFormatScore: 4,
          customFormats: const [
            {'name': 'HDR', 'score': 5},
            {'name': 'DV', 'score': -1},
          ],
        ),
      );

      await _expandRelease(tester);

      expect(find.text('Custom formats'), findsOneWidget);
      expect(find.text('Score: +4'), findsOneWidget);
      expect(find.text('HDR'), findsOneWidget);
      expect(find.text('+5'), findsOneWidget);
      expect(find.text('DV'), findsOneWidget);
      expect(find.text('-1'), findsOneWidget);
    });

    testWidgets('shows an empty custom format message when appropriate', (
      tester,
    ) async {
      await _pumpReleaseItem(
        tester,
        release: buildRelease(customFormats: const [], rejections: const []),
      );

      await _expandRelease(tester);

      expect(find.text('No custom format data available'), findsOneWidget);
    });

    testWidgets('does not overflow on a narrow screen with long labels', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await _pumpReleaseItem(
        tester,
        release: {
          ...buildRelease(
            title:
                'Avatar.2009.Extended.Collectors.Edition.2160p.BluRay.DV.HDR.'
                '10.bit.Encode.AV1.DTS.5.1-R and H',
            indexer: 'Treasure Maps (Prowlarr)',
            quality: {
              'quality': {'name': 'Bluray-2160p Remux'},
            },
            customFormatScore: 2500,
            rejections: const ['Italian is wanted, but found English'],
            approved: false,
          ),
          'protocol': 'usenet',
        },
      );

      expect(tester.takeException(), isNull);

      await _expandRelease(tester);

      expect(tester.takeException(), isNull);
    });

    testWidgets('formats file sizes across units', (tester) async {
      await _pumpReleaseItem(tester, release: buildRelease(size: 500));
      expect(find.text('500\u00A0B'), findsOneWidget);

      // One decimal on every rung above bytes, from the shared
      // formatter; the row used to carry its own ladder that printed one
      // decimal at KB/MB, two at GB, and never reached TB at all.
      await _pumpReleaseItem(tester, release: buildRelease(size: 1536));
      expect(find.text('1.5\u00A0KB'), findsOneWidget);

      await _pumpReleaseItem(tester, release: buildRelease(size: 5242880));
      expect(find.text('5.0\u00A0MB'), findsOneWidget);

      await _pumpReleaseItem(
        tester,
        release: buildRelease(size: 2199023255552),
      );
      expect(find.text('2.0\u00A0TB'), findsOneWidget);
    });

    testWidgets('formats ages across minutes, hours, and days', (tester) async {
      await _pumpReleaseItem(tester, release: buildRelease(ageMinutes: 30));
      expect(find.text('30\u00A0min'), findsOneWidget);

      await _pumpReleaseItem(tester, release: buildRelease(ageMinutes: 120));
      expect(find.text('2\u00A0h'), findsOneWidget);

      await _pumpReleaseItem(tester, release: buildRelease(ageMinutes: 4320));
      expect(find.text('3\u00A0d'), findsOneWidget);
    });
  });
}

Map<String, dynamic> buildRelease({
  String? title = 'Test Release',
  String indexer = 'NZBgeek',
  num size = 1073741824,
  num seeders = 10,
  Map<String, dynamic>? quality,
  num ageMinutes = 60,
  int customFormatScore = 0,
  List<dynamic> customFormats = const [],
  List<dynamic> rejections = const [],
  bool approved = true,
}) {
  return {
    'title': title,
    'indexer': indexer,
    'size': size,
    'seeders': seeders,
    'quality':
        quality ??
        {
          'quality': {'name': 'Bluray-1080p'},
        },
    'ageMinutes': ageMinutes,
    'customFormatScore': customFormatScore,
    'customFormats': customFormats,
    'rejections': rejections,
    'approved': approved,
  };
}

Future<void> _pumpReleaseItem(
  WidgetTester tester, {
  required Map<String, dynamic> release,
  VoidCallback onGrab = _noop,
  bool isGrabbing = false,
  bool settle = true,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: ReleaseListItem(
            release: release,
            onGrab: onGrab,
            isGrabbing: isGrabbing,
          ),
        ),
      ),
    ),
  );
  // A busy row spins forever, so settling is opt-out.
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

/// Taps the card body (anywhere but the grab button) to expand the details.
Future<void> _expandRelease(WidgetTester tester) async {
  await tester.tap(find.byType(InkWell).first);
  await tester.pumpAndSettle();
}

/// The ink a tone is *supposed* to paint on the row's card, resolved exactly
/// as the widget resolves it. Pinning the raw palette constant instead made
/// these tests assert a hex rather than a meaning, so they failed the moment
/// the tones started being walked for contrast.
Color _expectedTone(WidgetTester tester, StatusTone tone) {
  final context = tester.element(find.byType(ReleaseListItem).first);
  final scheme = Theme.of(context).colorScheme;
  return statusToneColor(scheme, tone, surface: scheme.surfaceContainerHigh);
}

Color? _grabButtonFill(WidgetTester tester, String tooltip) {
  return tester
      .widget<IconButton>(
        find.ancestor(
          of: find.byUiTooltip(tooltip),
          matching: find.byType(IconButton),
        ),
      )
      .style
      ?.backgroundColor
      ?.resolve(const {});
}

void _noop() {}
