import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/utils/string_utils.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/proxmox/domain/pve_access.dart';
import 'package:cupola/features/proxmox/domain/pve_collection.dart';
import 'package:cupola/features/proxmox/domain/pve_form.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_node_specs.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_sources.dart';
import 'package:cupola/features/proxmox/presentation/console/pve_console.dart';
import 'package:cupola/features/proxmox/presentation/pve_collection_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_entries.dart';
import 'package:cupola/features/proxmox/presentation/pve_gate.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/proxmox/presentation/pve_runner.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_read.dart';

/// The packages a node could install, their notes, and the way to install them.
///
/// Installing happens in the node's own upgrade shell, as on Proxmox's page:
/// it asks questions, and a kernel wants a reboot.
class PveUpdatesPage extends ConsumerWidget {
  const PveUpdatesPage({super.key, required this.node});

  final String node;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = {'node': node};
    return PvePushedPage(
      title: 'Updates',
      summary: Text(node),
      onRefresh: () async => ref.invalidate(pveReadProvider),
      children: (context) => [
        PveCard(
          children: [
            PveEntryLine(entry: pveRefreshUpdates, scope: scope, name: node),
            PveUpgradeLine(node: node),
          ],
        ),
        PveRead(
          query: PveQuery('/nodes/$node/apt/update'),
          consequence: 'the updates are not shown',
          builder: (context, body) {
            final rows = pveRows(body);
            return [
              PveHeading(
                rows.isEmpty ? 'Up to date' : countLabel(rows.length, 'update'),
                note: rows.isEmpty ? 'As far as the last check goes.' : null,
              ),
              if (rows.isNotEmpty)
                PveCard(
                  children: [
                    for (final row in rows)
                      PveLine(
                        title: stringOrNull(row['Package']) ?? '',
                        detail: [
                          if (stringOrNull(row['OldVersion']) case final old?
                              when old.isNotEmpty)
                            '$old → ${row['Version']}'
                          else
                            'New: ${row['Version']}',
                          ?stringOrNull(row['Origin']),
                        ].join(dotSeparator),
                        onTap: () => pushPvePage<void>(
                          context,
                          (_) => _PackagePage(node: node, row: row),
                        ),
                      ),
                  ],
                ),
            ];
          },
        ),
      ],
    );
  }
}

class _PackagePage extends ConsumerWidget {
  const _PackagePage({required this.node, required this.row});

  final String node;
  final PveRow row;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = stringOrNull(row['Package']) ?? '';
    return PvePushedPage(
      title: name,
      summary: Text(stringOrNull(row['Title']) ?? node),
      onRefresh: () async => ref.invalidate(pveReadProvider),
      children: (context) => [
        PveCard(
          children: [
            PveFact('New', stringOrNull(row['Version']), machine: true),
            PveFact(
              'Installed',
              stringOrNull(row['OldVersion']),
              machine: true,
            ),
            PveFact('From', stringOrNull(row['Origin'])),
            PveFact('Section', stringOrNull(row['Section'])),
          ],
        ),
        if (stringOrNull(row['Description']) case final about?) ...[
          const SizedBox(height: AppSpacing.l),
          Text(about.trim()),
        ],
        const PveHeading('What changed'),
        PveRead(
          query: PveQuery('/nodes/$node/apt/changelog', {
            'name': name,
            'version': ?stringOrNull(row['Version']),
          }),
          consequence: 'what changed is not shown',
          builder: (context, body) => [
            if ('${body ?? ''}'.trim().isEmpty)
              const PveQuiet('Its repository says nothing about it.')
            else
              PveCard(padded: true, children: [PveMachineText('$body'.trim())]),
          ],
        ),
      ],
    );
  }
}

/// One line of a file of repositories, with what it takes to turn it on or
/// off.
@immutable
class PveRepository {
  const PveRepository({
    required this.path,
    required this.index,
    required this.enabled,
    required this.address,
    required this.about,
    this.comment,
    this.digest,
  });

  final String path;
  final int index;
  final bool enabled;
  final String address;
  final String about;
  final String? comment;

  /// Of the whole file: Proxmox refuses a change to one that moved on.
  final String? digest;

