import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/byte_format.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/widgets/app_bottom_sheet.dart';
import 'package:cupola/features/proxmox/domain/pve_form.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// Picks out of a list that may have to be read first. Gives the values, empty
/// for `not set`, and null when nothing was chosen.
Future<List<String>?> showPveChoices(
  BuildContext context, {
  required String title,
  required Future<List<PveOption>> Function() load,
  required List<String> current,
  bool multiple = false,
  bool ordered = false,
  bool open = false,
  String? unset,
}) => AppBottomSheet.showScrollable<List<String>>(
  context: context,
  title: title,
  accent: ServiceKey.proxmox.accent,
  showClose: true,
  initialSize: 0.7,
  builder: (context, controller) => PveChoiceSheet(
    controller: controller,
    load: load,
    current: current,
    multiple: multiple,
    ordered: ordered,
    open: open,
    unset: unset,
  ),
);

/// [source]'s rows as options: the ones it wants, each once.
List<PveOption> pveOptionsOf(
  PveSource source,
  List<Map<String, dynamic>> rows,
) {
  final seen = <String>{};
  return [
    for (final row in rows)
      if (_wanted(source, row))
        if (stringOrNull(row[source.value]) case final value?)
          if (seen.add(value))
            PveOption(
              value,
              source.label == null
                  ? null
                  : [
                      stringOrNull(row[source.label]),
                      value,
                    ].nonNulls.join(dotSeparator),
              _detail(source, row),
            ),
  ]..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
}

bool _wanted(PveSource source, Map<String, dynamic> row) =>
    !source.except.contains('${row[source.value]}') &&
    source.where.entries.every((entry) {
      final held = '${row[entry.key] ?? ''}'.split(',');
      return entry.value.any(held.contains);
    });

String? _detail(PveSource source, Map<String, dynamic> row) {
  final key = source.detail;
  if (key == null) return null;
  if (key == 'size') {
    final size = intOrNull(row[key]);
    return size == null ? null : formatBytes(size);
  }
  return stringOrNull(row[key])?.trim();
}

class PveChoiceSheet extends StatefulWidget {
  const PveChoiceSheet({
    super.key,
    required this.controller,
    required this.load,
    required this.current,
    this.multiple = false,
    this.ordered = false,
    this.open = false,
    this.unset,
  });

  final ScrollController controller;
  final Future<List<PveOption>> Function() load;
  final List<String> current;
  final bool multiple;
  final bool ordered;
  final bool open;
  final String? unset;

  @override
  State<PveChoiceSheet> createState() => _PveChoiceSheetState();
}

class _PveChoiceSheetState extends State<PveChoiceSheet> {
  late final List<String> _picked = [...widget.current];
  List<PveOption>? _options;
  Object? _error;
  var _query = '';

  /// A short list is read at a glance: a search over it is one more thing on
  /// the page.
  static const _searchFrom = 8;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _error = null;
      _options = null;
    });
    try {
      final options = await widget.load();
      if (mounted) setState(() => _options = options);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  void _tap(String value) {
    if (!widget.multiple) {
      Navigator.of(context).pop([value]);
      return;
    }
    setState(
      () =>
          _picked.contains(value) ? _picked.remove(value) : _picked.add(value),
    );
  }

  @override
  Widget build(BuildContext context) {
    final options = _options;
    final needle = _query.trim().toLowerCase();
    // What is set and no longer in the list is still set: it is shown, so it
    // can be taken off.
    final all = [
      for (final value in widget.current)
        if (options != null && options.every((option) => option.value != value))
          PveOption(value),
      ...?options,
    ];
    final matches = [
      for (final option in all)
        if (needle.isEmpty ||
            option.label.toLowerCase().contains(needle) ||
            (option.detail ?? '').toLowerCase().contains(needle))
          option,
    ];
    final typed = _query.trim();
    final canType =
        widget.open &&
        typed.isNotEmpty &&
        all.every((option) => option.value != typed);
    return Column(
      children: [
        if (widget.open || all.length >= _searchFrom)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.gutter,
              0,
              AppSpacing.gutter,
              AppSpacing.m,
            ),
            child: TextField(
              autocorrect: false,
              enableSuggestions: false,
              onChanged: (value) => setState(() => _query = value),
              decoration: InputDecoration(
                prefixIcon: const Icon(Symbols.search_rounded),
                hintText: widget.open ? 'Search, or write one' : 'Search',
              ),
            ),
          ),
        Expanded(
          child: ListView(
            controller: widget.controller,
            children: [
              if (canType)
                ListTile(
                  leading: const Icon(Symbols.edit_rounded),
                  title: Text('Use “$typed”'),
                  onTap: () => _tap(typed),
                ),
              if (widget.unset != null && !widget.multiple && needle.isEmpty)
                _OptionTile(
                  option: PveOption('', widget.unset),
                  picked: _picked.isEmpty,
                  onTap: () => Navigator.of(context).pop(const <String>[]),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.gutter,
                  ),
                  child: PveFailure(
                    error: _error,
                    consequence: 'there is nothing to choose from',
                    onRetry: _load,
                  ),
                )
              else if (options == null)
                const Padding(
                  padding: EdgeInsets.all(AppSpacing.x2l),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (matches.isEmpty && !canType)
                PveQuiet(
                  needle.isEmpty
                      ? 'Proxmox has nothing to choose from here.'
                      : 'Nothing matches.',
                ),
              for (final option in matches)
                _OptionTile(
                  option: option,
                  picked: _picked.contains(option.value),
                  position: widget.ordered && _picked.contains(option.value)
                      ? _picked.indexOf(option.value) + 1
                      : null,
                  many: widget.multiple,
                  onTap: () => _tap(option.value),
                ),
            ],
          ),
        ),
        if (widget.multiple)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.gutter),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(_picked),
                  child: Text(
                    _picked.isEmpty
                        ? 'Use none'
                        : 'Use ${_picked.length} chosen',
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({
    required this.option,
    required this.picked,
    required this.onTap,
    this.many = false,
    this.position,
  });

  final PveOption option;
  final bool picked;
  final bool many;

  /// Its place, where the order says something.
  final int? position;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      selected: picked,
      child: ListTile(
        title: Text(option.label),
        subtitle: option.detail == null || option.detail!.isEmpty
            ? null
            : Text(
                option.detail!,
                style: theme.textTheme.bodySmall!.copyWith(
                  color: CupolaThemeColors.of(context).dimText,
                ),
              ),
        trailing: position != null
            ? Text(
                '$position',
                style: theme.textTheme.titleSmall!.tabular,
                semanticsLabel: 'Number $position',
              )
            : many
            ? Icon(
                picked
                    ? Symbols.check_box_rounded
                    : Symbols.check_box_outline_blank_rounded,
                size: DesignTokens.sizeIcon,
              )
            : picked
            ? const Icon(Symbols.check_rounded, size: DesignTokens.sizeIcon)
            : null,
        onTap: onTap,
      ),
    );
  }
}
