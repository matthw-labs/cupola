import 'package:material_ui/material_ui.dart';
import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/field_border.dart';

/// One text field, Cancel and Save, for a value a record's page edits.
///
/// The field's controller lives in this [State], so it is disposed with the
/// route's content: after the exit transition, never while the dialog is still
/// on screen fading out (a `showDialog` future completes when the route pops,
/// well before the transition ends). A controller owned by whoever awaited the
/// dialog is already gone at that point, and one nobody disposes is never
/// released.
///
/// Here rather than beside either caller because two features now edit one
/// value this way, and the second copy would drift on exactly the detail above.
class ValueFieldDialog<T> extends StatefulWidget {
  const ValueFieldDialog({
    super.key,
    required this.title,
    required this.initialText,
    required this.labelText,
    required this.hintText,
    required this.resultOf,
    this.keyboardType,
  });

  final String title;
  final String initialText;
  final String labelText;
  final String hintText;

  /// What Save and the keyboard's Done hand back for what was typed.
  final T Function(String raw) resultOf;

  final TextInputType? keyboardType;

  @override
  State<ValueFieldDialog<T>> createState() => _ValueFieldDialogState<T>();
}

class _ValueFieldDialogState<T> extends State<ValueFieldDialog<T>> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialText,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() => Navigator.of(context).pop(widget.resultOf(_controller.text));

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        keyboardType: widget.keyboardType,
        decoration: InputDecoration(
          labelText: widget.labelText,
          hintText: widget.hintText,
          border: FieldBorder(
            shape: RoundedSuperellipseBorder(
              borderRadius: AppRadius.borderRadiusField,
            ),
          ),
        ),
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _save(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}

/// What a speed-limit dialog answered.
class SpeedLimitResult {
  /// Bytes per second, `0` for no limit, or null when what was typed was not
  /// a figure and nothing should be written.
  final int? bytesPerSecond;

  const SpeedLimitResult._(this.bytesPerSecond);

  static const noChange = SpeedLimitResult._(null);
}

/// Asks for a per-record speed limit in KB/s, starting from [currentLimitBytes]
/// and treating an empty field as *no limit*.
///
/// Shared by the torrent clients: Transmission's and Deluge's per-torrent
/// limits are KB/s on the wire and qBittorrent's are bytes/s, so the dialog
/// edits one unit and each caller converts on its own side. That conversion is
/// the client's, and the words here are the same as the limit rows both Session
/// regions draw.
Future<SpeedLimitResult?> showSpeedLimitDialog(
  BuildContext context, {
  required String title,
  required int currentLimitBytes,
}) {
  return showDialog<SpeedLimitResult>(
    context: context,
    builder: (_) => ValueFieldDialog<SpeedLimitResult>(
      title: title,
      initialText: currentLimitBytes > 0
          ? _exactKbpsText(currentLimitBytes)
          : '',
      labelText: 'Limit (KB/s)',
      hintText: '0 = no limit',
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      resultOf: speedLimitOf,
    ),
  );
}

/// [bytes] in KB/s, exactly: a byte figure over 1024 terminates in at most 10
/// decimals, so the text round-trips through [speedLimitOf] to the same byte
/// limit and an unchanged Save writes nothing new.
String _exactKbpsText(int bytes) {
  var text = (bytes / 1024).toStringAsFixed(10);
  while (text.endsWith('0')) {
    text = text.substring(0, text.length - 1);
  }
  if (text.endsWith('.')) {
    text = text.substring(0, text.length - 1);
  }
  return text;
}

/// What was typed, in bytes per second: empty or `0` is no limit, and anything
/// that is not a number is [SpeedLimitResult.noChange].
///
/// A comma is read as the decimal separator: the keyboard that offers one on a
/// phone in this app's usual locales types `1,5`.
SpeedLimitResult speedLimitOf(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return const SpeedLimitResult._(0);
  final kbps = double.tryParse(trimmed.replaceAll(',', '.'));
  if (kbps == null || kbps < 0) return SpeedLimitResult.noChange;
  return kbps == 0
      ? const SpeedLimitResult._(0)
      : SpeedLimitResult._((kbps * 1024).round());
}
