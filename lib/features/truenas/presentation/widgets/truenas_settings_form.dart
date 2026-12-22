import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;
import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/capability/permission_refusal.dart';
import 'package:cupola/core/network/write_outcome.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/service_action.dart';
import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/widgets/ambient_scaffold.dart';
import 'package:cupola/core/widgets/app_bottom_sheet.dart';
import 'package:cupola/core/widgets/app_card.dart';
import 'package:cupola/core/widgets/app_dialog.dart';
import 'package:cupola/core/widgets/glass_app_bar.dart';
import 'package:cupola/core/widgets/page_title.dart';
import 'package:cupola/core/widgets/section_header.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/domain/truenas_settings_form.dart';
import 'package:cupola/features/truenas/presentation/truenas_actions.dart';

/// A settings form as a pushed page: sections of declared fields, edits kept
/// locally, and one bottom action that reads `Review 2 changes`.
///
/// Nothing is sent until the review sheet is confirmed. On a save, the form
/// reads the config back: a changed key that comes back different stays on
/// the page with `TrueNAS kept …` under it; otherwise the page closes with
/// `Settings saved`. A refusal keeps the edits and maps each attribute the
/// middleware named onto its field, in amber; the rest sit in one banner.
class TrueNasSettingsForm extends ConsumerStatefulWidget {
  const TrueNasSettingsForm({
    super.key,
    required this.title,
    required this.summary,
    required this.sections,
    required this.config,
    required this.save,
    required this.reread,
    required this.invalidate,
    this.initialEdits = const {},
    this.initialRefusal = const [],
    this.reviewWarning,
  });

  final String title;

  /// The line under the title, e.g. `TrueNAS · System`.
  final String summary;
  final List<TrueNasSettingSection> sections;

  /// The config as it was read: what the form holds until a save.
  final Map<String, Object?> config;

  /// Sends the patch. Throws what the client throws. Returns the sentence the
  /// closing toast says instead of `Settings saved`, when the save landed but
  /// something after the write did not (a restart the server refused).
  final Future<String?> Function(Map<String, Object?> patch) save;

  /// Reads the config back after a save.
  final Future<Map<String, Object?>> Function() reread;

  /// Providers a save makes stale, invalidated once the outcome is known.
  final List<ProviderOrFamily> invalidate;

  /// Edits the form opens with. Used by the catalog to draw a state; the app
  /// opens the form with none.
  final Map<String, Object?> initialEdits;

  /// Refusals the form opens with, as a save would have left them.
  final List<TrueNasFieldError> initialRefusal;

  /// A warning the review sheet shows under the changes, in the amber fault
  /// tone, for a change TrueNAS applies at once with no way back. Set it only
  /// for a form whose save cannot be undone from the app; null for the rest.
  final String? reviewWarning;

  @override
  ConsumerState<TrueNasSettingsForm> createState() =>
      _TrueNasSettingsFormState();
}

class _TrueNasSettingsFormState extends ConsumerState<TrueNasSettingsForm> {
  late Map<String, Object?> _held;
  final _text = <String, TextEditingController>{};
  final _toggles = <String, bool>{};
  final _choices = <String, Object?>{};
  final _loaded = <String, List<TrueNasChoice>>{};
  final _choiceFailed = <String>{};
  final _choiceLoading = <String>{};
  var _refusal = <TrueNasFieldError>[];
  var _kept = <String, Object?>{};
  var _busy = false;

  List<TrueNasSettingField> get _fields => [
    for (final section in widget.sections) ...section.fields,
  ];

  @override
  void initState() {
    super.initState();
    _held = Map.of(widget.config);
    for (final field in _fields) {
      switch (field) {
        case TrueNasTextField() || TrueNasIntField():
          _text[field.key] = TextEditingController(
            text: settingText(field.valueIn(_held)) ?? '',
          );
        case TrueNasToggleField():
          _toggles[field.key] = field.valueIn(_held) == true;
        case TrueNasChoiceField():
          _choices[field.key] = field.valueIn(_held);
          _loadChoices(field);
        case TrueNasReadOnlyField():
          break;
      }
    }
    for (final entry in widget.initialEdits.entries) {
      _setEdit(entry.key, entry.value);
    }
    _refusal = [...widget.initialRefusal];
  }

