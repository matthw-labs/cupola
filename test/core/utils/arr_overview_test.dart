import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/status/media_status.dart';
import 'package:cupola/core/utils/arr_overview.dart';

void main() {
  group('isStalledRecord', () {
    test('reads the substring in the error or the status', () {
      expect(
        isStalledRecord({'errorMessage': 'The download is stalled'}),
        isTrue,
      );
      expect(isStalledRecord({'status': 'Stalled'}), isTrue);
      expect(isStalledRecord({'status': 'downloading'}), isFalse);
    });
  });

  group('isImportFaultRecord', () {
    test('a failed import is one, a healthy one is not', () {
      expect(
        isImportFaultRecord({'trackedDownloadState': 'importFailed'}),
        isTrue,
      );
      expect(
        isImportFaultRecord({'trackedDownloadState': 'importing'}),
        isFalse,
      );
      expect(isImportFaultRecord({}), isFalse);
    });

    // Measured on Radarr 7 and Sonarr 4: two titles of one name in the library,
    // and the arr will not choose. The Home already counted it.
    test('one the arr ties to no single title is one, once complete', () {
      Map<String, dynamic> record(String status) => {
        'status': status,
        'trackedDownloadState': 'downloading',
        'trackedDownloadStatus': 'warning',
        'statusMessages': [
          {
            'title': 'The.Crimson.Kingdom.1988.mkv',
            'messages': [
              'Unable to import automatically, found multiple movies',
            ],
          },
        ],
      };
      expect(isImportFaultRecord(record('completed')), isTrue);
      expect(isImportFaultRecord(record('queued')), isFalse);
      expect(
        isImportFaultRecord({
          'status': 'completed',
          'trackedDownloadState': 'downloading',
          'trackedDownloadStatus': 'ok',
        }),
        isFalse,
      );
    });
  });

  group('historyRecordBytes', () {
    test('a size that is not one is none', () {
      expect(historyRecordBytes({'size': 0}), isNull);
      expect(
        historyRecordBytes({
          'data': {'size': 2048},
        }),
        2048,
      );
    });
  });

  group('overviewHistoryToday', () {
    final now = DateTime(2026, 9, 16, 12);
    Map<String, dynamic> record(DateTime date, String name) => {
      'eventType': 'grabbed',
      'date': date.toUtc().toIso8601String(),
      'name': name,
    };

    test('keeps the local day, newest first, capped, by the given subject', () {
      final entries = overviewHistoryToday(
        [
          record(DateTime(2026, 9, 15, 23, 50), 'yesterday'),
          record(DateTime(2026, 9, 16, 8), 'early'),
          record(DateTime(2026, 9, 16, 11), 'late'),
        ],
        now: now,
        limit: 1,
        subjectOf: (record) => record['name'] as String,
      );
      expect(entries.map((e) => e.subject), ['late']);
      expect(entries.single.tone, StatusTone.neutral);
    });

    test('a record with no date, or not a map, is skipped', () {
      expect(
        overviewHistoryToday(
          [
            {'eventType': 'grabbed'},
            'nope',
          ],
          now: now,
          limit: 3,
          subjectOf: (_) => 'x',
        ),
        isEmpty,
      );
    });
  });

  group('overviewRootFolders', () {
    test('a folder whose free space is absent reads "—", never 0 B', () {
      final folders = overviewRootFolders([
        {'path': '/data/books'},
      ]);

      expect(folders.single.freeBytes, isNull);
      expect(folders.single.freeLabel, '—');
      // The em dash is a typographic shrug; read aloud it says nothing.
      expect(folders.single.spoken, '/data/books, free space unknown');
    });

    test('renders a free figure it was given', () {
      final folders = overviewRootFolders([
        {'path': '/data/books', 'freeSpace': 902_000_000_000},
      ]);

      // Binary units, as `byte_format.dart` fixed for the whole app: 902 GB
      // on the wire is 840 GB on screen, and that is the figure the arr's own
      // web UI prints beside it.
      expect(folders.single.freeLabel, '840\u00A0GB free');
    });

    test('drops a record that cannot name what it reports on', () {
      final folders = overviewRootFolders([
        {'freeSpace': 1000},
        {'path': '', 'freeSpace': 1000},
        {'path': '/data/books'},
      ]);

      expect(folders.map((folder) => folder.path), ['/data/books']);
    });
  });
}
