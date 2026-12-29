import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/proxmox/domain/pve_access.dart';
import 'package:cupola/features/proxmox/domain/pve_collection.dart';
import 'package:cupola/features/proxmox/domain/pve_form.dart';
import 'package:cupola/features/proxmox/presentation/pve_entries.dart';
import 'package:cupola/features/proxmox/presentation/pve_form_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_gate.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/proxmox/presentation/pve_runner.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';

/// Where a list is read, with the page's names filled in.
PveQuery pveQueryOf(PveCollection list, PveScope scope) =>
    PveQuery(pvePath(list.path, scope) ?? list.path, {
      for (final MapEntry(:key, :value) in list.query.entries)
        key: pveWords(value, scope),
    });

/// One of Proxmox's lists as a page: what it is for, its rows, and what can be
/// added to it.
class PveCollectionPage extends ConsumerWidget {
  const PveCollectionPage({
    super.key,
    required this.list,
    this.scope = const {},
    this.summary,
  });

  final PveCollection list;
  final PveScope scope;

  /// What the list is of, when it is inside something: `Group web`.
  final String? summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PvePushedPage(
    title: list.title,
    summary: summary == null ? null : Text(summary!),
    onRefresh: () async => ref.invalidate(pveReadProvider),
    actions: [
      if (list.pageCommands.isNotEmpty)
        PveCommandMenu(
          commands: list.pageCommands,
          scope: scope,
          name: summary ?? list.title,
        ),
    ],
    children: (context) => [
      if (list.about case final about?)
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.l),
          child: Text(
            about,
            style: Theme.of(context).textTheme.bodyMedium!.copyWith(
              color: CupolaThemeColors.of(context).dimText,
            ),
          ),
        ),
      PveCollectionRows(list: list, scope: scope),
    ],
  );
}

/// The rows of a list, with the button that adds one above them. Also what a
/// page draws for the lists inside the thing it is about.
class PveCollectionRows extends ConsumerWidget {
  const PveCollectionRows({
    super.key,
    required this.list,
    required this.scope,
    this.showCreate = true,
  });