  @override
  void dispose() {
    for (final controller in _text.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _loadChoices(TrueNasChoiceField field) {
    _choiceLoading.add(field.key);
    field.loadChoices().then(
      (list) {
        if (!mounted) return;
        setState(() {
          _choiceLoading.remove(field.key);
          // An empty list offers nothing to pick: the same failure as none.
          if (list.isEmpty) {
            _choiceFailed.add(field.key);
          } else {
            _loaded[field.key] = list;
          }
        });
      },
      onError: (Object _) {
        if (!mounted) return;
        setState(() {
          _choiceLoading.remove(field.key);
          _choiceFailed.add(field.key);
        });
      },
    );
  }

  void _retryChoices(TrueNasChoiceField field) {
    setState(() => _choiceFailed.remove(field.key));
    _loadChoices(field);
  }

  void _setEdit(String key, Object? value) {
    final controller = _text[key];
    if (controller != null) {
      controller.text = settingText(value) ?? '';
      return;
    }
    if (_toggles.containsKey(key)) {
      _toggles[key] = value == true;
      return;
    }
    _choices[key] = value;
  }

  /// The edited values that can be saved. A field with a problem is left out:
  /// it cannot be sent, and the review is not offered while it stands.
  Map<String, Object?> _edited() {
    final out = <String, Object?>{};
    for (final field in _fields) {
      switch (field) {
        case TrueNasTextField():
          final text = _text[field.key]!.text;
          if (settingProblem(field, text) == null) {
            out[field.key] =
                settingText(text.trim()) ??
                (field.emptyWhenCleared ? '' : null);
          }
        case TrueNasIntField():
          final text = _text[field.key]!.text;
          if (settingProblem(field, text) == null) {
            out[field.key] = int.parse(text.trim());
          }
        case TrueNasToggleField():
          out[field.key] = _toggles[field.key];
        case TrueNasChoiceField():
          out[field.key] = _choices[field.key];
        case TrueNasReadOnlyField():
          break;
      }
    }
    return out;
  }

  Map<String, String> _problems() {
    final out = <String, String>{};
    for (final field in _fields) {
      final controller = _text[field.key];
      if (controller == null) continue;
      final problem = settingProblem(field, controller.text);
      if (problem != null) out[field.key] = problem;
    }
    return out;
  }

  void _setToggle(String key, bool value) {
    if (_busy) return;
    _touched(key);
    setState(() => _toggles[key] = value);
  }

  void _setChoice(String key, Object? value) {
    if (_busy) return;
    _touched(key);
    setState(() => _choices[key] = value);
  }

  List<TrueNasSettingChange> get _changes =>
      settingChanges(fields: _fields, held: _held, edited: _edited());

  /// An edit clears the refusal and the kept note of the field it touches.
  /// While a save is out the form holds still: an edit then would be silently
  /// overwritten by the read-back, and a leave would discard a write the
  /// server is already applying.
  void _touched(String key) {
    if (_busy) return;
    setState(() {
      _refusal.removeWhere((e) => fieldErrorFor([e], key) != null);
      _kept.remove(key);
    });
  }

  Map<String, List<TrueNasChoice>> get _choiceLists => _loaded;

  Future<void> _review(List<TrueNasSettingChange> changes) async {
    final confirmed = await AppBottomSheet.show<bool>(
      context: context,
      title: 'Apply ${_countLabel(changes.length, 'change', 'changes')}?',
      accent: ServiceKey.truenas.accent,
      showClose: true,
      builder: (sheetContext) => TrueNasChangeReviewSheet(
        changes: changes,
        choices: _choiceLists,
        warning: widget.reviewWarning,
        onApply: () => Navigator.of(sheetContext).pop(true),
        onKeep: () => Navigator.of(sheetContext).pop(false),
      ),
    );
    if (confirmed == true && mounted) await _apply(changes);
  }

  Future<void> _apply(List<TrueNasSettingChange> changes) async {
    setState(() => _busy = true);
    final patch = settingPatch(changes);
    List<TrueNasFieldError> refused = const [];
    Map<String, Object?>? readBack;
    String? notice;
    var landed = false;

    final say = outcomeSayer(context);
    final saved = await runTrueNasAction(
      context,
      ref,
      action: () async {
        try {
          notice = await widget.save(patch);
        } catch (error) {
          if (error is TrueNasRpcException && error.fieldErrors.isNotEmpty) {
            refused = error.fieldErrors;
            return;
          }
          if (isPermissionRefusal(error) || !writeMayHaveLanded(error)) {
            rethrow;
          }
          landed = true;
        }
        // The write is done by now. A read that fails here does not undo it,
        // so the action still completes and the page says what it can.
        try {
          readBack = await widget.reread();
        } on Object {
          readBack = null;
        }
      },
      failureMessage: 'Could not save',
      invalidate: widget.invalidate,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (!saved) return;

    if (refused.isNotEmpty) {
      setState(() => _refusal = refused.toList());
      return;
    }

    final now = readBack;
    if (landed && now == null) {
      say(
        (at) => SnackBarHelper.info(at, 'TrueNAS may have saved part of it.'),
      );
      Navigator.of(context).pop();
      return;
    }

    final kept = now == null
        ? const <String, Object?>{}
        : keptSettings(sent: changes, readBack: now);
    if (kept.isEmpty) {
      final message = notice;
      say(
        (at) => message == null
            ? SnackBarHelper.success(at, 'Settings saved')
            : SnackBarHelper.info(at, message),
      );
      Navigator.of(context).pop();
      return;
    }
    _adoptHeld(now!);
    setState(() => _kept = kept);
    // The save's own notice (a change that waits for the web UI restart)
    // outranks the partial-save line: the kept notes already say under each
    // field what the server holds, and the notice is the one sentence the
    // page itself never shows.
    if (notice case final message?) {
      say((at) => SnackBarHelper.info(at, message));
    } else if (landed) {
      say(
        (at) => SnackBarHelper.info(
          at,
          'TrueNAS saved part of it. This is what it holds now.',
        ),
      );
    }
  }

  /// Makes [config] the held state and shows its values in the fields.
  void _adoptHeld(Map<String, Object?> config) {
    setState(() {
      _held = Map.of(config);
      for (final field in _fields) {
        if (field is TrueNasReadOnlyField) continue;
        _setEdit(field.key, field.valueIn(_held));
      }
    });
  }

  Future<void> _leave() async {
    // A save in flight cannot be left: the write may already be landing, and
    // discarding the page would not discard it.
    if (_busy) return;
    final changes = _changes;
    if (changes.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    final count = _countLabel(changes.length, 'change', 'changes');
    final result = await showAppConfirmDialog(
      context: context,
      title: 'Discard $count?',
      confirmLabel: 'Discard $count',
      cancelLabel: 'Keep editing',
    );
    if (result.confirmed && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final changes = _changes;
    final problems = _problems();
    final ready = changes.isNotEmpty && problems.isEmpty && !_busy;
    final allKeys = [for (final f in _fields) f.key];
    final unmapped = unmappedFieldErrors(_refusal, allKeys);

    return PopScope(
      canPop: changes.isEmpty && !_busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: AmbientScaffold(
        accent: ServiceKey.truenas.accent,
        appBar: GlassAppBar.inPage(
          pageTitle: widget.title,
          actions: [
            TextButton(
              onPressed: _busy ? null : _leave,
              child: const Text('Cancel'),
            ),
          ],
        ),
        // The name is the page's heading and scrolls away under the bar, which
        // says it once it has (`GlassAppBar.inPage`), as on every TrueNAS page.
        // The action sits under the scroll, not over it: the list ends above it.
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: NestedScrollView(
                headerSliverBuilder: (context, innerBoxIsScrolled) => [
                  SliverToBoxAdapter(
                    child: PageTitle(
                      widget.title,
                      summary: Text(widget.summary),
                    ),
                  ),
                ],
                body: ListView(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.gutter,
                    AppSpacing.m,
                    AppSpacing.gutter,
                    AppSpacing.gutter,
                  ),
                  children: [
                    if (unmapped.isNotEmpty) ...[
                      _RefusalBanner(
                        messages: [for (final e in unmapped) e.message],
                      ),
                      const SizedBox(height: AppSpacing.l),
                    ],
                    for (final section in widget.sections) ...[
                      // Flush to the card's edge, as the other TrueNAS pages set their
                      // headings (`SectionHeader.flush`), with the spacing they use.
                      const SizedBox(height: AppSpacing.l),
                      SectionHeader.flush(
                        title: section.title,
                        showChevron: false,
                      ),
                      const SizedBox(height: AppSpacing.m),
                      AppCard.surfaceOutlined(
                        // A Material ancestor for the switches and list tiles: the
                        // card's decoration would otherwise hide their ink.
                        child: Material(
                          type: MaterialType.transparency,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final field in section.fields)
                                _FieldRow(
                                  key: ValueKey(field.key),
                                  field: field,
                                  form: this,
                                  problem: problems[field.key],
                                  refusal: fieldErrorFor(
                                    _refusal,
                                    field.key,
                                  )?.message,
                                  kept: _kept.containsKey(field.key)
                                      ? 'TrueNAS kept ${settingDisplay(field, _kept[field.key], choices: _loaded[field.key] ?? const [])}'
                                      : null,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.gutter,
                  AppSpacing.m,
                  AppSpacing.gutter,
                  AppSpacing.gutter,
                ),
                child: FilledButton(
                  onPressed: ready ? () => _review(changes) : null,
                  child: _busy
                      ? _SavingLabel(
                          color: Theme.of(
                            context,
                          ).colorScheme.onSurface.withValues(alpha: 0.38),
                        )
                      : Text(
                          changes.isEmpty
                              ? 'Review changes'
                              : 'Review ${_countLabel(changes.length, 'change', 'changes')}',
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Past 130% text the labels take a line of their own: the brand book stacks a
/// row's controls under its text rather than squeeze the text (the app detail
/// page uses the same threshold).
bool _largeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(16) > 16 * 1.3;

String _countLabel(int count, String noun, String plural) =>
    '$count ${count == 1 ? noun : plural}';

/// The bottom action while a save is out: a small spinner in the button's
/// foreground, then `Saving…`. The button stays disabled.
class _SavingLabel extends StatelessWidget {
  const _SavingLabel({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: DesignTokens.sizeIconXs,
          height: DesignTokens.sizeIconXs,
          child: CircularProgressIndicator(strokeWidth: 2, color: color),
        ),
        const SizedBox(width: AppSpacing.m),
        const Text('Saving…'),
      ],
    );
  }
}

/// The one amber banner for refusals no field claims.
class _RefusalBanner extends StatelessWidget {
  const _RefusalBanner({required this.messages});

  final List<String> messages;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final amber = statusToneColor(scheme, StatusTone.warning);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.l),
      decoration: ShapeDecoration(
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(AppSpacing.m),
          side: BorderSide(color: amber),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'TrueNAS refused the changes:',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          for (final message in messages)
            Text(message, style: Theme.of(context).textTheme.bodyMedium),
        ],
      ),
    );
  }
}

/// One field's row: the control, and one footnote under it when it has a
/// problem to say (a refusal in amber, a kept value in blue, an invalid
/// entry in the dim ink).
class _FieldRow extends StatelessWidget {
  const _FieldRow({
    super.key,
    required this.field,
    required this.form,
    this.problem,
    this.refusal,
    this.kept,
  });

  final TrueNasSettingField field;
  final _TrueNasSettingsFormState form;
  final String? problem;
  final String? refusal;
  final String? kept;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dim = CupolaThemeColors.of(context).dimText;
    final control = switch (field) {
      TrueNasTextField() => _TextRow(field: field, form: form),
      TrueNasIntField() => _TextRow(field: field, form: form),
      TrueNasToggleField() => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(field.label),
        value: form._toggles[field.key] ?? false,
        onChanged: form._busy
            ? null
            : (value) => form._setToggle(field.key, value),
      ),
      TrueNasChoiceField choice => _ChoiceRow(field: choice, form: form),
      TrueNasReadOnlyField readOnly => _ReadOnlyRow(
        field: readOnly,
        form: form,
      ),
    };
    final footnote = refusal ?? kept ?? problem;
    final tone = refusal != null
        ? statusToneColor(scheme, StatusTone.warning)
        : kept != null
        ? statusToneColor(scheme, StatusTone.info)
        : dim;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          control,
          if (footnote != null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(
                footnote,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: tone),
              ),
            ),
        ],
      ),
    );
  }
}

class _TextRow extends StatelessWidget {
  const _TextRow({required this.field, required this.form});

  final TrueNasSettingField field;
  final _TrueNasSettingsFormState form;

  @override
  Widget build(BuildContext context) {
    final controller = form._text[field.key]!;
    final isInt = field is TrueNasIntField;
    final text = field;
    final optional = text is TrueNasTextField && !text.requiredValue;
    final kind = text is TrueNasTextField ? text.kind : TrueNasTextKind.text;
    final multiline = kind == TrueNasTextKind.message;
    // Every kind but a message is one line of a name, an address or an email:
    // no autocorrect and no suggestions, which would rewrite what was typed.
    final plainWords = kind != TrueNasTextKind.message;
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) => TextField(
        controller: controller,
        enabled: !form._busy,
        minLines: multiline ? 1 : null,
        maxLines: multiline ? 5 : 1,
        keyboardType: isInt
            ? TextInputType.number
            : switch (kind) {
                TrueNasTextKind.text => TextInputType.text,
                TrueNasTextKind.address => TextInputType.url,
                TrueNasTextKind.email => TextInputType.emailAddress,
                TrueNasTextKind.message => TextInputType.multiline,
              },
        textCapitalization: multiline
            ? TextCapitalization.sentences
            : TextCapitalization.none,
        autocorrect: !plainWords,
        enableSuggestions: !plainWords,
        inputFormatters: isInt
            ? [FilteringTextInputFormatter.digitsOnly]
            : null,
        onChanged: (_) => form._touched(field.key),
        decoration: InputDecoration(
          labelText: field.label,
          suffixIcon: optional && value.text.isNotEmpty
              ? IconButton(
                  tooltip: 'Clear',
                  icon: const Icon(Symbols.clear_rounded),
                  onPressed: form._busy
                      ? null
                      : () {
                          controller.clear();
                          form._touched(field.key);
                        },
                )
              : null,
        ),
      ),
    );
  }
}

class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({required this.field, required this.form});

