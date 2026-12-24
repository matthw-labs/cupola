import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/features/truenas/domain/models/dataset.dart';
import 'package:cupola/features/truenas/domain/truenas_dataset_words.dart';
import 'package:cupola/features/truenas/domain/truenas_system_lines.dart';

/// A directory's mode: the file-type bit (0o40000) plus the permission bits.
int _dir(int permissions) => 0x4000 | permissions;

void main() {
  group('datasetAccessWord (mode bits in words)', () {
    test('770: owner and group read and write, others none', () {
      expect(
        datasetAccessWord(_dir(0x1f8)), // 0o770
        'Owner and group read and write; others none',
      );
    });

    test('755: owner read and write, group and others read', () {
      expect(
        datasetAccessWord(_dir(0x1ed)), // 0o755
        'Owner read and write; group and others read',
      );
    });

    test('750: owner read and write, group read, others none', () {
      expect(
        datasetAccessWord(_dir(0x1e8)), // 0o750
        'Owner read and write; group read; others none',
      );
    });

    test('775: owner and group read and write, others read', () {
      expect(
        datasetAccessWord(_dir(0x1fd)), // 0o775
        'Owner and group read and write; others read',
      );
    });

    test('700: owner only, group and others none', () {
      expect(
        datasetAccessWord(_dir(0x1c0)), // 0o700
        'Owner read and write; group and others none',
      );
    });

    test('777: everyone reads and writes', () {
      expect(datasetAccessWord(_dir(0x1ff)), 'Everyone read and write');
    });

    test('644: owner read and write, group and others read', () {
      expect(
        datasetAccessWord(_dir(0x1a4)), // 0o644
        'Owner read and write; group and others read',
      );
    });

    test('000: no one has access', () {
      expect(datasetAccessWord(_dir(0)), 'No one has access');
    });

    test('execute bits never change the words', () {
      // 0o750 and 0o751 differ only in the others' execute bit.
      expect(datasetAccessWord(_dir(0x1e9)), datasetAccessWord(_dir(0x1e8)));
    });

    test('an access list says so, whatever the bits are', () {
      expect(
        datasetAccessWord(_dir(0x1ed), acl: true),
        'Set by an access list',
      );
    });
  });

  group('datasetOwnerWord', () {
    test('user and group names, joined with a middle dot', () {
      const stat = TrueNasFileStat(
        mode: 16888,
        uid: 568,
        gid: 568,
        user: 'apps',
        group: 'apps',
      );
      expect(datasetOwnerWord(stat), 'apps${dotSeparator}apps');
    });

    test('falls back to the numeric ids a name does not resolve from', () {
      const stat = TrueNasFileStat(mode: 16888, uid: 1001, gid: 1002);
      expect(datasetOwnerWord(stat), '1001${dotSeparator}1002');
    });
  });

  group('datasetEncryptionWord', () {
    test('a plain dataset is not encrypted', () {
      expect(datasetEncryptionWord(encrypted: false), 'Not encrypted');
    });

    test('an encrypted dataset with its key loaded is unlocked', () {
      expect(
        datasetEncryptionWord(encrypted: true, locked: false),
        'Encrypted${dotSeparator}unlocked',
      );
    });

    test('an encrypted dataset without its key is locked', () {
      expect(
        datasetEncryptionWord(encrypted: true, locked: true),
        'Encrypted${dotSeparator}locked',
      );
    });

    test('an encrypted dataset whose state the server did not say', () {
      expect(datasetEncryptionWord(encrypted: true), 'Encrypted');
    });
  });

  group('datasetCompressionWord', () {
    test('compression and ratio with the multiplication sign', () {
      expect(datasetCompressionWord('LZ4', '1.02x'), 'LZ4${dotSeparator}1.02×');
    });

    test('compression alone, or the ratio alone', () {
      expect(datasetCompressionWord('LZ4', null), 'LZ4');
      expect(datasetCompressionWord(null, '1.00x'), '1.00×');
    });

    test('null when neither is known', () {
      expect(datasetCompressionWord(null, ' '), isNull);
    });
  });

  group('datasetSpaceLine', () {
    test('used and available, in the sizes the page formatted', () {
      expect(
        datasetSpaceLine(used: '1.8 TB', available: '4.1 TB'),
        '1.8 TB used${dotSeparator}4.1 TB available',
      );
    });

    test('one side when the other is unknown, null when neither', () {
      expect(datasetSpaceLine(used: '1.8 TB'), '1.8 TB used');
      expect(datasetSpaceLine(), isNull);
    });
  });

  group('datasetUsedBy', () {
    test('one row per name, in words, in the server order', () {
      final rows = datasetUsedBy(const [
        TrueNasDatasetAttachment(
          type: 'SMB Share',
          service: 'cifs',
          names: ['media'],
        ),
        TrueNasDatasetAttachment(
          type: 'NFS Share',
          service: 'nfs',
          names: ['/mnt/tank/media'],
        ),
        TrueNasDatasetAttachment(type: 'Apps', names: ['jellyfin', 'radarr']),
        TrueNasDatasetAttachment(type: 'VM', names: ['win11']),
      ]);
      expect(
        [for (final row in rows) row.label],
        [
          'SMB share media',
          'NFS share /mnt/tank/media',
          'App jellyfin',
          'App radarr',
          'VM win11',
        ],
      );
    });

    test('only an app opens a page; a share row is plain', () {
      final rows = datasetUsedBy(const [
        TrueNasDatasetAttachment(type: 'SMB Share', names: ['media']),
        TrueNasDatasetAttachment(type: 'Apps', names: ['jellyfin']),
      ]);
      expect(rows[0].route, isNull);
      expect(rows[1].route, '/stack/truenas/apps/app/jellyfin');
    });

    test('a task or unknown kind reads its type, plainly', () {
      final rows = datasetUsedBy(const [
        TrueNasDatasetAttachment(type: 'Replication', names: ['nightly']),
        TrueNasDatasetAttachment(type: 'CloudSync Task', names: ['b2']),
        TrueNasDatasetAttachment(type: 'Something new', names: ['x']),
      ]);
      expect(
        [for (final row in rows) row.label],
        ['Replication task nightly', 'Cloud sync task b2', 'Something new x'],
      );
      expect(rows.every((row) => row.route == null), isTrue);
    });

    test('a snapshot task reads in sentence case', () {
      final rows = datasetUsedBy(const [
        TrueNasDatasetAttachment(
          type: 'Snapshot Task',
          names: ['data/AppsData'],
        ),
      ]);
      expect(rows.single.label, 'Snapshot task data/AppsData');
    });

    test('nothing used, or only blank names, gives no rows', () {
      expect(datasetUsedBy(const []), isEmpty);
      expect(
        datasetUsedBy(const [
          TrueNasDatasetAttachment(type: 'SMB Share', names: ['  ']),
        ]),
        isEmpty,
      );
    });
  });

  group('datasetDeleteQuestion', () {
    const media = TrueNasDataset(
      id: 'tank/media',
      name: 'tank/media',
      pool: 'tank',
      type: 'FILESYSTEM',
    );

    test('shares and tasks are deleted, apps and VMs only stopped', () {
      final question = datasetDeleteQuestion(
        media,
        hasChildren: false,
        attachments: const [
          TrueNasDatasetAttachment(type: 'SMB Share', names: ['media']),
          TrueNasDatasetAttachment(type: 'Snapshot Task', names: ['tank']),
          TrueNasDatasetAttachment(type: 'Apps', names: ['plex']),
          TrueNasDatasetAttachment(type: 'VM', names: ['win11']),
          TrueNasDatasetAttachment(type: 'Virtualization', names: ['tank']),
        ],
        appTitles: const {'plex': 'Plex'},
      );
      expect(question.title, 'Delete media?');
      expect(question.message.split('\n\n').skip(1), [
        'Also deleted: SMB share media, Snapshot task tank.',
        'Stopped: App Plex, VM win11.',
        'Containers and VMs keep their disks here.',
      ]);
    });

    test('nothing uses it: only what is destroyed is said', () {
      final question = datasetDeleteQuestion(
        media,
        hasChildren: false,
        attachments: const [],
      );
      expect(
        question.message,
        'This permanently destroys "tank/media", its snapshots and all its '
        'data. This cannot be undone.',
      );
    });
  });

  group('datasetUsedBy with what the server calls it', () {
    test(
      'Virtualization is the pool holding containers and VMs: one plain row',
      () {
        final rows = datasetUsedBy(const [
          TrueNasDatasetAttachment(type: 'Virtualization', names: ['tank']),
          TrueNasDatasetAttachment(type: 'Virtualization', names: ['other']),
        ]);
        expect(rows, [
          (label: 'Containers and VMs keep their disks here', route: null),
        ]);
      },
    );

    test('an app reads its title when the apps list knows it, else its id', () {
      final rows = datasetUsedBy(
        const [
          TrueNasDatasetAttachment(
            type: 'Apps',
            names: ['syncthing', 'radarr'],
          ),
        ],
        appTitles: const {'syncthing': 'Syncthing'},
      );
      expect(
        [for (final row in rows) row.label],
        ['App Syncthing', 'App radarr'],
      );
      expect(rows[0].route, '/stack/truenas/apps/app/syncthing');
    });

    test('a blank app title falls back to the id', () {
      final rows = datasetUsedBy(
        const [
          TrueNasDatasetAttachment(type: 'Apps', names: ['syncthing']),
        ],
        appTitles: const {'syncthing': '  '},
      );
      expect(rows.single.label, 'App syncthing');
    });
  });

  group('datasetPermissionsPath', () {
    test('escapes the dataset id as one segment', () {
      final path = datasetPermissionsPath('tank/media');
      expect(path, '/ui/datasets/tank%2Fmedia/permissions/edit');
      final uri = trueNasWebUiUri('https://nas.local:8443/ui', path);
      expect(
        uri?.toString(),
        'https://nas.local:8443/ui/datasets/tank%2Fmedia/permissions/edit',
      );
    });

    test('an access list opens the ACL editor on the mountpoint', () {
      final path = datasetPermissionsPath(
        'tank/media',
        mountpoint: '/mnt/tank/media',
        acl: true,
      );
      expect(path, '/ui/datasets/acl/edit?path=%2Fmnt%2Ftank%2Fmedia');
      final uri = trueNasWebUiUri('https://nas.local:8443/ui', path);
      expect(
        uri?.toString(),
        'https://nas.local:8443/ui/datasets/acl/edit?path=%2Fmnt%2Ftank%2Fmedia',
      );
      expect(uri?.queryParameters['path'], '/mnt/tank/media');
    });

    test(
      'without an access list, or without a mountpoint, the simple editor',
      () {
        expect(
          datasetPermissionsPath('tank/media', mountpoint: '/mnt/tank/media'),
          '/ui/datasets/tank%2Fmedia/permissions/edit',
        );
        expect(
          datasetPermissionsPath('tank/media', acl: true),
          '/ui/datasets/tank%2Fmedia/permissions/edit',
        );
      },
    );
  });
}
