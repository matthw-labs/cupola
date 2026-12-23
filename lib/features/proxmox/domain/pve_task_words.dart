/// What Proxmox's task types are called, in the words of its own web page.
library;

import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/features/proxmox/domain/models/pve_models.dart';

/// Type to the thing done, and whether it was done to a guest.
const _words = <String, String>{
  'acmedeactivate': 'Close ACME account',
  'acmenewcert': 'Order certificate',
  'acmeregister': 'Add ACME account',
  'acmerenew': 'Renew certificate',
  'acmerevoke': 'Revoke certificate',
  'aptupdate': 'Refresh package list',
  'bulk-migrate': 'Migrate guests',
  'bulk-shutdown': 'Shut down guests',
  'bulk-start': 'Start guests',
  'bulk-suspend': 'Suspend VMs',
  'cephcreatefs': 'Create Ceph file system',
  'cephcreatemds': 'Create metadata server',
  'cephcreatemgr': 'Create manager',
  'cephcreatemon': 'Create monitor',
  'cephcreateosd': 'Create OSD',
  'cephcreatepool': 'Create Ceph pool',
  'cephdestroyfs': 'Delete Ceph file system',
  'cephdestroymds': 'Delete metadata server',
  'cephdestroymgr': 'Delete manager',
  'cephdestroymon': 'Delete monitor',
  'cephdestroyosd': 'Destroy OSD',
  'cephdestroypool': 'Delete Ceph pool',
  'cephinit': 'Set up Ceph',
  'clusterjoin': 'Join cluster',
  'clustercreate': 'Create cluster',
  'create_phy_metadata': 'Prepare disk',
  'dircreate': 'Create directory storage',
  'dirremove': 'Delete directory storage',
  'diskinit': 'Prepare disk',
  'download': 'Download',
  'hamigrate': 'HA migration',
  'hashutdown': 'HA shutdown',
  'hastart': 'HA start',
  'hastop': 'HA stop',
  'imgcopy': 'Copy disk',
  'imgdel': 'Delete disk',
  'lvmcreate': 'Create LVM storage',
  'lvmremove': 'Delete LVM storage',
  'lvmthincreate': 'Create LVM thin storage',
  'lvmthinremove': 'Delete LVM thin storage',
  'migrateall': 'Migrate guests',
  'move_volume': 'Move volume',
  'pbs-download': 'File restore download',
  'prunebackups': 'Prune backups',
  'pull_file': 'Pull file',
  'push_file': 'Push file',
  'qmclone': 'Clone',
  'qmconfig': 'Change configuration',
  'qmcreate': 'Create',
  'qmdelsnapshot': 'Delete snapshot',
  'qmdestroy': 'Delete VM',
  'qmigrate': 'Migrate',
  'qmmove': 'Move disk',
  'qmpause': 'Freeze',
  'qmreboot': 'Reboot',
  'qmreset': 'Reset',
  'qmrestore': 'Restore',
  'qmresume': 'Resume',
  'qmrollback': 'Roll back',
  'qmshutdown': 'Shut down',
  'qmsnapshot': 'Take snapshot',
  'qmstart': 'Start',
  'qmstop': 'Stop',
  'qmsuspend': 'Hibernate',
  'qmtemplate': 'Convert to template',
  'reloadnetworkall': 'Apply network on every node',
  'resize': 'Resize disk',
  'spiceproxy': 'Console (SPICE)',
  'spiceshell': 'Shell (SPICE)',
  'srvreload': 'Reload service',
  'srvrestart': 'Restart service',
  'srvstart': 'Start service',
  'srvstop': 'Stop service',
  'startall': 'Start guests',
  'stopall': 'Stop guests',
  'suspendall': 'Suspend VMs',
  'termproxy': 'Console',
  'unknownimgdel': 'Delete disk',
  'vncproxy': 'Console',
  'vncshell': 'Shell',
  'vzclone': 'Clone',
  'vzcreate': 'Create',
  'vzdelsnapshot': 'Delete snapshot',
  'vzdestroy': 'Delete container',
  'vzdump': 'Backup',
  'vzmigrate': 'Migrate',
  'vzmount': 'Mount',
  'vzreboot': 'Reboot',
  'vzrestore': 'Restore',
  'vzresume': 'Resume',
  'vzrollback': 'Roll back',
  'vzshutdown': 'Shut down',
  'vzsnapshot': 'Take snapshot',
  'vzstart': 'Start',
  'vzstop': 'Stop',
  'vzsuspend': 'Suspend',
  'vztemplate': 'Convert to template',
  'vzumount': 'Unmount',
  'wipedisk': 'Wipe disk',
  'zfscreate': 'Create ZFS pool',
  'zfsremove': 'Delete ZFS pool',
};

/// `Backup`, `Start`: what the task does. A type nobody named here is shown as
/// Proxmox wrote it.
String pveTaskWord(String type) => _words[type] ?? type;

/// A line of the cluster's log. The ones about a task name it by an ID of sixty
/// characters: they are put in the words of the task instead.
String pveLogWords(String line) {
  final match = RegExp(
    r'^(starting|end) task (UPID:\S+?:)(?:\s+(.*))?$',
    dotAll: true,
  ).firstMatch(line.trim());
  final parts = match?.group(2)!.split(':');
  // UPID:node:pid:pstart:starttime:type:id:user:
  if (match == null || parts!.length < 8) return line;
  final id = parts[6];
  final task = [
    if (id.isNotEmpty) int.tryParse(id) == null ? id : 'Guest $id',
    pveTaskWord(parts[5]),
  ].join(dotSeparator);
  if (match.group(1) == 'starting') return '$task started';
  final outcome = match.group(3)?.trim() ?? '';
  return outcome.isEmpty || outcome == 'OK'
      ? '$task ended well'
      : '$task ended: $outcome';
}

/// What it is about: the guest's name when it is one of the cluster's, or what
/// Proxmox put there.
String? pveTaskSubject(PveTask task, PveReading? reading) {
  final vmid = task.vmid;
  if (vmid == null) return task.id;
  return reading?.guest(vmid)?.name ?? 'Guest $vmid';
}

/// `Backup of home-assistant` would need a word for each; the two side by side
/// say the same: `home-assistant · Backup`.
String pveTaskTitle(PveTask task, PveReading? reading) {
  final subject = pveTaskSubject(task, reading);
  final word = pveTaskWord(task.type);
  return subject == null ? word : '$subject\u00A0· $word';
}

/// How it stands: `In progress`, `Succeeded`, `Warnings`, `Failed`.
String pveTaskState(PveTask task) => switch (task) {
  PveTask(isRunning: true) => 'In progress',
  PveTask(succeeded: true) => 'Succeeded',
  PveTask(wasStopped: true) => 'Stopped',
  PveTask(hasWarnings: true) => 'Warnings',
  _ => 'Failed',
};
