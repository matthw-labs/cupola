/// The settings of a download client's running session, as Transmission, Deluge
/// and qBittorrent draw them.
library;

import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/section_header.dart';
import 'package:cupola/core/widgets/app_card.dart';

/// A titled group of a download client's own settings.
class SessionSection extends StatelessWidget {
  const SessionSection({
    super.key,
    required this.title,
    required this.children,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionHeader.flush(title: title, showChevron: false),
      const SizedBox(height: AppSpacing.m),
      SettingsGroupCard(children: children),
    ],
  );
}

/// One setting and what the client holds for it, said as one sentence.
class SessionValueRow extends StatelessWidget {
  const SessionValueRow({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.accent,
    this.hint,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String value;
  final Color accent;
  final String? hint;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: onTap != null,
      label: '$title, $value',
      hint: onTap == null ? null : hint,
      onTap: onTap,
      child: ExcludeSemantics(
        child: SettingsCard.grouped(
          leading: Icon(icon, size: DesignTokens.sizeIcon),
          title: title,
          trailing: Text(
            value,
            textAlign: TextAlign.end,
            style: Theme.of(
              context,
            ).textTheme.labelLarge?.weight(FontWeight.w600),
          ),
          onTap: onTap,
          accentColor: accent,
        ),
      ),
    );
  }
}

/// One setting that is on or off.
class SessionToggleRow extends StatelessWidget {
  const SessionToggleRow({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.enabled,
    required this.onChanged,
    required this.accent,
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;
  final Color accent;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final state = value ? 'On' : 'Off';
    final spoken = [title, state, ?subtitle].join(', ');
    final activate = enabled ? () => onChanged(!value) : null;
    return Semantics(
      container: true,
      enabled: enabled,
      toggled: value,
      label: spoken,
      hint: enabled ? 'toggles $title' : 'saving another setting',
      onTap: activate,
      child: ExcludeSemantics(
        child: SettingsCard.grouped(
          leading: Icon(icon, size: DesignTokens.sizeIcon),
          title: title,
          subtitle: subtitle,
          trailing: IgnorePointer(
            child: Switch(value: value, onChanged: enabled ? onChanged : null),
          ),
          onTap: activate,
          accentColor: accent,
        ),
      ),
    );
  }
}

/// Asks for the number of one setting. Null when nobody saved one.
Future<T?> showSessionNumberDialog<T extends num>(
  BuildContext context, {
  required String title,
  required String current,
  required T? Function(String value) parse,
  required bool Function(T value) valid,
  required String range,
  required Key fieldKey,
  bool decimal = false,
}) {
  return showDialog<T>(
    context: context,
    builder: (_) => _NumberDialog<T>(
      title: title,
      current: current,
      parse: parse,
      valid: valid,
      range: range,
      fieldKey: fieldKey,
      decimal: decimal,
    ),
  );
}

/// A number field with Cancel and Save, for one session preference.
///
/// The controller lives in this [State]: a `showDialog` future completes as the
/// route pops, well before the exit transition ends, so a controller disposed
/// after that `await` was gone while the field was still on screen fading out.
class _NumberDialog<T extends num> extends StatefulWidget {
  const _NumberDialog({
    required this.title,
    required this.current,
    required this.parse,
    required this.valid,
    required this.range,
    required this.fieldKey,
    required this.decimal,
  });

  final String title;
  final String current;
  final T? Function(String value) parse;
  final bool Function(T value) valid;
  final String range;
  final Key fieldKey;
  final bool decimal;

  @override
  State<_NumberDialog<T>> createState() => _NumberDialogState<T>();
}

class _NumberDialogState<T extends num> extends State<_NumberDialog<T>> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.current,
  );
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = widget.parse(_controller.text.trim());
    if (value == null || !widget.valid(value)) {
      setState(() => _error = 'Enter a value in range');
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        key: widget.fieldKey,
        controller: _controller,
        autofocus: true,
        keyboardType: TextInputType.numberWithOptions(decimal: widget.decimal),
        decoration: InputDecoration(
          labelText: widget.title,
          helperText: 'Accepted range: ${widget.range}',
          errorText: _error,
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Save')),
      ],
    );
  }
}