  final TrueNasChoiceField field;
  final _TrueNasSettingsFormState form;

  /// A list of seven or fewer is a menu; a longer one a searchable sheet.
  static const _menuLimit = 7;

  @override
  Widget build(BuildContext context) {
    final choices = form._loaded[field.key] ?? const <TrueNasChoice>[];
    final value = form._choices[field.key];
    final shown = settingDisplay(field, value, choices: choices);
    final current = value;
    final failed = form._choiceFailed.contains(field.key);
    final loading = form._choiceLoading.contains(field.key);
    final dim = CupolaThemeColors.of(context).dimText;
    // Only a loaded list can be picked from. A failed read keeps the current
    // value on the row, read-only, and says why with a retry under it.
    final canPick = choices.isNotEmpty && !failed;
    final Widget? trailing = loading
        ? const SizedBox(
            width: DesignTokens.sizeIconXs,
            height: DesignTokens.sizeIconXs,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : canPick
        ? const Icon(Symbols.unfold_more_rounded, size: DesignTokens.sizeIconS)
        : null;
    // Past 130% text the value stacks under the label, whole, the chevron
    // beside it. Below, the value sits at the row's end and wraps to a second
    // line rather than cut off.
    final large = _largeText(context);
    final row = large
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(field.label),
              Row(
                children: [
                  Expanded(child: Text(shown)),
                  if (trailing != null)
                    Padding(
                      padding: const EdgeInsets.only(left: AppSpacing.m),
                      child: trailing,
                    ),
                ],
              ),
            ],
          )
        // The value sits in a column of its own that starts at the same x in
        // every row, whether or not the row draws a chevron or a spinner.
        : Row(
            children: [
              Expanded(child: Text(field.label)),
              Expanded(
                child: Row(
                  children: [
                    Flexible(child: Text(shown)),
                    if (trailing != null)
                      Padding(
                        padding: const EdgeInsets.only(left: AppSpacing.m),
                        child: trailing,
                      ),
                  ],
                ),
              ),
            ],
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: canPick && !form._busy
              ? () => _pick(context, choices, current)
              : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.m),
            child: row,
          ),
        ),
        if (failed)
          Row(
            children: [
              Expanded(
                child: Text(
                  'Could not read the choices from TrueNAS.',
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: dim),
                ),
              ),
              TextButton(
                onPressed: form._busy ? null : () => form._retryChoices(field),
                child: const Text('Retry'),
              ),
            ],
          ),
      ],
    );
  }

  Future<void> _pick(
    BuildContext context,
    List<TrueNasChoice> choices,
    Object? current,
  ) async {
    final TrueNasChoice? picked;
    if (choices.length <= _menuLimit) {
      picked = await _showMenu(context, choices, current);
    } else {
      picked = await _showSearchable(context, choices, current);
    }
    if (picked == null || !context.mounted) return;
    form._setChoice(field.key, picked.value);
  }

  Future<TrueNasChoice?> _showMenu(
    BuildContext context,
    List<TrueNasChoice> choices,
    Object? current,
  ) {
    final box = context.findRenderObject()! as RenderBox;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final rect = box.localToGlobal(Offset.zero, ancestor: overlay) & box.size;
    return showMenu<TrueNasChoice>(
      context: context,
      position: RelativeRect.fromRect(rect, Offset.zero & overlay.size),
      items: [
        for (final choice in choices)
          PopupMenuItem(
            value: choice,
            child: _ChoiceLabel(
              label: choice.label,
              current: sameSetting(choice.value, current),
            ),
          ),
      ],
    );
  }

  Future<TrueNasChoice?> _showSearchable(
    BuildContext context,
    List<TrueNasChoice> choices,
    Object? current,
  ) {
    return AppBottomSheet.showScrollable<TrueNasChoice>(
      context: context,
      title: field.label,
      accent: ServiceKey.truenas.accent,
      showClose: true,
      initialSize: 0.8,
      builder: (sheetContext, controller) => _SearchableChoices(
        choices: choices,
        controller: controller,
        current: current,
      ),
    );
  }
}