  final PveCollection list;
  final PveScope scope;
  final bool showCreate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = pveQueryOf(list, scope);
    final read = ref.watch(pveReadProvider(query));
    void readAgain() => ref.invalidate(pveReadProvider(query));
    final rows = read.hasValue ? list.rowsOf(read.value) : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showCreate && list.canCreate && list.form != null)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.m),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: PveCreateButton(list: list, scope: scope),
            ),
          ),
        if (read.hasError)
          PveFailure(
            error: read.error,
            consequence: rows == null
                ? 'the ${list.many} are not shown'
                : 'these are from the last read',
            onRetry: readAgain,
          ),
        if (rows == null && !read.hasError)
          const ListRowsShimmer(count: 4)
        else if (rows != null)
          PveCard(
            children: [
              if (rows.isEmpty) PveQuiet(list.empty ?? 'No ${list.many}.'),
              for (final (index, row) in rows.indexed)
                PveLine(
                  key: ValueKey('${row[list.idKey]}-$index'),
                  title: list.name(row),
                  detail: _said(list.detail?.call(row)),
                  tone: list.tone?.call(row),
                  state: list.stateWord?.call(row),
                  onTap: () => pushPvePage<void>(
                    context,
                    (_) => PveRowPage(
                      list: list,
                      scope: scope,
                      row: row,
                      position: index,
                      count: rows.length,
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

String? _said(List<String?>? parts) {
  final said = [
    for (final part in parts ?? const <String?>[])
      if (part != null && part.trim().isNotEmpty) part.trim(),
  ];
  return said.isEmpty ? null : said.join(dotSeparator);
}

/// Opens the form that adds to a list, through both locks.
class PveCreateButton extends ConsumerWidget {
  const PveCreateButton({super.key, required this.list, required this.scope});

  final PveCollection list;
  final PveScope scope;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = list.create ?? list.path;
    final hold = pveHoldFor(
      ref.watch(pveAccessProvider),
      verb: list.createVerb,
      path: path,
      need: list.need,
      scope: scope,
    );
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(44, 44),
        visualDensity: VisualDensity.standard,
        foregroundColor: hold == null
            ? null
            : CupolaThemeColors.of(context).dimText,
      ),
      icon: const Icon(Symbols.add_rounded, size: DesignTokens.sizeIcon),
      label: Text('New ${list.noun}'),
      onPressed: () => ref.throughPveGate(
        context,
        hold,
        () => pushPvePage<bool>(
          context,
          (_) => PveFormPage(
            title: 'New ${list.noun}',
            form: list.form!,
            path: path,
            verb: list.createVerb,
            mode: PveFormMode.create,
            scope: scope,
            submit: 'Create ${list.noun}',
            follow: list.follow,
            done: '${_capital(list.noun)} created',
            after: list.after,
          ),
        ),
      ),
    );
  }
}

String _capital(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

/// One row of a list, opened: everything it says, what can be done to it, and
/// the lists inside it.
class PveRowPage extends ConsumerStatefulWidget {
  const PveRowPage({
    super.key,
    required this.list,
    required this.scope,
    required this.row,
    this.position = 0,
    this.count = 1,
  });

  final PveCollection list;
  final PveScope scope;

  /// The row as the list had it: what the page draws until its own read.
  final PveRow row;

  /// Its place in the list, for one whose order says something.
  final int position;
  final int count;

  @override
  ConsumerState<PveRowPage> createState() => _PveRowPageState();
}

class _PveRowPageState extends ConsumerState<PveRowPage> {
  late int _position = widget.position;

  PveCollection get list => widget.list;

  /// Where the row is read on its own, or null when the list says it all.
  PveQuery? _ownQuery(PveScope scope) {
    if (!list.readsItem || (!list.canEdit && list.facts == null)) return null;
    final path = pvePath(list.itemPath, scope);
    return path == null ? null : PveQuery(path);
  }

  @override
  Widget build(BuildContext context) {
    final position = _position;
    final scope = {
      ...list.scopeWith(widget.scope, widget.row),
      if (list.ordered) list.idKey: '$position',
    };
    final query = _ownQuery(scope);
    final own = query == null ? null : ref.watch(pveReadProvider(query));
    final fresh = own?.hasValue ?? false ? _rowIn(own!.value) : null;
    // The list is still read under this page: a command changes it there.
    final listed = ref.watch(
      pveReadProvider(pveQueryOf(list, widget.scope)).select(
        (read) => read.hasValue
            ? list
                  .rowsOf(read.value)
                  .where(
                    (row) => list.ordered
                        ? '${row[list.idKey]}' == '$position'
                        : list.isSame(row, widget.row),
                  )
                  .firstOrNull
            : widget.row,
      ),
    );
    // A setting that was cleared is one Proxmox no longer says: the row the
    // page was opened with would bring it back.
    final row = listed == null && fresh == null
        ? widget.row
        : {...?listed, ...?fresh};
    final gone = listed == null;
    final name = list.name(row);
    final access = ref.watch(pveAccessProvider);
    final editable =
        !gone && list.canEdit && (list.editForm ?? list.form) != null;
    final commands = gone
        ? const <PveCommand>[]
        : [
            for (final command in list.commands)
              if (command.isFor(row)) command,
          ];
    final facts = _facts(row);

    return PvePushedPage(
      title: name,
      fallbackTitle: name,
      summary: Text(
        [
          _capital(list.noun),
          ?_said(list.detail?.call(row)),
        ].join(dotSeparator),
      ),
      onRefresh: () async => ref.invalidate(pveReadProvider),
      children: (context) => [
        if (gone)
          const PveQuiet('It is not there any more.')
        else ...[
          if (list.stateWord?.call(row) case final word?)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.l),
              child: Text(
                word,
                style: Theme.of(context).textTheme.titleSmall!.copyWith(
                  color: statusToneColor(
                    Theme.of(context).colorScheme,
                    list.tone?.call(row) ?? StatusTone.neutral,
                  ),
                ),
              ),
            ),
          if (own != null && own.hasError)
            PveFailure(
              error: own.error,
              consequence: 'this is what the list said',
              onRetry: () => ref.invalidate(pveReadProvider(query!)),
            ),
          if (facts.isNotEmpty)
            PveCard(
              children: [
                for (final (label, value) in facts) PveFact(label, value),
              ],
            ),
          const SizedBox(height: AppSpacing.l),
          Wrap(
            spacing: AppSpacing.m,
            runSpacing: AppSpacing.m,
            children: [
              if (editable)
                _Action(
                  label: 'Edit ${list.noun}',
                  hold: pveHoldFor(
                    access,
                    verb: list.updateVerb,
                    path: list.itemPath,
                    need: list.need,
                    scope: scope,
                  ),
                  onPressed: () => _edit(row, scope, query),
                ),
              if (list.ordered && editable) ...[
                if (position > 0)
                  _Action(
                    label: 'Move up',
                    hold: _editHold(access, scope),
                    onPressed: () => _move(row, position - 1, position - 1),
                  ),
                if (position < widget.count - 1)
                  _Action(
                    label: 'Move down',
                    hold: _editHold(access, scope),
                    // Proxmox puts it before the place it is given.
                    onPressed: () => _move(row, position + 2, position + 1),
                  ),
              ],
              for (final command in commands)
                _Action(
                  label: command.label,
                  hold: pveHoldForCommand(access, command, scope),
                  onPressed: () => _run(command, row, scope, name),
                ),
              if (list.canDelete)
                _Action(
                  label: 'Delete ${list.noun}',
                  hold: pveHoldFor(
                    access,
                    verb: 'DELETE',
                    path: list.itemPath,
                    need: list.need,
                    scope: scope,
                  ),
                  onPressed: () => _run(_deletion(row), row, scope, name),
                ),
            ],
          ),
          if (list.log case final log?) ...[
            const SizedBox(height: AppSpacing.l),
            PveCard(
              children: [PveEntryLine(entry: log, scope: scope, name: name)],
            ),
          ],
          for (final child in list.children) ...[
            PveHeading(child.title, note: child.about),
            PveCollectionRows(list: child, scope: scope),
          ],
        ],
      ],
    );
  }

  PveHold? _editHold(PveAccess access, PveScope scope) => pveHoldFor(
    access,
    verb: list.updateVerb,
    path: list.itemPath,
    need: list.need,
    scope: scope,
  );

  PveRow? _rowIn(Object? body) {
    // A few of Proxmox's items answer with a list of one.
    final row = mapOrNull(body) ?? pveRows(body).firstOrNull;
    if (row == null) return null;
    return list.adapt?.call(row) ?? row;
  }

  /// What a write to a row named by its place says of the list it was read in.
  /// Proxmox then refuses when somebody changed the list since, instead of
  /// touching the row that has the place now.
  Map<String, Object?> _asRead(PveRow row) => {
    if (list.ordered) 'digest': ?stringOrNull(row['digest']),
  };

  PveCommand _deletion(PveRow row) => PveCommand(
    label: 'Delete ${list.noun}',
    verb: 'DELETE',
    path: list.itemPath,
    body: {...list.deleteBody, ..._asRead(row)},
    need: list.need,
    care: list.deleteCare,
    warning: list.deleteWarning ?? 'This cannot be taken back.',
    options: list.deleteOptions,
    follow: list.deleteFollow,
    doing: 'Deleting',
    done: list.after ?? '${_capital(list.noun)} deleted',
    leaves: true,
  );

  Future<void> _run(
    PveCommand command,
    PveRow row,
    PveScope scope,
    String name,
  ) async {
    final navigator = Navigator.of(context);
    final ran = await runPveCommand(
      context,
      ref,
      command,
      scope: scope,
      name: name,
      row: row,
    );
    if (ran && command.leaves && mounted) navigator.pop();
  }

  void _edit(PveRow row, PveScope scope, PveQuery? query) => pushPvePage<bool>(
    context,
    (_) => PveFormPage(
      title: 'Edit ${list.noun}',
      summary: list.name(row),
      form: list.editForm ?? list.form!,
      path: list.itemPath,
      verb: list.updateVerb,
      mode: PveFormMode.edit,
      row: row,
      scope: scope,
      submit: 'Save',
      follow: list.follow,
      done: '${_capital(list.noun)} saved',
      after: list.after,
      reread: query == null
          ? null
          : () async =>
                _rowIn(await ref.read(pveClientProvider).read(query.path)) ??
                const {},
    ),
  );

  Future<void> _move(PveRow row, int before, int lands) async {
    final scope = {
      ...list.scopeWith(widget.scope, widget.row),
      list.idKey: '$_position',
    };
    final ran = await runPveCommand(
      context,
      ref,
      PveCommand(
        label: 'Move ${list.noun}',
        verb: list.updateVerb,
        path: list.itemPath,
        body: {'moveto': before, ..._asRead(row)},
        need: list.need,
        done: '${_capital(list.noun)} moved',
      ),
      scope: scope,
      name: list.name(widget.row),
    );
    if (ran && mounted) setState(() => _position = lands);
  }

  /// What the row says: the collection's own facts, or the settings of its
  /// form that hold something, or every key of it.
  List<(String, String?)> _facts(PveRow row) {
    if (list.facts case final facts?) return facts(row);
    final form = list.editForm ?? list.form;
    if (form == null) {
      return [
        for (final entry in row.entries)
          if (entry.value is! List && entry.value is! Map)
            if (stringOrNull(entry.value) case final value?)
              (pveKeyWords(entry.key), value),
      ];
    }
    return pveFormFacts(form, row);
  }
}

/// The settings of [form] that [row] holds, as their labels and words.
List<(String, String?)> pveFormFacts(PveForm form, PveRow row) {
  final type = form.types.isEmpty ? null : stringOrNull(row[form.typeKey]);
  final held = pveHeld(form, row);
  return [
    if (type != null)
      (
        'Type',
        form.types.where((one) => one.value == type).firstOrNull?.label ?? type,
      ),
    for (final field in form.fields)
      if (!field.isLocal &&
          (field.types.isEmpty || field.types.contains(type)) &&
          (field.when?.holds(held) ?? true) &&
          (held[field.id] ?? '').isNotEmpty)
        (field.label, field.shown(held[field.id])),
  ];
}

/// `max_relocate` as `Max relocate`: a key nobody gave a name.
String pveKeyWords(String key) =>
    _capital(key.replaceAll(RegExp('[-_]+'), ' ').trim());

class _Action extends ConsumerWidget {
  const _Action({required this.label, required this.onPressed, this.hold});

  final String label;
  final PveHold? hold;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      PveActionButton(label: label, hold: hold, onPressed: onPressed);
}

/// A button through both locks: dimmed when something holds it back, and a tap
/// then says what.
class PveActionButton extends ConsumerWidget {
  const PveActionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.hold,
    this.icon,
    this.waiting = false,
  });

  final String label;
  final IconData? icon;
  final PveHold? hold;
  final bool waiting;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = OutlinedButton.styleFrom(
      minimumSize: const Size(44, 44),
      visualDensity: VisualDensity.standard,
      foregroundColor: hold == null
          ? null
          : CupolaThemeColors.of(context).dimText,
    );
    final words = Text(
      label,
      semanticsLabel: hold == null ? null : '$label, not allowed yet',
    );
    final tap = waiting
        ? null
        : () => ref.throughPveGate(context, hold, onPressed);
    return icon == null
        ? OutlinedButton(style: style, onPressed: tap, child: words)
        : OutlinedButton.icon(
            style: style,
            onPressed: tap,
            icon: Icon(icon, size: DesignTokens.sizeIcon),
            label: words,
          );
  }
}
