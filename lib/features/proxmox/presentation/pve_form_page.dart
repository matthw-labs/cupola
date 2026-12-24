import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/network/write_outcome.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/utils/service_action.dart';
import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/utils/string_utils.dart';
import 'package:cupola/core/widgets/page_title.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/proxmox/data/pve_client.dart';
import 'package:cupola/features/proxmox/data/pve_failures.dart';
import 'package:cupola/features/proxmox/domain/pve_collection.dart';
import 'package:cupola/features/proxmox/domain/pve_form.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/proxmox/presentation/pve_runner.dart';
import 'package:cupola/features/proxmox/presentation/pve_task_page.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_choice_sheet.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// What a form is for, which is how it sends and what its button says.
enum PveFormMode {
  /// A thing that is not there yet: everything filled in goes.
  create,

  /// Settings Proxmox holds: only what changed goes, after a review.
  edit,

  /// The parameters of a command.
  command,
}

/// Any of Proxmox's forms, drawn from its declaration.
///
/// Nothing goes before its last button. An edit is reviewed change by change
/// first, then read back: a setting Proxmox kept as it was stays on the page
/// with what it holds now under it. A refusal keeps what was typed and puts
/// each sentence under the field it is about.
class PveFormPage extends ConsumerStatefulWidget {
  const PveFormPage({
    super.key,
    required this.title,
    required this.form,
    required this.path,
    required this.mode,
    required this.submit,
    this.summary,
    this.verb = 'POST',
    this.row = const {},
    this.scope = const {},
    this.fixed = const {},
    this.follow = PveFollow.none,
    this.care = PveCare.none,
    this.careName,
    this.warning,
    this.doing,
    this.done,
    this.after,
    this.reread,
    this.initial = const {},
    this.initialRefusal,
  });

  final String title;
  final String? summary;
  final PveForm form;

  /// Where it is sent, with the names of the page and of the form in braces.
  final String path;
  final String verb;
  final PveFormMode mode;

  /// The words of the last button.
  final String submit;

  /// What Proxmox holds, for an edit; what a command starts from.
  final PveRow row;
  final PveScope scope;

  /// What is always sent beside the fields.
  final Map<String, Object?> fixed;
  final PveFollow follow;
  final PveCare care;

  /// The name to type, for a form that ends in [PveCare.typed].
  final String? careName;

  /// The consequence, said before it goes.
  final String? warning;
  final String? doing;

  /// What is said once it is done.
  final String? done;

  /// What has to happen for a save to count, when saving is not the end.
  final String? after;

  /// Reads the settings back after a save.
  final Future<PveRow> Function()? reread;

  /// Values the form opens with over the held ones: the catalog's states.
  final PveValues initial;
  final PveRefused? initialRefusal;

  @override
  ConsumerState<PveFormPage> createState() => PveFormPageState();
}

class PveFormPageState extends ConsumerState<PveFormPage> {
  late PveRow _row = widget.row;
  late PveValues _held;
  late PveValues _values;
  late String? _type;
  final _text = <String, TextEditingController>{};
  final _touched = <String>{};
  final _open = <PveSection>{};
  Map<String, String> _refusal = const {};
  List<String> _refused = const [];
  Map<String, String?> _kept = const {};
  var _busy = false;
  var _tried = false;

  PveForm get form => widget.form;
  bool get _creating => widget.mode != PveFormMode.edit;
  bool get busy => _busy;
  PveValues get values => _values;

  /// What a source's path can name: the page's names, then the form's.
  Map<String, String?> get names => {
    ...widget.scope,
    for (final entry in _values.entries)
      if ((entry.value ?? '').isNotEmpty) entry.key: entry.value,
    form.typeKey: ?_type,
  };

  @override
  void initState() {
    super.initState();
    _adopt(widget.row, initial: true);
    if (widget.initialRefusal case final refusal?) _takeRefusal(refusal);
    if (_creating) unawaited(_propose());
  }

  /// What was asked already, by field and by where it was asked.
  final _asked = <String>{};