/// A picker row's label, with a check after the value the field holds now.
class _ChoiceLabel extends StatelessWidget {
  const _ChoiceLabel({required this.label, required this.current});

  final String label;
  final bool current;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label),
        if (current) ...[
          const SizedBox(width: AppSpacing.m),
          Icon(
            Symbols.check_rounded,
            size: DesignTokens.sizeIcon,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ],
      ],
    );
  }
}

class _SearchableChoices extends StatefulWidget {
  const _SearchableChoices({
    required this.choices,
    required this.controller,
    this.current,
  });

  final List<TrueNasChoice> choices;
  final ScrollController controller;

  /// The value the field holds now, marked with a check in the list.
  final Object? current;

  @override
  State<_SearchableChoices> createState() => _SearchableChoicesState();
}

class _SearchableChoicesState extends State<_SearchableChoices> {
  var _query = '';

  @override
  Widget build(BuildContext context) {
    final needle = _query.trim().toLowerCase();
    final matches = [
      for (final choice in widget.choices)
        if (needle.isEmpty || choice.label.toLowerCase().contains(needle))
          choice,
    ];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(AppSpacing.gutter),
          child: TextField(
            onChanged: (value) => setState(() => _query = value),
            decoration: const InputDecoration(
              prefixIcon: Icon(Symbols.search_rounded),
            ),
          ),
        ),
        Expanded(
          child: ListView.builder(
            controller: widget.controller,
            itemCount: matches.length,
            itemBuilder: (context, index) {
              final choice = matches[index];
              final isCurrent = sameSetting(choice.value, widget.current);
              return Semantics(
                selected: isCurrent,
                child: ListTile(
                  title: Text(choice.label),
                  trailing: isCurrent
                      ? Icon(
                          Symbols.check_rounded,
                          size: DesignTokens.sizeIcon,
                          color: Theme.of(context).colorScheme.onSurface,
                        )
                      : null,
                  onTap: () => Navigator.of(context).pop(choice),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _ReadOnlyRow extends StatelessWidget {
  const _ReadOnlyRow({required this.field, required this.form});

  final TrueNasReadOnlyField field;
  final _TrueNasSettingsFormState form;

  @override
  Widget build(BuildContext context) {
    final value = settingText(field.valueIn(form._held)) ?? 'Not set';
    // No padding: the icon and text sit on the row's own left edge like every
    // other row's label. The 44pt target stays as the button's minimum size.
    final link = TextButton.icon(
      style: TextButton.styleFrom(
        padding: EdgeInsets.zero,
        minimumSize: const Size(44, 44),
        visualDensity: VisualDensity.standard,
        alignment: Alignment.centerLeft,
      ),
      onPressed: () => openTrueNasWebUi(context, form.ref, field.webPath),
      icon: const Icon(
        Symbols.open_in_new_rounded,
        size: DesignTokens.sizeIconS,
      ),
      label: const Text('Change in TrueNAS'),
    );
    if (_largeText(context)) {
      // Stacked: the label and the value whole, the link under them.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [Text(field.label), Text(value), link],
      );
    }
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [Text(field.label), Text(value)],
          ),
        ),
        link,
      ],
    );
  }
}

/// The review sheet's body: one row per changed field (the old value struck
/// through in the dim ink, then the new one), the consequences of the changed
/// fields under them, and the two actions full width, `Keep editing` under the
/// primary one. The title is the sheet's own (`Apply 2 changes?`). Drawn as is
/// by the catalog, inside the app's sheet frame.
class TrueNasChangeReviewSheet extends StatelessWidget {
  const TrueNasChangeReviewSheet({
    super.key,
    required this.changes,
    required this.choices,
    required this.onApply,
    required this.onKeep,
    this.warning,
  });

