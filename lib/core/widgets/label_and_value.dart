import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/utils/percent_format.dart';

/// A label and its value on one line of a page of readouts: the shape the
/// torrents' pages, TrueNAS's, Unraid's and the containers' all draw, each in
/// its own styles.
///
/// What it holds for all of them is the reading. A screen reader hears one
/// thing, `Free: 41 percent`, where two texts were two stops and the second
/// said `41%` of nothing. And at a large reading size the label goes over the
/// value: a column measured for `Added on` broke the longer ones inside a word.
///
/// A null or empty [value] prints `—`: a figure nobody sent is not a zero, and
/// a blank would read as one that failed to load.
class LabelAndValue extends StatelessWidget {
  const LabelAndValue({
    super.key,
    required this.label,
    required this.value,
    required this.labelStyle,
    required this.valueStyle,
    this.labelWidth = 120,
    this.gap = 0,
    this.spokenValue,
  });

  final String label;
  final String? value;
  final TextStyle? labelStyle;
  final TextStyle? valueStyle;

  /// The column the labels of a page share.
  final double labelWidth;

  /// Between that column and the values.
  final double gap;

  /// What is said for the value when the figure alone does not say enough (a
  /// hot temperature names its limit).
  final String? spokenValue;

  @override
  Widget build(BuildContext context) {
    final shown = value?.isNotEmpty == true ? value! : '—';
    final name = Text(label, style: labelStyle);
    final figure = Text(shown, style: valueStyle);
    final over = MediaQuery.textScalerOf(context).scale(14) > 14 * 1.4;
    return Semantics(
      container: true,
      label: '$label: ${spokenValue ?? spokenLine(shown)}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: over
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [name, figure],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: labelWidth, child: name),
                  SizedBox(width: gap),
                  Expanded(child: figure),
                ],
              ),
      ),
    );
  }
}