  Future<void> _propose() async {
    await _suggest();
    await _chooseTheOnly();
  }

  /// Chooses for a field that has to be chosen and has one answer: the node of
  /// a server that is one node, the storage of a node that has one. An answer
  /// can open the next question, so it goes round until nothing is new.
  Future<void> _chooseTheOnly() async {
    final client = ref.read(pveClientProvider);
    for (var found = true; found;) {
      found = false;
      for (final field in form.fields.whereType<PveChoice>()) {
        final source = field.source;
        if (source == null ||
            !field.required ||
            field.options.isNotEmpty ||
            !_shown(field) ||
            (_values[field.id] ?? '').isNotEmpty) {
          continue;
        }
        if (source.waitsFor.any((name) => (names[name] ?? '').isEmpty)) {
          continue;
        }
        final path = pvePath(source.path, names);
        final asked = source.filledFrom(names).parameters;
        if (!_asked.add('${field.id} $path $asked')) continue;
        final List<PveOption> options;
        try {
          options = await loadPveSource(client, source, names);
        } on Exception {
          // The field says it is empty, and choosing says why.
          continue;
        }
        if (!mounted) return;
        if (options.length != 1 || (_values[field.id] ?? '').isNotEmpty) {
          continue;
        }
        setState(() => _values = {..._values, field.id: options.single.value});
        found = true;
      }
    }
  }

  /// Fills in what Proxmox can propose, where nobody typed anything yet. A
  /// field it proposes nothing for is typed, as any other.
  Future<void> _suggest() async {
    for (final field in form.fields.whereType<PveNumber>()) {
      final path = field.suggest;
      if (path == null || (_values[field.id] ?? '').isNotEmpty) continue;
      final Object? answer;
      try {
        answer = await ref.read(pveClientProvider).read(path);
      } on Exception {
        continue;
      }
      final value = stringOrNull(answer);
      if (!mounted || value == null) return;
      if (_touched.contains(field.id)) continue;
      setState(() => _values = {..._values, field.id: value});
      _text[field.id]!.text = value;
    }
  }

  void _adopt(PveRow row, {bool initial = false}) {
    _row = row;
    _type = form.types.isEmpty
        ? null
        : '${row[form.typeKey] ?? ''}'.isNotEmpty
        ? '${row[form.typeKey]}'
        : form.types.length == 1
        ? form.types.single.value
        : _type0;
    _held = pveHeld(form, row);
    _values = {
      for (final field in form.fields)
        field.id: _held[field.id] ?? (_creating ? field.initial : null),
      if (initial) ...widget.initial,
    };
    for (final field in form.fields) {
      if (field is! PveText && field is! PveNumber) continue;
      final value = _values[field.id] ?? '';
      final controller = _text[field.id];
      if (controller == null) {
        _text[field.id] = TextEditingController(text: value);
      } else if (controller.text != value) {
        controller.text = value;
      }
    }
  }

  /// The type a new thing starts as: the first, which the form shows chosen.
  String? get _type0 => _creating ? form.types.first.value : null;

  @override
  void dispose() {
    for (final controller in _text.values) {
      controller.dispose();
    }
    super.dispose();
  }

  // ─── What the fields do ──────────────────────────────────────────────────

  void setValue(PveField field, String? value) {
    if (_busy) return;
    setState(() {
      _values = {..._values, field.id: value};
      _touched.add(field.id);
      _refusal = {..._refusal}..remove(field.id);
      _kept = {..._kept}..remove(field.id);
    });
    // What was chosen can leave one answer to what comes after it.
    if (_creating && field is PveChoice) unawaited(_chooseTheOnly());
  }

  void _setType(String value) {
    if (_busy) return;
    setState(() {
      _type = value;
      _refusal = const {};
      _refused = const [];
    });
  }

  bool _shown(PveField field) =>
      field.shownFor(_values, creating: _creating, type: _type);

  Map<String, String> get _problems => pveProblems(
    form: form,
    values: _values,
    creating: _creating,
    type: _type,
  );

