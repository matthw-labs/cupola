import 'dart:io' show SocketException;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageRoute;
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_breakpoints.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/ambient_background.dart';
import 'package:cupola/core/widgets/fault_band.dart';
import 'package:cupola/core/widgets/inline_error_retry.dart';
import 'package:cupola/core/widgets/media_detail_body_metrics.dart';
import 'package:cupola/core/widgets/media_detail_header_metrics.dart';
import 'package:cupola/core/widgets/media_detail_poster_row.dart';
import 'package:cupola/core/widgets/media_detail_section_label.dart';
import 'package:cupola/core/widgets/media_detail_slot.dart';
import 'package:cupola/core/widgets/media_detail_view.dart';
import 'package:cupola/core/widgets/media_poster_card.dart';
import '../../test_helpers/tooltip_finders.dart';

const _kTitle = 'The Matrix';
const _kTopPadding = 59.0;

Widget _wrap(Widget home, {double textScale = 1.0, bool reduceMotion = false}) {
  return MaterialApp(
    home: home,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(textScale),
        padding: const EdgeInsets.only(top: _kTopPadding),
        disableAnimations: reduceMotion,
      ),
      child: child!,
    ),
  );
}

/// A body with one tall unlabelled box, which is the shape every hero test
/// wants: filler so the page scrolls.
MediaDetailBody _fillerBody() => const MediaDetailBody(
  operate: [
    MediaDetailSlot.box(child: SizedBox(height: 2000, width: double.infinity)),
  ],
);

MediaDetailView _detailView({
  String heroTag = 'poster_1',
  MediaDetailBody? body,
  Future<void> Function()? onRefresh,
  bool staggerSections = true,
}) {
  return MediaDetailView(
    title: _kTitle,
    accent: Colors.amber,
    heroFallbackIcon: Symbols.movie_rounded,
    onRefresh: onRefresh,
    staggerSections: staggerSections,
    posterRow: MediaDetailPosterRow(
      title: _kTitle,
      metadataItems: const ['2\u00A0h 16\u00A0min', '1999'],
      posterCard: MediaPosterCard(heroTag: heroTag),
    ),
    body: body ?? _fillerBody(),
  );
}

double _headerHeight(WidgetTester tester) => tester
    .getSize(
      find
          .descendant(
            of: find.byType(SliverPersistentHeader),
            matching: find.byType(ClipRect),
          )
          .first,
    )
    .height;

/// A distinguishable row type so the laziness test can count what was built
/// without matching every `SizedBox` in the tree.
class _LazyRow extends StatelessWidget {
  const _LazyRow();

  @override
  Widget build(BuildContext context) => const SizedBox(height: 56);
}

