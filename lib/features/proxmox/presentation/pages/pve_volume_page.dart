import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/utils/byte_format.dart';
import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/utils/service_action.dart';
import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/proxmox/data/pve_client.dart';
import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/domain/pve_access.dart';
import 'package:cupola/features/proxmox/domain/pve_backup_origin.dart';
import 'package:cupola/features/proxmox/domain/pve_collection.dart';
import 'package:cupola/features/proxmox/domain/pve_words.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_guest_specs.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_storage_specs.dart';
import 'package:cupola/features/proxmox/presentation/pve_collection_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_entries.dart';
import 'package:cupola/features/proxmox/presentation/pve_gate.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/proxmox/presentation/pve_runner.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_read.dart';

/// Deleting a file or a disk of a storage. A disk a guest uses is refused by
/// Proxmox itself.
PveCommand pveDeleteVolume(String noun) => PveCommand(
  label: 'Delete $noun',
  verb: 'DELETE',
  path: '/nodes/{node}/storage/{storage}/content/{volume}',
  need: const PveNeed(
    ['/storage/{storage}'],
    ['Datastore.Allocate', 'Datastore.AllocateSpace'],
  ),
  care: PveCare.typed,
  warning: 'It is deleted for good.',
  follow: PveFollow.wait,
  doing: 'Deleting',
  done: '${pveCapital(noun)} deleted',
  leaves: true,
);

/// One file or disk of a storage: what it is, and for a backup how to bring it
/// back.
class PveVolumePage extends ConsumerWidget {
  const PveVolumePage({super.key, required this.node, required this.volume});

  final String node;
  final PveVolume volume;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reading = ref.watch(pveReadingProvider).value;
    final access = ref.watch(pveAccessProvider);
    final isBackup = volume.content == 'backup';
    final kind = volume.guestKind;
    final vmid = volume.vmid;
    final guest = vmid == null ? null : reading?.guest(vmid);
    final scope = {
      'node': node,
      'storage': volume.storage,
      'volume': volume.volid,
      'volid': volume.volid,
      if (vmid != null) 'vmid': '$vmid',
    };
    final deletion = pveDeleteVolume(_noun(volume.content));
    // Over the guest that has its number now, on the node where that one is.
    final doubt = guest == null ? null : pveRestoreDoubt(volume, guest);
    final over = kind != null && guest != null && guest.kind == kind
        ? pveRestoreCommand(kind, over: true, doubted: doubt != null)
        : null;
    final anew = kind == null ? null : pveRestoreCommand(kind, over: false);