  List<PveChange> get _changes =>
      pveChanges(form: form, held: _held, values: _values, type: _type);

  /// Whether leaving would lose something somebody typed.
  bool get _isDirty => _creating
      ? _touched.any((id) => (_values[id] ?? '').isNotEmpty)
      : _changes.isNotEmpty;

  // ─── Sending ─────────────────────────────────────────────────────────────

  Future<void> _submit() async {
    final problems = _problems;
    if (problems.isNotEmpty) {
      setState(() {
        _tried = true;
        // A problem behind a closed Advanced would be a button that does
        // nothing.
        _open.addAll(
          form.sections.where(
            (section) => section.fields.any(
              (field) => field.advanced && problems.containsKey(field.id),
            ),
          ),
        );
      });
      SnackBarHelper.info(
        context,
        problems.length == 1
            ? 'Check one field'
            : 'Check ${problems.length} fields',
      );
      return;
    }
    final changes = _creating ? const <PveChange>[] : _changes;
    if (!_creating) {
      final sure = await AppBottomSheet.show<bool>(
        context: context,
        title: 'Apply ${countLabel(changes.length, 'change')}?',
        accent: ServiceKey.proxmox.accent,
        showClose: true,
        builder: (sheetContext) => PveReviewSheet(
          changes: changes,
          warning: widget.warning ?? form.warning,
          onApply: () => Navigator.of(sheetContext).pop(true),
          onKeep: () => Navigator.of(sheetContext).pop(false),
        ),
      );
      if (sure != true || !mounted) return;
    } else if (!await _sure()) {
      return;
    }
    await _send(changes);
  }

  Future<bool> _sure() async {
    final warning = widget.warning ?? form.warning;
    if (widget.care == PveCare.none && warning == null) return true;
    if (widget.care == PveCare.typed) {
      final name = widget.careName ?? widget.submit;
      final sure = await showAppTypedConfirmDialog(
        context,
        title: '${widget.submit}?',
        message: '${warning ?? ''} Type $name to go on.'.trim(),
        phrase: name,
        confirmLabel: widget.submit,
      );
      return sure && mounted;
    }
    final answer = await showAppConfirmDialog(
      context: context,
      title: '${widget.submit}?',
      message: warning,
      confirmLabel: widget.submit,
    );
    return answer.confirmed && mounted;
  }

