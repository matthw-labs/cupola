import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/proxmox/domain/pve_collection.dart';
import 'package:cupola/features/proxmox/domain/pve_form.dart';
import 'package:cupola/features/proxmox/presentation/pages/pve_pages.dart';
import 'package:cupola/features/proxmox/presentation/pve_collection_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_form_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_gate.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/proxmox/presentation/pve_report_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_runner.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';

/// Opens [entry] on what [scope] names. [name] is that thing's own name: the
/// line under the page's title, and what a question asks about.
Future<void> openPveEntry(
  BuildContext context,
  WidgetRef ref,
  PveEntry entry, {
  PveScope scope = const {},
  String? name,
}) async {
  switch (entry) {
    case final PveCommand command:
      await runPveCommand(
        context,
        ref,
        command,
        scope: scope,
        name: name ?? command.label,
      );
    case final PveCollection list:
      await pushPvePage<void>(
        context,
        (_) => PveCollectionPage(list: list, scope: scope, summary: name),
      );
    case final PveSettings settings:
      await pushPvePage<void>(
        context,
        (_) => PveSettingsPage(settings: settings, scope: scope, summary: name),
      );
    case final PveReport report:
      await pushPvePage<void>(
        context,
        (_) => PveReportPage(report: report, scope: scope, summary: name),
      );
    case PvePageEntry(:final page):
      await pushPvePage<void>(
        context,
        (_) => pvePageOf(page, scope: scope, summary: name),
      );
  }
}

/// The areas of a page: a heading each, and a card of lines that open what they
/// name.
class PveAreas extends ConsumerWidget {
  const PveAreas({
    super.key,
    required this.areas,
    this.scope = const {},
    this.name,
  });

  final List<PveArea> areas;
  final PveScope scope;
  final String? name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = ref.watch(pveVersionProvider).value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final area in areas)
          if (version == null || version.atLeast(area.from)) ...[
            // An area without a name goes on from the one before it.
            if (area.title.isEmpty)
              const SizedBox(height: AppSpacing.m)
            else
              PveHeading(area.title, note: area.about),
            PveCard(
              children: [
                for (final entry in area.entriesFor(version?.major))
                  PveEntryLine(entry: entry, scope: scope, name: name),
              ],
            ),
          ],
      ],
    );
  }
}

/// Every area as one line that opens its page. A datacenter has fifty things to
/// set: laid out on one page, none of them would be found.
class PveAreaLines extends ConsumerWidget {
  const PveAreaLines({
    super.key,
    required this.areas,
    this.scope = const {},
    this.name,
  });

  final List<PveArea> areas;
  final PveScope scope;
  final String? name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = ref.watch(pveVersionProvider).value;
    return PveCard(
      children: [
        for (final area in areas)
          if (version == null || version.atLeast(area.from))
            PveLine(
              title: area.title,
              detail: area.about,
              onTap: () => pushPvePage<void>(
                context,
                (_) => PvePushedPage(
                  title: area.title,
                  summary: name == null ? null : Text(name!),
                  children: (context) => [
                    PveAreas(
                      // The page has said the name already.
                      areas: [PveArea('', area.entries)],
                      scope: scope,
                      name: name,
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}

/// One entry as a line. A command says so by asking before it acts, and is
/// dimmed while something holds it back; the others open a page.
class PveEntryLine extends ConsumerWidget {
  const PveEntryLine({
    super.key,
    required this.entry,
    this.scope = const {},
    this.name,
    this.detail,
  });

  final PveEntry entry;
  final PveScope scope;
  final String? name;
  final String? detail;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PveLine(
    title: entry.title,
    detail: detail ?? _about,
    held: switch (entry) {
      final PveCommand command =>
        pveHoldForCommand(ref.watch(pveAccessProvider), command, scope) != null,
      _ => false,
    },
    onTap: () => openPveEntry(context, ref, entry, scope: scope, name: name),
  );

  /// A list's own sentence is on its page: here it would be a wall of them.
  String? get _about => switch (entry) {
    PvePageEntry(:final about) => about,
    _ => null,
  };
}

/// A set of settings: what they hold, and the form that changes them.
class PveSettingsPage extends ConsumerWidget {
  const PveSettingsPage({
    super.key,
    required this.settings,
    this.scope = const {},
    this.summary,
    this.below,
  });

  final PveSettings settings;
  final PveScope scope;
  final String? summary;

  /// What goes under the settings.
  final List<Widget> Function(BuildContext context, PveRow row)? below;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = PveQuery(pvePath(settings.path, scope) ?? settings.path);
    final read = ref.watch(pveReadProvider(query));
    final row = read.hasValue ? settings.read(read.value) : null;
    final save = settings.save ?? settings.path;
    return PvePushedPage(
      title: settings.title,
      summary: summary == null ? null : Text(summary!),
      onRefresh: () async => ref.invalidate(pveReadProvider(query)),
      children: (context) => [
        if (settings.about case final about?)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.l),
            child: Text(
              about,
              style: Theme.of(context).textTheme.bodyMedium!.copyWith(
                color: CupolaThemeColors.of(context).dimText,
              ),
            ),
          ),
        if (read.hasError)
          PveFailure(
            error: read.error,
            consequence: row == null
                ? 'the settings are not shown'
                : 'these are from the last read',
            onRetry: () => ref.invalidate(pveReadProvider(query)),
          ),
        if (row == null && !read.hasError)
          const ListRowsShimmer(count: 4)
        else if (row != null) ...[
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: PveActionButton(
              label: 'Edit',
              hold: pveHoldFor(
                ref.watch(pveAccessProvider),
                verb: settings.verb,
                path: save,
                need: settings.need,
                scope: scope,
              ),
              onPressed: () => pushPvePage<bool>(
                context,
                (_) => PveFormPage(
                  title: settings.title,
                  summary: summary,
                  form: settings.form,
                  path: save,
                  verb: settings.verb,
                  mode: PveFormMode.edit,
                  row: row,
                  scope: scope,
                  submit: 'Save',
                  follow: settings.follow,
                  done: '${settings.title} saved',
                  after: settings.after,
                  reread: () async => settings.read(
                    await ref.read(pveClientProvider).read(query.path),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.l),
          ...pveFactGroups(settings.form, row),
          ...?below?.call(context, row),
        ],
      ],
    );
  }
}

/// The settings that are set, by the sections of their form, and a sentence for
/// how many are as Proxmox has them.
List<Widget> pveFactGroups(PveForm form, PveRow row) {
  final facts = pveFormFacts(form, row);
  return [
    PveCard(
      children: [
        if (facts.isEmpty) const PveQuiet('Everything is as Proxmox sets it.'),
        for (final (label, value) in facts) PveFact(label, value),
      ],
    ),
  ];
}