  final List<TrueNasSettingChange> changes;
  final Map<String, List<TrueNasChoice>> choices;
  final VoidCallback onApply;
  final VoidCallback onKeep;

  /// The form's warning, one sentence under the consequences, with the amber
  /// warning icon. Null when the form has none.
  final String? warning;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dim = CupolaThemeColors.of(context).dimText;
    final count = _countLabel(changes.length, 'change', 'changes');
    final consequences = settingConsequences(changes);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final change in changes) ...[
          Text(change.field.label, style: theme.textTheme.titleSmall),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.m,
            children: [
              Text(
                settingDisplay(
                  change.field,
                  change.before,
                  choices: choices[change.field.key] ?? const [],
                ),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: dim,
                  decoration: TextDecoration.lineThrough,
                  decorationColor: dim,
                ),
              ),
              Icon(
                Symbols.arrow_forward_rounded,
                size: DesignTokens.sizeIconXs,
                color: dim,
              ),
              Text(
                settingDisplay(
                  change.field,
                  change.after,
                  choices: choices[change.field.key] ?? const [],
                ),
                style: theme.textTheme.bodyMedium,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.l),
        ],
        for (final sentence in consequences)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xs),
            child: Text(sentence, style: theme.textTheme.bodySmall),
          ),
        if (warning case final sentence?)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xs),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // The icon is a picture of the tone; the sentence is the text.
                ExcludeSemantics(
                  child: Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.x2s),
                    child: Icon(
                      Symbols.warning_amber_rounded,
                      size: DesignTokens.sizeIconS,
                      color: statusToneColor(
                        Theme.of(context).colorScheme,
                        StatusTone.warning,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.m),
                Expanded(
                  child: Text(sentence, style: theme.textTheme.bodySmall),
                ),
              ],
            ),
          ),
        const SizedBox(height: AppSpacing.gutter),
        SizedBox(
          width: double.infinity,
          child: FilledButton(onPressed: onApply, child: Text('Apply $count')),
        ),
        const SizedBox(height: AppSpacing.m),
        SizedBox(
          width: double.infinity,
          child: TextButton(
            onPressed: onKeep,
            child: const Text('Keep editing'),
          ),
        ),
      ],
    );
  }
}