  Future<void> _send(List<PveChange> changes) async {
    final body = _creating
        ? pveCreateBody(form: form, values: _values, type: _type)
        : pveSaveBody(form: form, row: _row, values: _values, type: _type);
    final said = {
      ...names,
      for (final e in body.entries) e.key: '${e.value}',
      // What is edited stays where it is, whatever the form calls it now.
      if (!_creating) ...widget.scope,
    };
    final path = pvePath(widget.path, said);
    if (path == null) {
      throw StateError('${widget.title} is missing a name of ${widget.path}');
    }
    final whole = pveBodyFor(widget.path, {
      // The thing's own names first: a rename says the old one here.
      ...pveFilled(widget.fixed, {...said, ...widget.scope}),
      ...body,
    });

    setState(() {
      _busy = true;
      _refusal = const {};
      _refused = const [];
      _kept = const {};
    });
    final client = ref.read(pveClientProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final navigator = Navigator.of(context);
    final say = outcomeSayer(context);
    Object? answer;
    Object? failure;
    PveRow? now;
    var unsure = false;
    try {
      answer = await pveCarry(
        client,
        widget.follow,
        () => pveSend(client, widget.verb, path, whole),
        onTask: (task) => WidgetsBinding.instance.addPostFrameCallback(
          (_) => navigator.push(
            MaterialPageRoute<void>(builder: (_) => PveTaskPage(task: task)),
          ),
        ),
      );
    } catch (error) {
      failure = error;
      unsure = writeMayHaveLanded(error);
    }
    // Read back whatever came of it, so the page and the lists under it show
    // what Proxmox holds rather than what was asked.
    if (failure == null || unsure) {
      try {
        now = await widget.reread?.call();
      } on Object {
        now = null;
      }
      for (final provider in pveStale) {
        container.invalidate(provider);
      }
    }
    if (!mounted) {
      say(
        (at) => failure == null
            ? sayPveSaved(at, widget.done ?? 'Saved', widget.after)
            : SnackBarHelper.error(at, _failed, detail: failure),
      );
      return;
    }
    setState(() => _busy = false);

    if (failure != null && !unsure) {
      if (failure is PveRefused) {
        setState(() => _takeRefusal(failure! as PveRefused));
      } else {
        SnackBarHelper.error(context, _failed, detail: failure);
      }
      return;
    }
    if (unsure) {
      say(
        (at) => SnackBarHelper.info(
          at,
          'Proxmox did not confirm it. It may still have gone through, so '
          'check before you send it again.',
        ),
      );
      navigator.pop(true);
      return;
    }

    final kept = now == null
        ? const <String, String?>{}
        : pveKept(sent: changes, readBack: pveHeld(form, now));
    if (kept.isNotEmpty) {
      setState(() {
        _adopt(now!);
        _kept = kept;
      });
      say(
        (at) => SnackBarHelper.info(
          at,
          'Proxmox saved part of it. This is what it holds now.',
        ),
      );
      return;
    }
    if (pveGivesSecret(widget.verb, widget.path)) {
      final secret = pveSecretOf(answer);
      if (secret != null) await showPveSecret(context, secret);
      if (mounted) navigator.pop(true);
      return;
    }
    if (widget.follow != PveFollow.page) {
      say((at) => sayPveSaved(at, widget.done ?? 'Saved', widget.after));
    }
    navigator.pop(true);
  }

  String get _failed => switch (widget.mode) {
    PveFormMode.edit => 'Could not save',
    _ =>
      'Could not ${widget.submit[0].toLowerCase()}'
          '${widget.submit.substring(1)}',
  };

  /// Puts each sentence of a refusal under the first field that is about it,
  /// and the rest over the form.
  void _takeRefusal(PveRefused refusal) {
    final under = <String, String>{};
    final over = <String>[];
    for (final MapEntry(:key, :value) in refusal.fields.entries) {
      final field = form.fields
          .where((field) => field.key == key && _shown(field))
          .firstOrNull;
      if (field == null) {
        over.add('$key: $value');
      } else {
        under[field.id] = value;
      }
    }
    if (refusal.fields.isEmpty) {
      over.add(refusal.failureDetail);
    }
    _refusal = under;
    _refused = over;
    _open.addAll(
      form.sections.where(
        (section) => section.fields.any(
          (field) => field.advanced && under.containsKey(field.id),
        ),
      ),
    );
  }

  Future<void> _leave() async {
    if (_busy) return;
    if (!_isDirty) {
      Navigator.of(context).pop(false);
      return;
    }
    final changes = _changes.length;
    final what = _creating ? 'what you wrote' : countLabel(changes, 'change');
    final answer = await showAppConfirmDialog(
      context: context,
      title: 'Discard $what?',
      confirmLabel: 'Discard $what',
      cancelLabel: 'Keep editing',
    );
    if (answer.confirmed && mounted) Navigator.of(context).pop(false);
  }

  // ─── Drawing ─────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final problems = _problems;
    final changes = _creating ? 0 : _changes.length;
    final ready = !_busy && (_creating || changes > 0);
    return PopScope(
      canPop: !_isDirty && !_busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: AmbientScaffold(
        accent: ServiceKey.proxmox.accent,
        appBar: GlassAppBar.inPage(
          pageTitle: widget.title,
          actions: [
            TextButton(
              onPressed: _busy ? null : _leave,
              child: const Text('Cancel'),
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ListView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.gutter,
                    0,
                    AppSpacing.gutter,
                    AppSpacing.gutter,
                  ),
                  children: [
                    PageTitle.flush(
                      widget.title,
                      summary:
                          widget.summary == null ||
                              widget.summary == widget.title
                          ? null
                          : Text(widget.summary!),
                    ),
                    if (_refused.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.m),
                        child: NoticeLine(
                          tone: StatusTone.warning,
                          title: 'Proxmox refused it',
                          sentence: _refused.join('\n'),
                        ),
                      ),
                    if (form.types.length > 1) _typeCard(context),
                    for (final section in form.sections)
                      ..._section(context, section, problems),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.gutter,
                  AppSpacing.m,
                  AppSpacing.gutter,
                  AppSpacing.gutter,
                ),
                child: FilledButton(
                  onPressed: ready ? _submit : null,
                  child: _busy
                      ? PveBusyLabel('${widget.doing ?? _defaultDoing}…')
                      : Text(
                          _creating
                              ? widget.submit
                              : changes == 0
                              ? 'Review changes'
                              : 'Review ${countLabel(changes, 'change')}',
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String get _defaultDoing => switch (widget.mode) {
    PveFormMode.edit => 'Saving',
    PveFormMode.create => 'Creating',
    PveFormMode.command => 'Working',
  };

  Widget _typeCard(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.l),
    child: PveCard(
      children: [
        PveLine(
          title: 'Type',
          state:
              form.types
                  .where((type) => type.value == _type)
                  .firstOrNull
                  ?.label ??
              _type ??
              'Not set',
          trailing: widget.mode == PveFormMode.edit
              ? const SizedBox.shrink()
              : const Icon(
                  Symbols.unfold_more_rounded,
                  size: DesignTokens.sizeIconS,
                ),
          onTap: widget.mode == PveFormMode.edit || _busy
              ? null
              : () async {
                  final picked = await showPveChoices(
                    context,
                    title: 'Type',
                    load: () async => [
                      for (final type in form.types)
                        PveOption(type.value, type.label, type.detail),
                    ],
                    current: [?_type],
                  );
                  if (picked != null && picked.isNotEmpty) {
                    _setType(picked.first);
                  }
                },
        ),
      ],
    ),
  );

  List<Widget> _section(
    BuildContext context,
    PveSection section,
    Map<String, String> problems,
  ) {
    final shown = [
      for (final field in section.fields)
        if (_shown(field)) field,
    ];
    if (shown.isEmpty) return const [];
    final plain = [
      for (final field in shown)
        if (!field.advanced) field,
    ];
    final more = [
      for (final field in shown)
        if (field.advanced) field,
    ];
    // A handful with nothing plain above them is shown as it is; a wall of
    // them waits to be asked for.
    final folds = plain.isNotEmpty || more.length > 4;
    final open = _open.contains(section) || !folds;
    // What is set behind a closed Advanced is said on its row.
    final set = more
        .where(
          (field) =>
              field.settled(_values[field.id]) != field.settled(null) &&
              field.settled(_values[field.id]) != field.settled(field.initial),
        )
        .length;
    Widget row(PveField field) => PveFieldRow(
      key: ValueKey(field.id),
      field: field,
      form: this,
      controller: _text[field.id],
      // A field nobody touched yet is not wrong, only empty.
      problem: _tried || _touched.contains(field.id)
          ? problems[field.id]
          : null,
      refusal: _refusal[field.id],
      kept: _kept.containsKey(field.id)
          ? 'Proxmox kept ${field.shown(_kept[field.id])}'
          : null,
    );
    return [
      // One section called as the page is needs no second title.
      if (widget.form.sections.length > 1 ||
          section.title != widget.title ||
          section.note != null)
        PveHeading(section.title, note: section.note)
      else
        const SizedBox(height: AppSpacing.l),
      PveCard(
        children: [
          for (final field in plain) row(field),
          if (more.isNotEmpty && folds)
            PveLine(
              title: plain.isEmpty ? '${more.length} settings' : 'Advanced',
              detail: open || set == 0 ? null : '$set set',
              onTap: () => setState(
                () => open ? _open.remove(section) : _open.add(section),
              ),
              trailing: Icon(
                open
                    ? Symbols.expand_less_rounded
                    : Symbols.expand_more_rounded,
                size: DesignTokens.sizeIcon,
              ),
            ),
          if (open)
            for (final field in more) row(field),
        ],
      ),
    ];
  }
}

/// A spinner and what is being done, inside a button that waits.
class PveBusyLabel extends StatelessWidget {
  const PveBusyLabel(this.words, {super.key});

  final String words;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(
      context,
    ).colorScheme.onSurface.withValues(alpha: 0.38);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: DesignTokens.sizeIconXs,
          height: DesignTokens.sizeIconXs,
          child: CircularProgressIndicator(strokeWidth: 2, color: color),
        ),
        const SizedBox(width: AppSpacing.m),
        Flexible(child: Text(words)),
      ],
    );
  }
}

/// One field: its control, then one line under it at a time, the refusal
/// first, then what was kept, then what is wrong with it, then its help.
class PveFieldRow extends StatelessWidget {
  const PveFieldRow({
    super.key,
    required this.field,
    required this.form,
    this.controller,
    this.problem,
    this.refusal,
    this.kept,
  });