  static List<PveRepository> listFromJson(Object? body) {
    final said = mapOrNull(body);
    // Of all the files together, written in hexadecimal.
    final digest = stringOrNull(said?['digest']);
    return [
      for (final file in mapRows(said?['files']))
        for (final (index, row) in mapRows(file['repositories']).indexed)
          PveRepository(
            path: stringOrNull(file['path']) ?? '',
            index: index,
            enabled: pveOn(row['Enabled']),
            address: _words(row['URIs']),
            about: [
              _words(row['Suites']),
              _words(row['Components']),
            ].where((part) => part.isNotEmpty).join(dotSeparator),
            comment: stringOrNull(row['Comment'])?.trim(),
            digest: digest,
          ),
    ];
  }

  static String _words(Object? list) =>
      list is List ? list.join(' ') : stringOrNull(list) ?? '';

  /// `pve.sources`.
  String get fileName => path.split('/').last;
}

/// Where a node takes its packages from: the repositories it has, each with its
/// switch, and Proxmox's own to add.
class PveRepositoriesPage extends ConsumerWidget {
  const PveRepositoriesPage({super.key, required this.node});

  final String node;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PvePushedPage(
    title: 'Repositories',
    summary: Text(node),
    onRefresh: () async => ref.invalidate(pveReadProvider),
    children: (context) => [
      PveRead(
        query: PveQuery('/nodes/$node/apt/repositories'),
        consequence: 'the repositories are not shown',
        builder: (context, body) {
          final said = mapOrNull(body);
          final repositories = PveRepository.listFromJson(body);
          final errors = [
            for (final row in mapRows(said?['errors']))
              '${row['path']}: ${row['error']}',
          ];
          final warnings = {
            for (final row in mapRows(said?['infos']))
              if (row['kind'] == 'warning')
                '${row['path']}#${row['index']}': stringOrNull(row['message']),
          };
          return [
            for (final error in errors)
              NoticeLine(
                tone: StatusTone.warning,
                title: 'A file could not be read',
                sentence: error,
              ),
            PveCard(
              children: [
                if (repositories.isEmpty)
                  const PveQuiet('No repository is set up.'),
                for (final one in repositories)
                  _RepositoryLine(
                    node: node,
                    repository: one,
                    warning: warnings['${one.path}#${one.index}'],
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.l),
            _AddRepository(
              node: node,
              digest: stringOrNull(said?['digest']),
              known: [
                for (final row in mapRows(said?['standard-repos']))
                  if (row['status'] == null) row,
              ],
            ),
          ];
        },
      ),
    ],
  );
}

class _RepositoryLine extends ConsumerWidget {
  const _RepositoryLine({
    required this.node,
    required this.repository,
    this.warning,
  });

  final String node;
  final PveRepository repository;
  final String? warning;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final one = repository;
    final command = PveCommand(
      label: one.enabled ? 'Turn off repository' : 'Turn on repository',
      path: '/nodes/{node}/apt/repositories',
      body: {
        'path': one.path,
        'index': one.index,
        'enabled': !one.enabled,
        'digest': ?one.digest,
      },
      need: const PveNeed(['/nodes/{node}'], ['Sys.Modify']),
      care: PveCare.ask,
      warning: one.enabled
          ? 'The node takes no more packages from it.'
          : 'The node takes its packages from it too, from the next check on.',
      done: one.enabled ? 'Repository turned off' : 'Repository turned on',
    );
    return PveLine(
      title: one.address,
      detail: [
        one.about,
        one.fileName,
        ?warning,
        ?one.comment,
      ].where((part) => part.isNotEmpty).join(dotSeparator),
      tone: one.enabled ? StatusTone.success : StatusTone.neutral,
      state: one.enabled ? 'On' : 'Off',
      held:
          pveHoldForCommand(ref.watch(pveAccessProvider), command, {
            'node': node,
          }) !=
          null,
      onTap: () => runPveCommand(
        context,
        ref,
        command,
        scope: {'node': node},
        name: one.address,
      ),
    );
  }
}

class _AddRepository extends ConsumerWidget {
  const _AddRepository({
    required this.node,
    required this.digest,
    required this.known,
  });

  final String node;
  final String? digest;

  /// The ones of Proxmox's own that are not set up, named by itself.
  final List<PveRow> known;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (known.isEmpty) return const SizedBox.shrink();
    final command = PveCommand(
      label: pveAddRepository.label,
      verb: pveAddRepository.verb,
      path: pveAddRepository.path,
      need: pveAddRepository.need,
      submit: pveAddRepository.submit,
      done: pveAddRepository.done,
      body: {'digest': ?digest},
      form: PveForm(
        sections: [
          PveSection('Repository', [
            PveChoice(
              'handle',
              'Repository',
              required: true,
              options: [
                for (final row in known)
                  PveOption(
                    '${row['handle']}',
                    stringOrNull(row['name']) ?? '${row['handle']}',
                    stringOrNull(row['description']),
                  ),
              ],
            ),
          ]),
        ],
      ),
    );
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: PveActionButton(
        label: command.label,
        hold: pveHoldForCommand(ref.watch(pveAccessProvider), command, {
          'node': node,
        }),
        onPressed: () => runPveCommand(
          context,
          ref,
          command,
          scope: {'node': node},
          name: node,
        ),
      ),
    );
  }
}

