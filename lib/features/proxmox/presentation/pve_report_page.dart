import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/providers/provider_retry.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/proxmox/domain/pve_collection.dart';
import 'package:cupola/features/proxmox/domain/pve_form.dart';
import 'package:cupola/features/proxmox/presentation/pve_collection_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_gate.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/proxmox/presentation/pve_runner.dart';
import 'package:cupola/features/proxmox/presentation/pve_task_page.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';

/// Something Proxmox takes its time to work out, read with the time it needs.
final _slowReadProvider = FutureProvider.autoDispose
    .family<Object?, (String, Duration)>(
      (ref, query) =>
          ref.watch(pveClientProvider).read(query.$1, receiveTimeout: query.$2),
      retry: noProviderRetry,
    );

/// What Proxmox says and nobody edits: facts, or lines.
class PveReportPage extends ConsumerWidget {
  const PveReportPage({
    super.key,
    required this.report,
    this.scope = const {},
    this.summary,
  });

  final PveReport report;
  final PveScope scope;
  final String? summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (report.isLog) {
      return PveLogPage(report: report, scope: scope, summary: summary);
    }
    final path = pvePath(report.path, scope) ?? report.path;
    final provider = report.wait == null
        ? pveReadProvider(
            PveQuery(path, {
              for (final MapEntry(:key, :value) in report.query.entries)
                key: pveWords(value, scope),
            }),
          )
        : _slowReadProvider((path, report.wait!));
    final read = ref.watch(provider);
    final lines = !read.hasValue || report.lines == null
        ? null
        : [
            for (final line in report.lines!(read.value))
              if (line.isNotEmpty || report.lines!(read.value).length > 1) line,
          ];
    final facts = !read.hasValue || report.lines != null
        ? null
        : report.facts?.call(read.value) ?? _everything(read.value);

    return PvePushedPage(
      title: report.title,
      summary: summary == null ? null : Text(summary!),
      onRefresh: () async => ref.invalidate(provider),
      actions: [
        if (lines != null && lines.isNotEmpty)
          IconButton(
            tooltip: 'Copy ${report.title.toLowerCase()}',
            icon: const Icon(Symbols.content_copy_rounded),
            onPressed: () => copyForPve(context, lines.join('\n')),
          ),
      ],
      children: (context) => [
        if (report.about case final about?)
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
            consequence: 'there is nothing to show here',
            onRetry: () => ref.invalidate(provider),
          )
        else if (!read.hasValue)
          const ListRowsShimmer(count: 4)
        else if (lines != null)
          lines.isEmpty
              ? PveQuiet(report.empty ?? 'Nothing here.')
              : PveCard(
                  padded: true,
                  children: [PveMachineText(lines.join('\n'))],
                )
        else
          PveCard(
            children: [
              if (facts!.isEmpty) PveQuiet(report.empty ?? 'Nothing here.'),
              for (final (label, value) in facts) PveFact(label, value),
            ],
          ),
      ],
    );
  }

  List<(String, String?)> _everything(Object? body) => [
    for (final entry in (mapOrNull(body) ?? const {}).entries)
      if (entry.value is! List && entry.value is! Map)
        (pveKeyWords(entry.key), stringOrNull(entry.value)),
  ];
}

/// How many lines of a log are read at a time.
const _logPage = 300;

typedef _LogPart = ({List<String> lines, int start, int total});

/// The end of a log first, and what came before it on request.
class _LogReader extends AsyncNotifier<_LogPart> {
  _LogReader(this.path);

  final String path;

  @override
  Future<_LogPart> build() async {
    ref.watch(pveClientProvider);
    // The first read is for how long it is.
    final head = await _read(0, 1);
    final start = head.total > _logPage ? head.total - _logPage : 0;
    return head.total <= 1 ? head : await _read(start, _logPage);
  }

  Future<_LogPart> _read(int start, int limit) async {
    final page = await ref
        .read(pveClientProvider)
        .page(path, start: start, limit: limit);
    final lines = [for (final row in page.rows) '${row['t'] ?? ''}'];
    final empty = lines.length == 1 && lines.single == 'no content';
    return (
      lines: empty ? const <String>[] : lines,
      start: start,
      total: empty ? 0 : page.total ?? lines.length,
    );
  }

  Future<void> earlier() async {
    final now = state.value;
    if (now == null || now.start == 0) return;
    final from = now.start > _logPage ? now.start - _logPage : 0;
    final more = await _read(from, now.start - from);
    if (!ref.mounted) return;
    state = AsyncData((
      lines: [...more.lines, ...now.lines],
      start: from,
      total: now.total,
    ));
  }
}

final _logProvider = AsyncNotifierProvider.autoDispose
    .family<_LogReader, _LogPart, String>(
      _LogReader.new,
      retry: noProviderRetry,
    );

/// A log Proxmox gives by pages.
class PveLogPage extends ConsumerStatefulWidget {
  const PveLogPage({
    super.key,
    required this.report,
    required this.scope,
    this.summary,
  });

  final PveReport report;
  final PveScope scope;
  final String? summary;

  @override
  ConsumerState<PveLogPage> createState() => _PveLogPageState();
}

class _PveLogPageState extends ConsumerState<PveLogPage> {
  var _reading = false;

  @override
  Widget build(BuildContext context) {
    final path =
        pvePath(widget.report.path, widget.scope) ?? widget.report.path;
    final provider = _logProvider(path);
    final log = ref.watch(provider);
    final part = log.value;
    final theme = Theme.of(context);
    final style = theme.textTheme.labelSmall!.mono.weight(FontWeight.w400);
    final flagged = statusToneColor(theme.colorScheme, StatusTone.warning);
    return PvePushedPage(
      title: widget.report.title,
      summary: widget.summary == null ? null : Text(widget.summary!),
      onRefresh: () async => ref.invalidate(provider),
      actions: [
        if (part != null && part.lines.isNotEmpty)
          IconButton(
            tooltip: 'Copy log',
            icon: const Icon(Symbols.content_copy_rounded),
            onPressed: () =>
                copyForPve(context, part.lines.join('\n'), said: 'Log copied'),
          ),
        IconButton(
          tooltip: 'Read the log again',
          icon: const Icon(Symbols.refresh_rounded),
          onPressed: log.isLoading ? null : () => ref.invalidate(provider),
        ),
      ],
      children: (context) => [
        if (log.hasError)
          PveFailure(
            error: log.error,
            consequence: 'the log is not shown',
            onRetry: () => ref.invalidate(provider),
          )
        else if (part == null)
          const ListRowsShimmer(count: 6)
        else if (part.lines.isEmpty)
          PveQuiet(widget.report.empty ?? 'Nothing here.')
        else ...[
          if (part.start > 0)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: _reading
                    ? null
                    : () async {
                        setState(() => _reading = true);
                        try {
                          await ref.read(provider.notifier).earlier();
                        } on Exception catch (error) {
                          if (context.mounted) {
                            SnackBarHelper.error(
                              context,
                              'Could not read the earlier lines',
                              detail: error,
                            );
                          }
                        } finally {
                          if (mounted) setState(() => _reading = false);
                        }
                      },
                child: Text(_reading ? 'Reading…' : 'Show earlier lines'),
              ),
            ),
          SelectionArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final line in part.lines)
                  Text(
                    line,
                    style: pveLineIsFault(line)
                        ? style.copyWith(color: flagged)
                        : style,
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