  final PveField field;
  final PveFormPageState form;
  final TextEditingController? controller;
  final String? problem;
  final String? refusal;
  final String? kept;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dim = CupolaThemeColors.of(context).dimText;
    final (note, color) = switch ((refusal, kept, problem, field.help)) {
      (final said?, _, _, _) => (
        said,
        statusToneColor(scheme, StatusTone.warning),
      ),
      (_, final said?, _, _) => (
        said,
        statusToneColor(scheme, StatusTone.info),
      ),
      (_, _, final said?, _) => (
        said,
        statusToneColor(scheme, StatusTone.warning),
      ),
      (_, _, _, final said?) => (said, dim),
      _ => (null, dim),
    };
    final control = switch (field) {
      final PveFlag flag => _FlagControl(flag: flag, form: form),
      final PveChoice choice => _ChoiceControl(choice: choice, form: form),
      final PveDay day => _DayControl(day: day, form: form),
      _ => _TextControl(field: field, form: form, controller: controller!),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        control,
        if (note != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.l,
              0,
              AppSpacing.l,
              AppSpacing.m,
            ),
            child: Semantics(
              liveRegion: refusal != null || problem != null,
              child: Text(
                note,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall!.copyWith(color: color),
              ),
            ),
          ),
      ],
    );
  }
}