/// The systems Proxmox has ready to make a container from. Picking one asks
/// where to and starts the download.
class PveTemplatesPage extends ConsumerStatefulWidget {
  const PveTemplatesPage({super.key, required this.node, this.storage});

  final String node;

  /// The storage it was opened from, chosen already.
  final String? storage;

  @override
  ConsumerState<PveTemplatesPage> createState() => _PveTemplatesPageState();
}

class _PveTemplatesPageState extends ConsumerState<PveTemplatesPage> {
  final _find = TextEditingController();

  @override
  void dispose() {
    _find.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PvePushedPage(
    title: 'Container templates',
    summary: Text(widget.node),
    onRefresh: () async => ref.invalidate(pveReadProvider),
    children: (context) => [
      TextField(
        controller: _find,
        autocorrect: false,
        decoration: const InputDecoration(labelText: 'Find a template'),
        onChanged: (_) => setState(() {}),
      ),
      PveRead(
        query: PveQuery('/nodes/${widget.node}/aplinfo'),
        consequence: 'the templates are not shown',
        waiting: 6,
        builder: (context, body) {
          final asked = _find.text.trim().toLowerCase();
          final rows = [
            for (final row in pveRows(body))
              if (asked.isEmpty ||
                  '${row['package']} ${row['headline']} ${row['os']}'
                      .toLowerCase()
                      .contains(asked))
                row,
          ]..sort((a, b) => '${a['package']}'.compareTo('${b['package']}'));
          final sections = <String, List<PveRow>>{};
          for (final row in rows) {
            final own = stringOrNull(row['section']) ?? 'other';
            sections
                .putIfAbsent(own == 'system' ? 'System' : own, () => [])
                .add(row);
          }
          if (rows.isEmpty) {
            return [
              const SizedBox(height: AppSpacing.l),
              PveQuiet(
                asked.isEmpty
                    ? 'The node has no list of templates yet. It reads it once '
                          'a day, when it can reach the internet.'
                    : 'No template matches.',
              ),
            ];
          }
          return [
            for (final title in [
              if (sections.containsKey('System')) 'System',
              ...sections.keys.where((title) => title != 'System'),
            ]) ...[
              PveHeading(title == 'System' ? title : _sectionWords(title)),
              PveCard(
                children: [
                  for (final row in sections[title]!) _template(context, row),
                ],
              ),
            ],
          ];
        },
      ),
    ],
  );

  /// `turnkeylinux` as TurnKey writes it, the rest as it comes.
  static String _sectionWords(String section) => switch (section) {
    'turnkeylinux' => 'TurnKey Linux',
    'mail' => 'Mail',
    _ => section,
  };

  Widget _template(BuildContext context, PveRow row) {
    final command = pveDownloadTemplate(
      '${row['template']}',
      storage: widget.storage,
    );
    return PveLine(
      title: '${row['package']} ${row['version'] ?? ''}'.trim(),
      detail: stringOrNull(row['headline']) ?? stringOrNull(row['os']),
      held:
          pveHoldForCommand(ref.watch(pveAccessProvider), command, {
            'node': widget.node,
          }) !=
          null,
      onTap: () => runPveCommand(
        context,
        ref,
        command,
        scope: {'node': widget.node},
        name: '${row['package']} ${row['version'] ?? ''}'.trim(),
      ),
    );
  }
}

/// Downloads one of Proxmox's templates to a storage.
PveCommand pveDownloadTemplate(String template, {String? storage}) =>
    PveCommand(
      label: 'Download template',
      path: '/nodes/{node}/aplinfo',
      body: {'template': template},
      need: const PveNeed(['/storage'], ['Datastore.AllocateTemplate']),
      follow: PveFollow.page,
      submit: 'Download template',
      form: PveForm(
        sections: [
          PveSection('Where to', [
            PveChoice(
              'storage',
              'Storage',
              required: true,
              initial: storage,
              source: pveStoragesFor('vztmpl'),
            ),
          ]),
        ],
      ),
    );
