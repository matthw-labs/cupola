import 'dart:async';

import 'package:dio/dio.dart' show CancelToken;
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/utils/byte_format.dart';
import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/utils/percent_format.dart';
import 'package:cupola/core/utils/service_action.dart';
import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/utils/string_utils.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/proxmox/data/pve_client.dart';
import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/domain/pve_access.dart';
import 'package:cupola/features/proxmox/domain/pve_backup_origin.dart';
import 'package:cupola/features/proxmox/domain/pve_collection.dart';
import 'package:cupola/features/proxmox/domain/pve_words.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_storage_specs.dart';
import 'package:cupola/features/proxmox/presentation/pages/pve_graphs_page.dart';
import 'package:cupola/features/proxmox/presentation/pages/pve_software_pages.dart';
import 'package:cupola/features/proxmox/presentation/pages/pve_volume_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_collection_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_entries.dart';
import 'package:cupola/features/proxmox/presentation/pve_gate.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/proxmox/presentation/pve_runner.dart';
import 'package:cupola/features/proxmox/presentation/pve_task_page.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_read.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_usage.dart';

/// The kinds a file can be uploaded or downloaded as.
const _fileKinds = {'iso', 'vztmpl', 'import'};

/// One storage as one node sees it: how full it is, what is on it, and what
/// can be put there.
class PveStoragePage extends ConsumerWidget {
  const PveStoragePage({super.key, required this.storage, required this.node});