class _FlagControl extends StatelessWidget {
  const _FlagControl({required this.flag, required this.form});

  final PveFlag flag;
  final PveFormPageState form;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.l),
    title: Text(flag.label),
    value: flag.isOn(form.values[flag.id]),
    onChanged: form.busy
        ? null
        : (on) => form.setValue(flag, flag.textFor(on: on)),
  );
}

class _TextControl extends StatefulWidget {
  const _TextControl({
    required this.field,
    required this.form,
    required this.controller,
  });

  final PveField field;
  final PveFormPageState form;
  final TextEditingController controller;

  @override
  State<_TextControl> createState() => _TextControlState();
}

class _TextControlState extends State<_TextControl> {
  var _hidden = true;

  @override
  Widget build(BuildContext context) {
    final field = widget.field;
    final text = field is PveText ? field : null;
    final number = field is PveNumber ? field : null;
    final kind = text?.kind ?? PveTextKind.plain;
    final secret = kind == PveTextKind.secret;
    final multiline = text?.multiline ?? false;
    final prose = kind == PveTextKind.notes;
    final editing = widget.form.widget.mode == PveFormMode.edit;
    final machine = kind == PveTextKind.block;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.l,
        AppSpacing.s,
        AppSpacing.l,
        AppSpacing.m,
      ),
      child: TextField(
        controller: widget.controller,
        enabled: !widget.form.busy,
        obscureText: secret && _hidden,
        minLines: multiline ? 2 : null,
        maxLines: multiline ? 10 : 1,
        style: machine ? Theme.of(context).textTheme.bodyMedium!.mono : null,
        keyboardType: number != null
            ? TextInputType.numberWithOptions(
                decimal: number.decimal,
                signed: number.isSigned,
              )
            : multiline
            ? TextInputType.multiline
            : switch (kind) {
                PveTextKind.address => TextInputType.url,
                PveTextKind.email => TextInputType.emailAddress,
                _ => TextInputType.text,
              },
        inputFormatters: number == null
            ? null
            : [
                // A phone set to a language that writes 1,5 has no point key.
                if (number.decimal)
                  TextInputFormatter.withFunction(
                    (_, typed) =>
                        typed.copyWith(text: typed.text.replaceAll(',', '.')),
                  ),
                FilteringTextInputFormatter.allow(
                  RegExp(
                    '[\\d${number.decimal ? '.' : ''}'
                    '${number.isSigned ? r'\-' : ''}]',
                  ),
                ),
              ],
        textCapitalization: prose
            ? TextCapitalization.sentences
            : TextCapitalization.none,
        // Names, addresses and keys: a correction would change what was meant.
        autocorrect: prose,
        enableSuggestions: prose,
        autofillHints: secret ? const [] : null,
        onChanged: (value) => widget.form.setValue(field, value),
        decoration: InputDecoration(
          labelText: field.label,
          hintText: secret && editing
              ? 'Unchanged'
              : text?.hint ?? number?.hint ?? text?.unsetWords,
          floatingLabelBehavior: FloatingLabelBehavior.always,
          suffixText: number?.unit,
          suffixIcon: secret
              ? IconButton(
                  tooltip: _hidden ? 'Show' : 'Hide',
                  icon: Icon(
                    _hidden
                        ? Symbols.visibility_rounded
                        : Symbols.visibility_off_rounded,
                  ),
                  onPressed: () => setState(() => _hidden = !_hidden),
                )
              : null,
        ),
      ),
    );
  }
}

