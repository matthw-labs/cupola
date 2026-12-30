import 'package:cupola/features/proxmox/domain/models/pve_models.dart';

/// What a backup says of the guest it was made of, against the guest that has
/// its number now.
///
/// Proxmox gives the number of a deleted guest to the next one, and a backup
/// keeps only the number. Its notes hold the name the guest had, unless a job
/// or a person wrote something else there.
enum PveBackupOrigin {
  /// Its notes are the name of the guest that has the number now.
  same,

  /// Its notes say something else: another guest's name, this one's before it
  /// was renamed, or words that name none.
  other,

  /// It has no notes: whose it was is not known.
  unnamed,
}

PveBackupOrigin pveBackupOrigin(PveVolume backup, PveGuest? now) =>
    switch (backup.notesLine) {
      null => PveBackupOrigin.unnamed,
      final said when said.toLowerCase() == now?.name.toLowerCase() =>
        PveBackupOrigin.same,
      _ => PveBackupOrigin.other,
    };

/// What a volume is called: a backup by the first line of its notes, or by its
/// number, never by the guest that has the number now; anything else by its
/// file.
String pveVolumeTitle(PveVolume volume) => volume.content == 'backup'
    ? volume.notesLine ?? volume.guestLabel ?? volume.fileName
    : volume.fileName;

/// What to say before [backup] is restored over [now]. Null when its notes
/// name that guest.
String? pveRestoreDoubt(PveVolume backup, PveGuest now) =>
    switch (pveBackupOrigin(backup, now)) {
      PveBackupOrigin.same => null,
      PveBackupOrigin.other =>
        'The notes of this backup say "${backup.notesLine}", and '
            '${now.ref.label} is ${now.name} now.',
      PveBackupOrigin.unnamed =>
        'This backup has no notes, so Cupola cannot tell whether it was made '
            'of ${now.name}.',
    };