    return PvePushedPage(
      title: pveVolumeTitle(volume),
      summary: Text(
        [
          pveCapital(_noun(volume.content)),
          if (volume.createdAt case final at? when isBackup)
            formatDateTimeStamp(at),
        ].join(dotSeparator),
      ),
      children: (context) => [
        if (volume.verified == false) ...[
          const NoticeLine(
            tone: StatusTone.warning,
            title: 'This backup is damaged',
            sentence:
                'The backup server checked it and parts of it are missing or '
                'wrong. Do not count on it.',
          ),
          const SizedBox(height: AppSpacing.l),
        ],
        PveCard(
          children: [
            PveFact('Name', volume.volid, machine: true),
            PveFact(
              'Size',
              volume.size == null ? null : formatBytes(volume.size!),
            ),
            if (volume.format != null)
              PveFact('Format', volume.format, machine: true),
            if (isBackup) ...[
              if (vmid != null) PveFact('Made of', volume.guestLabel),
              if (guest != null) PveFact('${guest.ref.label} now', guest.name),
            ] else if (vmid != null)
              PveFact('Guest', guest?.name ?? 'ID $vmid'),
            if (isBackup) ...[
              if (volume.verified ?? false) const PveFact('Checked', 'Whole'),
              PveFact('Encrypted', volume.encrypted ? 'Yes' : 'No'),
              PveFact('Protected', volume.isProtected ? 'Yes' : 'No'),
              if (volume.notes case final notes?) PveFact('Notes', notes),
            ],
          ],
        ),
        const SizedBox(height: AppSpacing.l),
        Wrap(
          spacing: AppSpacing.m,
          runSpacing: AppSpacing.m,
          children: [
            if (isBackup && anew != null)
              PveActionButton(
                label: 'Restore as a new ${kind!.word}',
                hold: pveHoldForCommand(access, anew, scope),
                onPressed: () => runPveCommand(
                  context,
                  ref,
                  anew,
                  // Its number is asked, and is not the one of the backup.
                  scope: {...scope}..remove('vmid'),
                  name: volume.fileName,
                ),
              ),
            if (isBackup && over != null)
              PveActionButton(
                label: 'Restore over ${guest!.name}',
                hold: pveHoldForCommand(access, over, scope),
                onPressed: () => runPveCommand(
                  context,
                  ref,
                  over,
                  scope: {...scope, 'node': guest.ref.node, 'doubt': ?doubt},
                  name: guest.name,
                ),
              ),
            PveActionButton(
              label: deletion.label,
              hold: pveHoldForCommand(access, deletion, scope),
              onPressed: () async {
                final navigator = Navigator.of(context);
                final ran = await runPveCommand(
                  context,
                  ref,
                  deletion,
                  scope: scope,
                  name: volume.fileName,
                );
                if (ran && context.mounted) navigator.pop();
              },
            ),
          ],
        ),
        if (isBackup) ...[
          const SizedBox(height: AppSpacing.l),
          PveCard(
            children: [
              PveEntryLine(
                entry: pveVolumeSettings,
                scope: scope,
                name: volume.fileName,
              ),
              PveLine(
                title: 'Settings in the backup',
                detail: 'What the guest was set to',
                onTap: () => pushPvePage<void>(
                  context,
                  (_) => _BackupSettingsPage(node: node, volume: volume),
                ),
              ),
              // Proxmox opens the files of a backup server's backups alone.
              if (_onBackupServer(reading))
                PveLine(
                  title: 'Files in the backup',
                  detail: 'Look inside it and take a file out',
                  onTap: () => pushPvePage<void>(
                    context,
                    (_) => PveBackupFilesPage(node: node, volume: volume),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  bool _onBackupServer(PveReading? reading) =>
      reading?.storages.any(
        (storage) => storage.name == volume.storage && storage.type == 'pbs',
      ) ??
      false;

  static String _noun(String content) => switch (content) {
    'backup' => 'backup',
    'iso' => 'ISO image',
    'vztmpl' => 'template',
    'snippets' => 'snippet',
    _ => 'disk image',
  };
}

/// The configuration a backup holds.
class _BackupSettingsPage extends ConsumerWidget {
  const _BackupSettingsPage({required this.node, required this.volume});

  final String node;
  final PveVolume volume;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PvePushedPage(
    title: 'Settings in the backup',
    summary: Text(volume.fileName),
    children: (context) => [
      PveRead(
        query: PveQuery('/nodes/$node/vzdump/extractconfig', {
          'volume': volume.volid,
        }),
        consequence: 'its settings are not shown',
        builder: (context, body) => [
          PveCard(
            padded: true,
            children: [PveMachineText('${body ?? ''}'.trimRight())],
          ),
        ],
      ),
    ],
  );
}

/// One entry of a backup's files. Its path is Proxmox's own word for it, in
/// base64.
class PveBackupFile {
  const PveBackupFile({
    required this.path,
    required this.name,
    required this.isFolder,
    this.size,
    this.changedAt,
  });

  static PveBackupFile? fromJson(Map<String, dynamic> row) {
    final path = stringOrNull(row['filepath']);
    if (path == null) return null;
    final seconds = intOrNull(row['mtime']);
    return PveBackupFile(
      path: path,
      name: stringOrNull(row['text']) ?? pveFilePathText(path),
      // `leaf` is 0 for whatever can be opened: a disk, a partition, a folder.
      isFolder: !pveOn(row['leaf']),
      size: intOrNull(row['size']),
      changedAt: seconds == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(seconds * 1000),
    );
  }

  final String path;
  final String name;
  final bool isFolder;
  final int? size;
  final DateTime? changedAt;
}

/// The words of a path in base64, or the path itself.
String pveFilePathText(String path) {
  try {
    return utf8.decode(base64.decode(base64.normalize(path)));
  } on FormatException {
    return path;
  }
}

/// Saves the bytes of a file where the person says. A provider, so a test needs
/// no window of the system.
final pveSaveFileProvider =
    Provider<Future<Uri?> Function(String name, Stream<Uint8List> data)>(
      (ref) =>
          (name, data) =>
              FilePicker.saveFileFromStream(fileName: name, data: data),
    );

/// The files of a backup on a Proxmox Backup Server, folder by folder.
class PveBackupFilesPage extends ConsumerWidget {
  const PveBackupFilesPage({
    super.key,
    required this.node,
    required this.volume,
    this.folder,
  });

  final String node;
  final PveVolume volume;

  /// Null for the top of the backup.
  final PveBackupFile? folder;

  String get _base =>
      '/nodes/$node/storage/${pveSegment(volume.storage)}/file-restore';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hold = pveHoldFor(
      ref.watch(pveAccessProvider),
      verb: 'GET',
      path: '/nodes/{node}/storage/{storage}/file-restore/download',
    );
    return PvePushedPage(
      title: folder?.name ?? 'Files in the backup',
      summary: Text(volume.fileName),
      actions: [
        if (folder != null)
          IconButton(
            tooltip: 'Save this folder',
            icon: const Icon(Symbols.download_rounded),
            onPressed: () => ref.throughPveGate(
              context,
              hold,
              () => _save(context, ref, folder!),
            ),
          ),
      ],
      children: (context) => [
        PveRead(
          query: PveQuery('$_base/list', {
            'volume': volume.volid,
            // Proxmox's word for the top.
            'filepath': folder?.path ?? '/',
          }),
          consequence: 'its files are not shown',
          waiting: 6,
          builder: (context, body) {
            final files = [
              for (final row in mapRows(body)) ?PveBackupFile.fromJson(row),
            ]..sort(_byFolderAndName);
            return [
              PveCard(
                children: [
                  if (files.isEmpty) const PveQuiet('Nothing in here.'),
                  for (final file in files)
                    PveLine(
                      title: file.name,
                      icon: file.isFolder
                          ? Symbols.folder_rounded
                          : Symbols.draft_rounded,
                      detail: [
                        if (file.size case final size? when !file.isFolder)
                          formatBytes(size),
                        if (file.changedAt case final at?)
                          formatDateTimeStamp(at),
                      ].join(dotSeparator),
                      held: !file.isFolder && hold != null,
                      trailing: file.isFolder
                          ? null
                          : const Icon(Symbols.download_rounded),
                      onTap: () => file.isFolder
                          ? pushPvePage<void>(
                              context,
                              (_) => PveBackupFilesPage(
                                node: node,
                                volume: volume,
                                folder: file,
                              ),
                            )
                          : ref.throughPveGate(
                              context,
                              hold,
                              () => _save(context, ref, file),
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

  static int _byFolderAndName(PveBackupFile a, PveBackupFile b) =>
      a.isFolder == b.isFolder
      ? a.name.toLowerCase().compareTo(b.name.toLowerCase())
      : a.isFolder
      ? -1
      : 1;

  /// A folder comes as a zip Proxmox makes on the way.
  Future<void> _save(
    BuildContext context,
    WidgetRef ref,
    PveBackupFile file,
  ) async {
    final client = ref.read(pveClientProvider);
    final save = ref.read(pveSaveFileProvider);
    Uri? saved;
    final ran = await runServiceAction(
      context,
      ref,
      action: () async {
        final bytes = await client.open(
          '$_base/download',
          query: {'volume': volume.volid, 'filepath': file.path},
        );
        saved = await save(
          file.isFolder ? '${file.name}.zip' : file.name,
          bytes,
        );
      },
      failureMessage: 'Could not save ${file.name}',
    );
    if (ran && saved != null && context.mounted) {
      SnackBarHelper.success(context, '${file.name} saved');
    }
  }
}