  final String storage;
  final String node;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final read = ref.watch(pveReadingProvider);
    final reading = read.value;
    final held = reading?.storages
        .where((one) => one.name == storage && one.node == node)
        .firstOrNull;
    final scope = {'node': node, 'storage': storage};
    final kinds = held?.content ?? const <String>[];
    return PvePushedPage(
      title: storage,
      summary: held == null
          ? Text(node)
          : Text('${pveStorageKind(held.type)}\u00A0· $node'),
      onRefresh: () async {
        ref
          ..invalidate(pveReadingProvider)
          ..invalidate(pveReadProvider);
      },
      children: (context) => [
        if (read.hasError)
          PveFailure(
            error: read.error,
            consequence: held == null
                ? 'the storage is not shown'
                : 'this is from the last read',
            onRetry: () => ref.invalidate(pveReadingProvider),
          ),
        if (reading == null && !read.hasError)
          const ListRowsShimmer(count: 5)
        else if (held == null && reading != null)
          PveQuiet(
            'Proxmox no longer lists $storage on $node, or the token may not '
            'see it.',
          )
        else if (held != null) ...[
          if (!held.available)
            const NoticeLine(
              tone: StatusTone.warning,
              title: 'The node cannot reach it',
              sentence:
                  'Guests with a disk here cannot start until it is back.',
            )
          else
            PveCard(
              padded: true,
              children: [
                PveUsage(
                  label: 'In use',
                  words: pveOfTotal(held.used, held.total),
                  share: held.usedShare,
                  tone: held.isNearFull ? StatusTone.warning : null,
                ),
              ],
            ),
          if (kinds.any(_fileKinds.contains)) ...[
            const PveHeading('Add content'),
            PveCard(
              children: [
                PveUploadLine(node: node, storage: held),
                PveEntryLine(entry: pveDownload, scope: scope, name: storage),
                if (kinds.contains('vztmpl')) ...[
                  PveLine(
                    title: 'Container templates',
                    detail: 'Systems Proxmox has ready',
                    onTap: () => pushPvePage<void>(
                      context,
                      (_) => PveTemplatesPage(node: node, storage: storage),
                    ),
                  ),
                  PveEntryLine(
                    entry: pvePullImage,
                    scope: scope,
                    name: storage,
                  ),
                ],
              ],
            ),
          ],
          if (held.available)
            for (final kind in kinds) ...[
              PveHeading(pveContentWords[kind] ?? kind),
              PveVolumeRows(node: node, storage: storage, content: kind),
              if (kind == 'images') ...[
                const SizedBox(height: AppSpacing.m),
                PveCard(
                  children: [
                    PveEntryLine(
                      entry: pveNewVolume,
                      scope: scope,
                      name: storage,
                    ),
                  ],
                ),
              ],
              if (kind == 'backup') ...[
                const SizedBox(height: AppSpacing.m),
                PveCard(
                  children: [
                    PveLine(
                      title: 'Make room',
                      detail:
                          'See which backups the storage would keep, and '
                          'delete the others',
                      onTap: () => pushPvePage<void>(
                        context,
                        (_) => PvePrunePage(node: node, storage: storage),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          const PveHeading('Storage settings'),
          PveCard(
            children: [
              PveLine(
                title: 'Graphs',
                onTap: () => pushPvePage<void>(
                  context,
                  (_) => PveGraphsPage.storage(node: node, storage: storage),
                ),
              ),
              PveLine(
                title: 'Settings of $storage',
                detail: 'What it is for, where it is and what it keeps',
                onTap: () => pushPvePage<void>(
                  context,
                  (_) => PveRowPage(
                    list: pveStorages,
                    scope: const {},
                    row: {'storage': storage, 'type': ?held.type},
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// What is on a storage of one kind, newest first where it has a date.
class PveVolumeRows extends ConsumerWidget {
  const PveVolumeRows({
    super.key,
    required this.node,
    required this.storage,
    required this.content,
    this.vmid,
    this.limit,
    this.onMore,
    this.none,
  });

  final String node;
  final String storage;
  final String content;

  /// Only what is of this guest.
  final int? vmid;

  /// How many are drawn, with a line for the rest that calls [onMore].
  final int? limit;
  final VoidCallback? onMore;

  /// The sentence for none.
  final String? none;

  PveQuery get query => PveQuery(
    '/nodes/$node/storage/${pveSegment(storage)}/content',
    {'content': content, if (vmid case final vmid?) 'vmid': '$vmid'},
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reading = ref.watch(pveReadingProvider).value;
    return PveRead(
      query: query,
      consequence: 'what is on it is not shown',
      builder: (context, body) {
        final volumes =
            [for (final row in mapRows(body)) ?PveVolume.fromJson(row)]..sort(
              (a, b) => content == 'backup'
                  ? (b.createdAt ?? DateTime(0)).compareTo(
                      a.createdAt ?? DateTime(0),
                    )
                  : a.fileName.compareTo(b.fileName),
            );
        final shown = limit == null ? volumes : volumes.take(limit!).toList();
        final hidden = volumes.length - shown.length;
        return [
          PveCard(
            children: [
              if (volumes.isEmpty) PveQuiet(none ?? 'Nothing here.'),
              for (final volume in shown)
                PveLine(
                  key: ValueKey(volume.volid),
                  title: pveVolumeTitle(volume),
                  detail: pveVolumeDetail(volume, reading),
                  tone: volume.verified == false ? StatusTone.warning : null,
                  state: volume.verified == false
                      ? 'Damaged'
                      : volume.isProtected
                      ? 'Protected'
                      : null,
                  onTap: () => pushPvePage<void>(
                    context,
                    (_) => PveVolumePage(node: node, volume: volume),
                  ),
                ),
              if (hidden > 0) PveLine(title: '$hidden more', onTap: onMore),
            ],
          ),
        ];
      },
    );
  }
}

String pveVolumeDetail(PveVolume volume, PveReading? reading) => [
  // Notes that are not the name of the guest say nothing of which it was.
  if (volume.content == 'backup' &&
      pveBackupOrigin(volume, reading?.guest(volume.vmid ?? 0)) ==
          PveBackupOrigin.other)
    ?volume.guestLabel,
  if (volume.createdAt case final at? when volume.content == 'backup')
    formatRelativeDateTime(at),
  if (volume.vmid case final vmid? when volume.content != 'backup')
    'Guest $vmid',
  if (volume.size case final size?) formatBytes(size),
  if (volume.encrypted) 'Encrypted',
].join(dotSeparator);

// ─── Uploading ──────────────────────────────────────────────────────────────

/// A file picked on this device: what an upload needs of it.
typedef PvePickedFile = ({
  String name,
  int length,
  Stream<List<int>> Function() open,
});

/// The picker, as a provider so a test can hand a file in.
final pvePickFileProvider = Provider<Future<PvePickedFile?> Function()>(
  (ref) => () async {
    final file = await FilePicker.pickFile();
    final length = await file?.length();
    return file == null || length == null
        ? null
        : (name: file.name, length: length, open: file.readAsByteStream);
  },
);

/// What a file is, by its name: Proxmox takes it only as one of these.
String? pveContentOfFile(String name, Iterable<String> allowed) {
  final lower = name.toLowerCase();
  bool ends(List<String> endings) => endings.any(lower.endsWith);
  final kind = ends(const ['.iso', '.img'])
      ? 'iso'
      : ends(const ['.tar.gz', '.tar.xz', '.tar.zst', '.tar.bz2', '.tar'])
      ? 'vztmpl'
      : ends(const ['.qcow2', '.raw', '.vmdk', '.ova'])
      ? 'import'
      : null;
  return kind != null && allowed.contains(kind) ? kind : null;
}

const _uploadNeed = PveNeed(
  ['/storage/{storage}'],
  ['Datastore.AllocateTemplate'],
);

/// Sends a file of this device to a storage, and says how far it is.
class PveUploadLine extends ConsumerStatefulWidget {
  const PveUploadLine({super.key, required this.node, required this.storage});

  final String node;
  final PveStorage storage;

  @override
  ConsumerState<PveUploadLine> createState() => _PveUploadLineState();
}

class _PveUploadLineState extends ConsumerState<PveUploadLine>
    with AutomaticKeepAliveClientMixin {
  CancelToken? _cancel;

  /// A list lets go of what scrolls away, and this would take the upload along.
  @override
  bool get wantKeepAlive => _cancel != null;
  double? _share;
  String? _name;

  @override
  void dispose() {
    _cancel?.cancel();
    super.dispose();
  }

  Future<void> _upload() async {
    final file = await ref.read(pvePickFileProvider)();
    if (file == null || !mounted) return;
    final content = pveContentOfFile(file.name, widget.storage.content);
    if (content == null) {
      SnackBarHelper.info(
        context,
        '${widget.storage.name} does not take a file like ${file.name}',
      );
      return;
    }
    final cancel = CancelToken();
    setState(() {
      _cancel = cancel;
      _share = 0;
      _name = file.name;
    });
    updateKeepAlive();
    final client = ref.read(pveClientProvider);
    PveTask? task;
    final sent = await runServiceAction(
      context,
      ref,
      action: () async => task = await client.upload(
        node: widget.node,
        storage: widget.storage.name,
        content: content,
        fileName: file.name,
        length: file.length,
        open: file.open,
        cancelToken: cancel,
        onProgress: (sent, total) {
          if (mounted && total > 0) setState(() => _share = sent / total);
        },
      ),
      failureMessage: cancel.isCancelled
          ? 'The upload was stopped'
          : 'Could not upload ${file.name}',
      invalidate: pveStale,
    );
    if (!mounted) return;
    setState(() {
      _cancel = null;
      _share = null;
    });
    updateKeepAlive();
    if (sent && task != null) {
      // Proxmox still has to move it into place.
      await pushPvePage<void>(context, (_) => PveTaskPage(task: task!));
      if (mounted) ref.invalidate(pveReadProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final hold = pveHoldFor(
      ref.watch(pveAccessProvider),
      verb: 'POST',
      path: '/nodes/{node}/storage/{storage}/upload',
      need: _uploadNeed,
      scope: {'node': widget.node, 'storage': widget.storage.name},
    );
    if (_share case final share?) {
      return PveLine(
        title: 'Uploading $_name',
        detail: share >= 1
            ? 'Proxmox is putting it in place'
            : formatPercent(share * 100),
        trailing: TextButton(
          onPressed: () => _cancel?.cancel(),
          child: const Text('Stop upload'),
        ),
      );
    }
    return PveLine(
      title: 'Upload from this device',
      detail: 'Keep Cupola open until it is done',
      held: hold != null,
      onTap: () => ref.throughPveGate(context, hold, _upload),
    );
  }
}

// ─── Making room ────────────────────────────────────────────────────────────

/// What pruning a storage would do, backup by backup, before it is done.
class PvePrunePage extends ConsumerWidget {
  const PvePrunePage({super.key, required this.node, required this.storage});

  final String node;
  final String storage;

  static const _command = PveCommand(
    label: 'Delete these backups',
    verb: 'DELETE',
    path: '/nodes/{node}/storage/{storage}/prunebackups',
    need: PveNeed(['/storage/{storage}'], ['Datastore.Allocate']),
    care: PveCare.typed,
    warning:
        'The backups marked here are deleted for good, as the rules of the '
        'storage say.',
    submit: 'Delete backups',
    follow: PveFollow.page,
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The answer names a backup by its file alone: its notes are in the list
    // the page before this one has read.
    final kept = PveVolumeRows(node: node, storage: storage, content: 'backup');
    final listed = [
      for (final row in mapRows(ref.watch(pveReadProvider(kept.query)).value))
        ?PveVolume.fromJson(row),
    ];
    final held = {for (final volume in listed) volume.volid: volume};
    return PvePushedPage(
      title: 'Make room',
      summary: Text(storage),
      onRefresh: () async => ref.invalidate(pveReadProvider),
      children: (context) => [
        const Text(
          'What the storage\'s own rules keep and what they let go. Nothing '
          'has been deleted. To keep more or less, change its settings.',
        ),
        const SizedBox(height: AppSpacing.l),
        PveRead(
          query: PveQuery(
            '/nodes/$node/storage/${pveSegment(storage)}/prunebackups',
          ),
          consequence: 'what would be deleted is not known',
          builder: (context, body) {
            final rows = mapRows(body);
            final leaving = [
              for (final row in rows)
                if (row['mark'] == 'remove') row,
            ];
            return [
              if (leaving.isEmpty)
                PveQuiet(
                  rows.isEmpty
                      ? 'There is no backup here.'
                      : 'The rules keep every backup there is.',
                )
              else ...[
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: PveActionButton(
                    label: 'Delete ${countLabel(leaving.length, 'backup')}',
                    hold: pveHoldForCommand(
                      ref.watch(pveAccessProvider),
                      _command,
                      {'node': node, 'storage': storage},
                    ),
                    onPressed: () => runPveCommand(
                      context,
                      ref,
                      _command,
                      scope: {'node': node, 'storage': storage},
                      name: storage,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.m),
              ],
              if (rows.isNotEmpty)
                PveCard(
                  children: [
                    for (final row in rows)
                      PveLine(
                        title: switch (held[row['volid']] ??
                            PveVolume.fromJson({
                              ...row,
                              'content': 'backup',
                              'subtype': row['type'],
                            })) {
                          final volume? => pveVolumeTitle(volume),
                          null => 'Guest ${row['vmid']}',
                        },
                        detail: switch (intOrNull(row['ctime'])) {
                          final at? => formatDateTimeStamp(
                            DateTime.fromMillisecondsSinceEpoch(at * 1000),
                          ),
                          null => null,
                        },
                        state: switch (row['mark']) {
                          'remove' => 'Goes',
                          'protected' => 'Protected',
                          'renamed' => 'Renamed, stays',
                          _ => 'Stays',
                        },
                        tone: row['mark'] == 'remove' ? StatusTone.info : null,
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