class _DayControl extends StatelessWidget {
  const _DayControl({required this.day, required this.form});

  final PveDay day;
  final PveFormPageState form;

  @override
  Widget build(BuildContext context) {
    final value = form.values[day.id];
    final held = day.day(value);
    return PveLine(
      title: day.label,
      state: day.shown(value),
      onTap: form.busy ? null : () => _pick(context, held),
      trailing: held == null
          ? const Icon(
              Symbols.calendar_today_rounded,
              size: DesignTokens.sizeIconS,
            )
          : IconButton(
              tooltip: 'Never',
              icon: const Icon(Symbols.close_rounded),
              onPressed: form.busy ? null : () => form.setValue(day, '0'),
            ),
    );
  }

  Future<void> _pick(BuildContext context, DateTime? held) async {
    FocusScope.of(context).unfocus();
    final now = DateTime.now();
    final last = DateTime(now.year + 20, 12, 31);
    final inRange = held != null && held.isAfter(now) && held.isBefore(last);
    final picked = await showDatePicker(
      context: context,
      initialDate: inRange ? held : now.add(const Duration(days: 90)),
      firstDate: now,
      lastDate: last,
      helpText: day.label,
    );
    if (picked != null) form.setValue(day, day.textFor(picked));
  }
}

class _ChoiceControl extends ConsumerWidget {
  const _ChoiceControl({required this.choice, required this.form});

