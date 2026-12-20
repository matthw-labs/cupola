/// The parts the Home's modules share inside their slab: the way on to the
/// page behind a module, the line that names a source that did not answer,
/// the art beside a row and the bar under it.
library;

import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/content_card.dart';
import 'package:cupola/core/widgets/fault_note.dart';
import 'package:cupola/features/services/domain/source_coverage.dart';

/// The way from a module to the page behind it: `See all in Activity`.
class HomeModuleLink extends StatelessWidget {
  const HomeModuleLink({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        customBorder: RoundedSuperellipseBorder(
          borderRadius: AppRadius.borderRadiusChip,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.meta
                      .weight(FontWeight.w600)
                      .copyWith(color: room.inkSecondary),
                ),
              ),
              Icon(
                Symbols.chevron_right_rounded,
                size: DesignTokens.sizeIconXs,
                color: room.inkSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The line over a module's rows that names the sources it reads without:
/// red when one did not answer, amber when one refused.
///
/// Silent to a screen reader: the module's own label already says it.
class HomeCoverageNote extends StatelessWidget {
  const HomeCoverageNote({
    super.key,
    required this.note,
    required this.coverage,
  });

  final String note;
  final SourceCoverage coverage;

  @override
  Widget build(BuildContext context) {
    // Away from home, the sources left out are the ones reached only there:
    // said in grey, in the state's words (`SABnzbd only works at home.`),
    // never as a fault.
    if (coverage.onlyAtHome) {
      return Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.xs),
        child: ExcludeSemantics(
          child: Text(
            coverageFailureSentence(coverage),
            style: AppType.meta.copyWith(
              color: CupolaRoom.of(context).inkSecondary,
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: ExcludeSemantics(
        child: coverage.anyDidNotAnswer
            ? FaultNote.unreachable(message: note)
            : FaultNote.fault(message: note),
      ),
    );
  }
}

/// The 36×54 art beside a module's row: the title's poster, or the plate of
/// the service it came from when there is none.
class HomeRowArt extends StatelessWidget {
  const HomeRowArt({super.key, required this.posterUrl, required this.icon})
    : _width = width,
      _height = height;

  /// The 44×66 art of a page's row, where the row carries more lines
  /// (Activity's downloads and what finished).
  const HomeRowArt.large({
    super.key,
    required this.posterUrl,
    required this.icon,
  }) : _width = largeWidth,
       _height = largeHeight;

  final String? posterUrl;
  final IconData icon;
  final double _width;
  final double _height;

  static const width = 36.0;
  static const height = 54.0;
  static const largeWidth = 44.0;
  static const largeHeight = 66.0;

  @override
  Widget build(BuildContext context) {
    final url = posterUrl;
    final room = CupolaRoom.of(context);
    return SizedBox(
      width: _width,
      height: _height,
      child: url == null || url.isEmpty
          ? DecoratedBox(
              decoration: ShapeDecoration(
                color: room.fillQuiet,
                shape: RoundedSuperellipseBorder(
                  borderRadius: AppRadius.borderRadiusChip,
                ),
              ),
              child: Icon(icon, size: _width * 0.5, color: room.inkSecondary),
            )
          : ContentCard.lit(imageUrl: url),
    );
  }
}

/// The 4pt bar under a row: how far it got, in [color] over the track.
class HomeRowBar extends StatelessWidget {
  const HomeRowBar({super.key, required this.value, required this.color});

  /// 0 to 1.
  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(AppRadius.pill),
      child: SizedBox(
        height: 4,
        child: LinearProgressIndicator(
          value: value.clamp(0, 1).toDouble(),
          minHeight: 4,
          color: color,
          backgroundColor: CupolaRoom.of(context).fillTrack,
        ),
      ),
    );
  }
}