void main() {
  testWidgets('renders expanded hero with a hidden collapsed bar at rest', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(_detailView()));
    await tester.pump();

    // Title appears in the hero summary and (invisibly) in the collapsed bar.
    expect(find.text(_kTitle), findsNWidgets(2));
    // The header child is laid out at the full expanded extent.
    expect(
      _headerHeight(tester),
      _kTopPadding + MediaDetailHeaderMetrics.baseExpandedHeight,
    );
  });

  testWidgets('speaks exactly one title, scrolled and unscrolled', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_wrap(_detailView()));
    await tester.pump();

    expect(find.semantics.byLabel(_kTitle), findsOne);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await tester.pump();

    expect(find.semantics.byLabel(_kTitle), findsOne);
    handle.dispose();
  });

  testWidgets('back button stays tappable at both scroll extremes', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(
                  context,
                ).push(CupertinoPageRoute<void>(builder: (_) => _detailView())),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );

    final backTooltip = const DefaultMaterialLocalizations().backButtonTooltip;

    // Expanded: back pops.
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byUiTooltip(backTooltip));
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);

    // Collapsed: back still pops.
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await tester.pumpAndSettle();
    await tester.tap(find.byUiTooltip(backTooltip));
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hero flight lands in and returns from the pinned header', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: GestureDetector(
                onTap: () => Navigator.of(
                  context,
                ).push(CupertinoPageRoute<void>(builder: (_) => _detailView())),
                child: const SizedBox(
                  width: 130,
                  height: 195,
                  child: MediaPosterCard(heroTag: 'poster_1'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    // Outbound flight into the header.
    await tester.tap(find.byType(GestureDetector).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150)); // mid-flight
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();
    expect(find.text(_kTitle), findsNWidgets(2));

    // Return flight while the header is collapsed: the poster is clipped, not
    // opacity-zero, so the flight must not throw and must land on the source.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await tester.pumpAndSettle();
    final backTooltip = const DefaultMaterialLocalizations().backButtonTooltip;
    await tester.tap(find.byUiTooltip(backTooltip));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150)); // mid-flight
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();
    expect(find.text(_kTitle), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('survives a 2.0x reading size without exceptions', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(_detailView(), textScale: 2.0));
    await tester.pump();
    expect(tester.takeException(), isNull);

    expect(
      _headerHeight(tester),
      greaterThan(_kTopPadding + MediaDetailHeaderMetrics.baseExpandedHeight),
    );

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('the collapsing header never listens to the route animation', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(
                  context,
                ).push(CupertinoPageRoute<void>(builder: (_) => _detailView())),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // The delegate's `shouldRebuild` is deliberately always true and its build
    // sits inside a `LayoutBuilder`, so the destination-settle animation is
    // rebuilt once per frame across the whole collapse range. A
    // `CurvedAnimation` registers a status listener on its parent in its
    // constructor that only `dispose()` removes, and the parent here is the
    // *route's* animation, which outlives the page, so building one here left
    // a listener behind on every scroll frame.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await tester.pumpAndSettle();

    final fades = tester.widgetList<FadeTransition>(
      find.descendant(
        of: find.byType(SliverPersistentHeader),
        matching: find.byType(FadeTransition),
      ),
    );
    expect(fades, isNotEmpty);
    expect(fades.where((fade) => fade.opacity is CurvedAnimation), isEmpty);
  });

  testWidgets('disables overscroll stretch under Reduce Motion', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(_detailView(), reduceMotion: true));
    await tester.pump();

    final header = tester.widget<SliverPersistentHeader>(
      find.byType(SliverPersistentHeader),
    );
    expect(header.delegate.stretchConfiguration, isNull);

    await tester.pumpWidget(_wrap(_detailView()));
    await tester.pump();
    final animatedHeader = tester.widget<SliverPersistentHeader>(
      find.byType(SliverPersistentHeader),
    );
    expect(animatedHeader.delegate.stretchConfiguration, isNotNull);
  });

  testWidgets('loading and loaded headers share identical geometry', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(const MediaDetailLoadingView()));
    await tester.pump();
    final loadingHeight = _headerHeight(tester);

    await tester.pumpWidget(_wrap(_detailView()));
    await tester.pump();
    final loadedHeight = _headerHeight(tester);

    expect(loadingHeight, loadedHeight);
  });

  group('ambient wiring', () {
    // The highest-risk line in the whole composition change: get the Material
    // wrong and the ambient move is a silent no-op that still looks right in
    // dark theme, because an opaque `surface` fill and a glow over `surface`
    // are nearly the same colour there.
    testWidgets('publishes an AmbientBackground carrying the page accent', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(_detailView()));
      await tester.pump();

      final ambient = find.ancestor(
        of: find.byType(CustomScrollView),
        matching: find.byType(AmbientBackground),
      );
      expect(ambient, findsOneWidget);
      expect(tester.widget<AmbientBackground>(ambient).accent, Colors.amber);
    });

    testWidgets('keeps its Material transparent so the glow is not occluded', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(_detailView()));
      await tester.pump();

      final material = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(AmbientBackground),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(material.type, MaterialType.transparency);
      expect(material.color, isNull);
    });

    testWidgets('lights the loading skeleton from the same accent', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(const MediaDetailLoadingView(accent: Colors.amber)),
      );
      await tester.pump();

      final ambient = find.ancestor(
        of: find.byType(CustomScrollView),
        matching: find.byType(AmbientBackground),
      );
      expect(ambient, findsOneWidget);
      expect(tester.widget<AmbientBackground>(ambient).accent, Colors.amber);

      final material = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(AmbientBackground),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(material.type, MaterialType.transparency);
    });
  });

  group('region order', () {
    /// A body with every region filled, each holding one short labelled box, so
    /// all five land inside one tall viewport and are therefore all built.
    MediaDetailBody fiveRegions() => const MediaDetailBody(
      readout: SizedBox(
        key: ValueKey('readout'),
        height: 40,
        width: double.infinity,
      ),
      operate: [
        MediaDetailSlot.box(
          label: 'Episodes',
          count: '41 of 48',
          child: SizedBox(height: 40, width: double.infinity),
        ),
      ],
      synopsis: [
        MediaDetailSlot.box(
          label: 'Overview',
          child: SizedBox(height: 40, width: double.infinity),
        ),
      ],
      reference: [
        MediaDetailSlot.box(
          label: 'Details',
          child: SizedBox(height: 40, width: double.infinity),
        ),
        MediaDetailSlot.box(
          label: 'Genres',
          child: SizedBox(height: 40, width: double.infinity),
        ),
      ],
      related: [
        MediaDetailSlot.box(
          label: 'Cast',
          child: SizedBox(height: 40, width: double.infinity),
        ),
      ],
    );

    void useTallViewport(WidgetTester tester) {
      tester.view.physicalSize = const Size(390 * 3, 1600 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
    }

    testWidgets('emits the readout, then the four slot regions in order', (
      tester,
    ) async {
      useTallViewport(tester);
      await tester.pumpWidget(
        _wrap(_detailView(body: fiveRegions(), staggerSections: false)),
      );
      await tester.pump();

      final labels = tester
          .widgetList<MediaDetailSectionLabel>(
            find.byType(MediaDetailSectionLabel),
          )
          .map((label) => label.label)
          .toList();

      // Canonical order, and a variant may omit a region but never reorder one.
      expect(labels, ['Episodes', 'Overview', 'Details', 'Genres', 'Cast']);

      // The unlabelled readout comes first.
      final readoutY = tester
          .getTopLeft(find.byKey(const ValueKey('readout')))
          .dy;
      final firstLabelY = tester.getTopLeft(find.text('Episodes')).dy;
      expect(readoutY, lessThan(firstLabelY));
    });

    testWidgets('renders the manifest before the synopsis, laid out', (
      tester,
    ) async {
      useTallViewport(tester);
      await tester.pumpWidget(
        _wrap(_detailView(body: fiveRegions(), staggerSections: false)),
      );
      await tester.pump();

      // The one ordering regression this whole API exists to make impossible:
      // a lazy child list used to be emitted after every content section, so
      // Lidarr's albums landed below its genre chips.
      expect(
        tester.getTopLeft(find.text('Episodes')).dy,
        lessThan(tester.getTopLeft(find.text('Genres')).dy),
      );
      expect(
        tester.getTopLeft(find.text('Overview')).dy,
        lessThan(tester.getTopLeft(find.text('Details')).dy),
      );
    });

    testWidgets(
      'a lazy sliver region lands above later regions and stays lazy',
      (tester) async {
        useTallViewport(tester);
        await tester.pumpWidget(
          _wrap(
            _detailView(
              staggerSections: false,
              body: MediaDetailBody(
                operate: [
                  MediaDetailSlot.lazy(
                    label: 'Episodes',
                    sliver: SliverList.builder(
                      itemCount: 250,
                      itemBuilder: (context, index) => const _LazyRow(),
                    ),
                  ),
                ],
                reference: const [
                  MediaDetailSlot.box(
                    label: 'Genres',
                    child: SizedBox(height: 40, width: double.infinity),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump();

        // A 250-episode season builds the rows on screen, not 250 of them.
        final built = tester.widgetList<_LazyRow>(find.byType(_LazyRow)).length;
        expect(built, greaterThan(0));
        expect(
          built,
          lessThan(60),
          reason:
              'the lazy slot was flattened into a Column and lost its laziness',
        );

        // And it is still region 2: `Genres` is below it, off screen.
        expect(find.text('Episodes'), findsOneWidget);
        expect(find.text('Genres'), findsNothing);
      },
    );
  });

  group('gutter', () {
    testWidgets('insets a box slot by the resolved gutter', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 1200 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _wrap(
          _detailView(
            staggerSections: false,
            body: const MediaDetailBody(
              operate: [
                MediaDetailSlot.box(
                  child: SizedBox(
                    key: ValueKey('box'),
                    height: 40,
                    width: double.infinity,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      final box = tester.getRect(find.byKey(const ValueKey('box')));
      expect(box.left, MediaDetailMetrics.gutterOf(390));
      expect(box.right, 390 - MediaDetailMetrics.gutterOf(390));
    });

    testWidgets('centres the column on a wide macOS window', (tester) async {
      tester.view.physicalSize = const Size(1400, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _wrap(
          _detailView(
            staggerSections: false,
            body: const MediaDetailBody(
              operate: [
                MediaDetailSlot.box(
                  child: SizedBox(
                    key: ValueKey('box'),
                    height: 40,
                    width: double.infinity,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      final box = tester.getRect(find.byKey(const ValueKey('box')));
      expect(
        box.width,
        MediaDetailMetrics.bodyMaxWidth - 2 * AppSpacing.gutter,
      );
      expect(box.center.dx, closeTo(700, 0.01));
    });

    testWidgets('lands the readout rail on the column at both widths', (
      tester,
    ) async {
      // The readout is built above this view and cannot see the resolved
      // gutter, so it arrives pre-padded with the screen gutter and the spine
      // adds the centring surplus. A rail starting at the window edge while
      // every other section is centred is the failure this locks out.
      Widget withReadout() => _wrap(
        _detailView(
          staggerSections: false,
          body: const MediaDetailBody(
            readout: Padding(
              padding: EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
              child: SizedBox(
                key: ValueKey('cell'),
                height: 40,
                width: double.infinity,
              ),
            ),
          ),
        ),
      );

      tester.view.physicalSize = const Size(390 * 3, 1200 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(withReadout());
      await tester.pump();
      expect(
        tester.getRect(find.byKey(const ValueKey('cell'))).left,
        MediaDetailMetrics.gutterOf(390),
      );

      tester.view.physicalSize = const Size(1400, 1200);
      tester.view.devicePixelRatio = 1.0;
      await tester.pumpWidget(withReadout());
      await tester.pump();
      expect(
        tester.getRect(find.byKey(const ValueKey('cell'))).left,
        MediaDetailMetrics.gutterOf(1400),
      );
    });

    testWidgets('lands a band\'s glyph on the column edge, above the first '
        'box, at both widths', (tester) async {
      // A FaultBand and an InlineErrorRetry carry the screen gutter
      // themselves. Inside a region they would pay it twice, and the glyph
      // would sit 16pt in from the box it qualifies.
      Widget page(Widget band) => _wrap(
        _detailView(
          staggerSections: false,
          body: MediaDetailBody(
            band: band,
            operate: const [
              MediaDetailSlot.box(
                child: SizedBox(
                  key: ValueKey('box'),
                  height: 40,
                  width: double.infinity,
                ),
              ),
            ],
          ),
        ),
      );
      final bands = <Widget>[
        FaultBand.unreachable(serviceName: 'Radarr', onRetry: () {}),
        InlineErrorRetry(
          message:
              "Radarr's queue did not answer, so this page cannot tell "
              'whether the movie is downloading.',
          error: const SocketException('Connection refused'),
          onRetry: () {},
        ),
      ];

      for (final (size, ratio) in const [
        (Size(390 * 3, 1200 * 3), 3.0),
        (Size(1400, 1200), 1.0),
      ]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = ratio;
        addTearDown(tester.view.reset);
        for (final band in bands) {
          await tester.pumpWidget(page(band));
          await tester.pump();

          final box = tester.getRect(find.byKey(const ValueKey('box')));
          final glyph = tester.getRect(
            find.byIcon(Symbols.cloud_off_rounded).first,
          );
          expect(glyph.left, box.left, reason: '${band.runtimeType} $size');
          expect(
            glyph.bottom,
            lessThanOrEqualTo(box.top),
            reason: '${band.runtimeType} $size',
          );
        }
      }
    });

    testWidgets('hands the gutter to a rail so it can bleed past the column', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390 * 3, 1200 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      EdgeInsets? captured;
      await tester.pumpWidget(
        _wrap(
          _detailView(
            staggerSections: false,
            body: MediaDetailBody(
              related: [
                MediaDetailSlot.rail(
                  label: 'Cast',
                  builder: (padding) {
                    captured = padding;
                    return const SizedBox(height: 40, width: double.infinity);
                  },
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      expect(captured?.left, MediaDetailMetrics.gutterOf(390));
      expect(captured?.right, MediaDetailMetrics.gutterOf(390));
    });
  });

  group('header seam', () {
    // The hero's lower edge, measured rather than eyeballed.
    //
    // `AppGradients.heroScrim` bottoms out on *opaque* `surface`, which occludes
    // the page's ambient accent radials while the body one row below shows them.
    // Before the seam band, that put a hard single-row step across the full
    // width at every collapse position, in both themes: summed |dRGB| of 15 at
    // rest, 31 mid-collapse and 37 pinned (390x844, violet accent, x=195). An
    // opaque strip cutting the room's gradient is exactly what
    // `AmbientBackground` + `GlassSurface` exist to prevent.
    const seamTolerance = 10;

    const probeKey = ValueKey('seam_probe');

    /// No copy and no bar title on purpose: the hero's summary block slides
    /// *down* out of the band as it collapses and is hard-clipped at the same
    /// edge, so leaving it in would measure that (separate, hero-frozen) effect
    /// instead of the scrim/ambient boundary this band owns.
    Widget seamApp(Brightness brightness, ScrollController controller) =>
        MaterialApp(
          theme: brightness == Brightness.dark
              ? AppTheme.darkTheme()
              : AppTheme.lightTheme(),
          home: RepaintBoundary(
            key: probeKey,
            child: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(padding: const EdgeInsets.only(top: _kTopPadding)),
                child: PrimaryScrollController(
                  controller: controller,
                  child: MediaDetailView(
                    accent: const Color(0xFF8B5CF6),
                    heroFallbackIcon: Symbols.tv_rounded,
                    staggerSections: false,
                    posterRow: const MediaDetailPosterRow(
                      posterCard: SizedBox.shrink(),
                    ),
                    body: const MediaDetailBody(
                      operate: [
                        MediaDetailSlot.box(
                          child: SizedBox(height: 2000, width: double.infinity),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

    testWidgets('meets the body on a gradient across the whole collapse range', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      const maxExtent =
          _kTopPadding + MediaDetailHeaderMetrics.baseExpandedHeight;
      const minExtent =
          _kTopPadding + MediaDetailHeaderMetrics.baseCollapsedHeight;
      const range = maxExtent - minExtent;

      for (final brightness in Brightness.values) {
        // Endpoints are not enough: the boundary travels up the screen into the
        // hotter part of the glow as the header shrinks, so the step grew with
        // `t`. Sample across the range.
        for (final t in <double>[0.0, 0.25, 0.5, 0.75, 1.0]) {
          final controller = ScrollController();
          addTearDown(controller.dispose);
          await tester.pumpWidget(seamApp(brightness, controller));
          await tester.pump();
          controller.jumpTo(t * range);
          await tester.pump();

          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(probeKey),
          );
          late ByteData pixels;
          late int width;
          await tester.runAsync(() async {
            final image = await boundary.toImage();
            width = image.width;
            pixels = (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            image.dispose();
          });

          final edge = (maxExtent - t * range).round();
          int channel(int x, int y, int c) =>
              pixels.getUint8(((y * width + x) * 4) + c);
          int step(int x, int y) => List.generate(
            3,
            (c) => (channel(x, y, c) - channel(x, y - 1, c)).abs(),
          ).reduce((a, b) => a + b);

          // Two boundaries, not one. The band fixes the hero/body seam by
          // clipping the art group a gutter short, which *introduces* a second
          // boundary at the top of the band, so a fix that only moved the step
          // 16pt up the screen would pass on the first pair and fail here.
          final rows = <int>[
            edge - mediaDetailSeamBand.round(), // art group → band
            edge - mediaDetailSeamBand.round() + 1,
            edge, // band → body
            edge + 1,
          ];

          // Columns clear of the 82pt poster slot and the back button.
          for (final x in <int>[195, 300, 370]) {
            for (final y in rows) {
              expect(
                step(x, y),
                lessThan(seamTolerance),
                reason:
                    'hard edge at the hero/body boundary: $brightness, t=$t, '
                    'x=$x, row $y',
              );
            }
          }

          await tester.pumpWidget(const SizedBox.shrink());
        }
      }
    });
  });

  group('pull to refresh', () {
    testWidgets('is absent without onRefresh', (tester) async {
      await tester.pumpWidget(_wrap(_detailView()));
      await tester.pump();

      expect(find.byType(RefreshIndicator), findsNothing);
      // Deliberately no assertion that `physics` is null: `ScrollView`'s own
      // constructor substitutes `AlwaysScrollableScrollPhysics` for any primary
      // vertical scroll view, so the field is never null here and asserting it
      // would only be testing the framework.
    });

    testWidgets('wires the indicator below the pinned bar when given', (
      tester,
    ) async {
      var refreshed = 0;
      await tester.pumpWidget(
        _wrap(
          _detailView(
            onRefresh: () async {
              refreshed++;
            },
          ),
        ),
      );
      await tester.pump();

      final indicator = tester.widget<RefreshIndicator>(
        find.byType(RefreshIndicator),
      );
      // The theme's own spinner ink, not the page's accent: a refresh is not
      // a service's colour (it used to be painted in whatever was passed).
      expect(indicator.color, isNull);
      // Below the collapsed bar, so the spinner and the hero's overscroll
      // stretch are not two claimants on one gesture.
      expect(indicator.edgeOffset, greaterThan(_kTopPadding));
      expect(
        tester.widget<CustomScrollView>(find.byType(CustomScrollView)).physics,
        isA<AlwaysScrollableScrollPhysics>(),
      );

      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, 320),
        1000,
      );
      await tester.pumpAndSettle();
      expect(refreshed, 1);
    });
  });

  group('the side track', () {
    Future<void> pumpWide(WidgetTester tester, MediaDetailBody body) async {
      tester.view.physicalSize = const Size(1440, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        _wrap(_detailView(staggerSections: false, body: body)),
      );
      await tester.pump();
    }

    testWidgets('is the page\'s declaration, slot by slot', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      try {
        await pumpWide(
          tester,
          const MediaDetailBody(
            sideTrack: {'Details', 'Collection'},
            // One slot from the region that used to move wholesale, one from the
            // region that used to stay, and the case that kills every rule
            // cleverer than a set: two slots out of ONE region landing in
            // different tracks.
            operate: [MediaDetailSlot.box(label: 'Seasons', child: Text('s'))],
            reference: [
              MediaDetailSlot.box(label: 'Details', child: Text('d')),
            ],
            related: [
              MediaDetailSlot.box(label: 'Cast', child: Text('c')),
              MediaDetailSlot.box(label: 'Collection', child: Text('x')),
            ],
          ),
        );

        final seasons = tester.getRect(find.text('Seasons'));
        final cast = tester.getRect(find.text('Cast'));
        final details = tester.getRect(find.text('Details'));
        final collection = tester.getRect(find.text('Collection'));

        // Named → side track.
        expect(details.left, greaterThan(seasons.right));
        expect(collection.left, greaterThan(seasons.right));
        // Unnamed → main track, whatever region it came from.
        expect(cast.left, closeTo(seasons.left, 0.5));
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('undeclared pages keep the split they shipped with', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      try {
        await pumpWide(
          tester,
          const MediaDetailBody(
            operate: [MediaDetailSlot.box(label: 'Seasons', child: Text('s'))],
            reference: [
              MediaDetailSlot.box(label: 'Details', child: Text('d')),
            ],
          ),
        );

        // No set, so the old region rule still applies rather than the page
        // collapsing to one column under it.
        expect(
          tester.getRect(find.text('Seasons')).left,
          greaterThan(tester.getRect(find.text('Details')).right),
        );
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });

  group('the measured geometry', () {
    const columnKey = Key('column-slot');
    const trackKey = Key('track-slot');

    MediaDetailView spine() => _detailView(
      staggerSections: false,
      body: const MediaDetailBody(
        operate: [
          MediaDetailSlot.box(
            label: 'Column',
            child: SizedBox(key: columnKey, height: 24, width: double.infinity),
          ),
          MediaDetailSlot.box(
            label: 'Track',
            measure: MediaDetailMeasure.track,
            child: SizedBox(key: trackKey, height: 24, width: double.infinity),
          ),
        ],
      ),
    );

    Future<void> pumpAt(WidgetTester tester, double width) async {
      tester.view.physicalSize = Size(width, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(_wrap(spine()));
      await tester.pump();
    }

    testWidgets('a table is not held to the prose measure', (tester) async {
      // The rule, not the rendering: `bodyMaxWidth` is where the eye loses the
      // line it came from on the return sweep, and a table has no return sweep.
      // At 1000pt the centred column is 688: a 312pt margin around a four
      // column table, and the track slot must refuse it.
      await pumpAt(tester, 1000);

      expect(tester.getSize(find.byKey(columnKey)).width, 688);
      expect(
        tester.getSize(find.byKey(trackKey)).width,
        1000 - 2 * MediaDetailMetrics.trackGutter,
      );
    });

    testWidgets('a section label travels with the slot it names', (
      tester,
    ) async {
      await pumpAt(tester, 1000);

      // A heading indented 155pt from its own table reads as a heading for
      // something else.
      expect(
        tester.getRect(find.text('Track')).left,
        lessThan(tester.getRect(find.text('Column')).left),
      );
      expect(
        tester.getRect(find.text('Track')).left,
        closeTo(tester.getRect(find.byKey(trackKey)).left, 0.5),
      );
    });

    testWidgets('the second track opens only once the first one fits', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      try {
        // One pixel under the gate: two tracks here would leave the main one
        // below the reading measure it exists to hold.
        await pumpAt(tester, AppBreakpoints.contentWell - 1);
        expect(find.byType(SliverCrossAxisGroup), findsNothing);

        await pumpAt(tester, AppBreakpoints.contentWell);
        expect(find.byType(SliverCrossAxisGroup), findsOneWidget);
        expect(
          tester
              .widget<SliverConstrainedCrossAxis>(
                find.byType(SliverConstrainedCrossAxis),
              )
              .maxExtent,
          MediaDetailMetrics.sideTrackWidth,
        );
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
      // And what is left over still clears the reading measure.
      expect(
        AppBreakpoints.contentWell -
            MediaDetailMetrics.sideTrackWidth -
            AppSpacing.x2l,
        greaterThanOrEqualTo(MediaDetailMetrics.bodyMaxWidth),
      );
    });
  });
}
