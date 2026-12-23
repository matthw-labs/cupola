/// How to make a token that can do what Cupola is let to do, and no more: the
/// commands to paste in a node's shell.
library;

import 'package:cupola/features/proxmox/domain/pve_access.dart';

/// The privileges behind the everyday commands. All of them exist since 8.0.
const kPveEverydayPrivileges = [
  'VM.Audit',
  'VM.PowerMgmt',
  'VM.Snapshot',
  'VM.Backup',
  'Datastore.Audit',
  'Datastore.AllocateSpace',
  'Pool.Audit',
  'SDN.Audit',
  'Sys.Audit',
];

/// The role of a token for [control].
String pveRoleFor(PveControl control) => switch (control) {
  PveControl.look => 'PVEAuditor',
  PveControl.operate => 'CupolaEveryday',
  PveControl.full => 'Administrator',
};

/// The commands that make a user of its own for Cupola and a token of it.
///
/// The user has no password, so the token is the only way in, and deleting the
/// user ends it. Without privilege separation the token holds exactly what the
/// user does: one place to look at.
List<String> pveTokenCommands(PveControl control) => [
  if (control == PveControl.operate)
    'pveum role add CupolaEveryday --privs '
        '"${kPveEverydayPrivileges.join(' ')}"',
  'pveum user add cupola@pve',
  'pveum acl modify / --users cupola@pve --roles ${pveRoleFor(control)}',
  'pveum user token add cupola@pve app --privsep 0',
];

/// The command that gives [tokenId] what [need] asks for: a role with that one
/// privilege, on the path it is missing on.
String pveGrantCommand(String tokenId, PveNeed need) {
  final path = pveShellWord(need.paths.first);
  final privilege = pveShellWord(need.anyOf.first);
  final role = pveShellWord('Cupola-${need.anyOf.first.replaceAll('.', '-')}');
  return 'pveum role add $role --privs $privilege && '
      'pveum acl modify $path --tokens ${pveShellWord(tokenId)} --roles $role';
}

/// [text] as one word of a shell, whatever is in it.
///
/// These commands are made to be pasted as root, and part of them is what a
/// server said: the path in a refusal, the name of a node. Quoted, it can only
/// ever be a wrong name, never another command.
String pveShellWord(String text) {
  final plain = text.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), '');
  if (RegExp(r'^[A-Za-z0-9_@%+=:,./-]+$').hasMatch(plain)) return plain;
  return "'${plain.replaceAll("'", r"'\''")}'";
}