  final PveChoice choice;
  final PveFormPageState form;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = form.values[choice.id];
    return PveLine(
      title: choice.label,
      state: choice.shown(value),
      onTap: form.busy ? null : () => _pick(context, ref, value),
      trailing: const Icon(
        Symbols.unfold_more_rounded,
        size: DesignTokens.sizeIconS,
      ),
    );
  }

  Future<void> _pick(BuildContext context, WidgetRef ref, String? value) async {
    FocusScope.of(context).unfocus();
    final source = choice.source;
    if (source != null) {
      final missing = source.waitsFor
          .where((name) => (form.names[name] ?? '').isEmpty)
          .firstOrNull;
      if (missing != null) {
        final waits = form.form.fields
            .where((field) => field.id == missing)
            .firstOrNull
            ?.label;
        SnackBarHelper.info(
          context,
          waits == null
              ? 'There is nothing to choose from yet'
              : 'Choose ${waits.toLowerCase()} first',
        );
        return;
      }
    }
    final client = ref.read(pveClientProvider);
    final names = form.names;
    final picked = await showPveChoices(
      context,
      title: choice.label,
      load: () async => [
        ...choice.options,
        if (source != null) ...await loadPveSource(client, source, names),
      ],
      current: choice.multiple ? choice.split(value) : [?choice.settled(value)],
      multiple: choice.multiple,
      ordered: choice.ordered,
      open: choice.open,
      unset: choice.required
          ? null
          : choice.unset ?? (choice.fallback == null ? 'Not set' : null),
    );
    if (picked == null) return;
    form.setValue(
      choice,
      picked.isEmpty ? null : picked.join(choice.separator),
    );
  }
}

/// What a save is about to change, setting by setting, and what it does
/// besides.
class PveReviewSheet extends StatelessWidget {
  const PveReviewSheet({
    super.key,
    required this.changes,
    required this.onApply,
    required this.onKeep,
    this.warning,
  });

  final List<PveChange> changes;
  final String? warning;
  final VoidCallback onApply;
  final VoidCallback onKeep;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dim = CupolaThemeColors.of(context).dimText;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final change in changes)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.l),
            child: MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(change.field.label, style: theme.textTheme.titleSmall),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppSpacing.m,
                    children: [
                      Text(
                        _short(change.field.shown(change.before)),
                        style: theme.textTheme.bodyMedium!.copyWith(
                          color: dim,
                          decoration: TextDecoration.lineThrough,
                          decorationColor: dim,
                        ),
                      ),
                      Icon(
                        Symbols.arrow_forward_rounded,
                        size: DesignTokens.sizeIconXs,
                        color: dim,
                        semanticLabel: 'becomes',
                      ),
                      Text(
                        _short(change.field.shown(change.after)),
                        style: theme.textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        for (final sentence in pveConsequences(changes))
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.s),
            child: Text(sentence, style: theme.textTheme.bodySmall),
          ),
        if (warning case final warning?)
          NoticeLine(tone: StatusTone.warning, title: warning),
        const SizedBox(height: AppSpacing.l),
        FilledButton(
          onPressed: onApply,
          child: Text('Apply ${countLabel(changes.length, 'change')}'),
        ),
        const SizedBox(height: AppSpacing.m),
        TextButton(onPressed: onKeep, child: const Text('Keep editing')),
      ],
    );
  }

  /// A certificate or a file of hosts would push the buttons off the sheet.
  static String _short(String text) {
    final lines = text.split('\n');
    final first = lines.take(4).join('\n');
    final cut = first.length > 200 ? '${first.substring(0, 200)}…' : first;
    return lines.length > 4 ? '$cut\n… ${lines.length} lines' : cut;
  }
}

/// The options of a choice, read from the server.
Future<List<PveOption>> loadPveSource(
  PveClient client,
  PveSource source,
  Map<String, String?> names,
) async {
  final path = pvePath(source.path, names);
  if (path == null) return const [];
  final asked = source.filledFrom(names);
  final rows = <PveRow>[];
  if (source.volumes case final content?) {
    for (final storage in await client.rows(
      path,
      query: {'content': content, 'enabled': 1},
    )) {
      try {
        rows.addAll(
          await client.rows(
            '$path/${pveSegment('${storage['storage']}')}/content',
            query: {'content': content},
          ),
        );
      } on Exception {
        // One storage that is away does not hide what the others hold.
      }
    }
  } else {
    rows.addAll(pveRows(await client.read(path, query: asked.parameters)));
  }
  return pveOptionsOf(asked, rows);
}
