import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/status/arr_queue_snapshot.dart';
import 'package:cupola/features/readarr/domain/models/readarr_models.dart';
import 'package:cupola/features/readarr/domain/readarr_status.dart';

ReadarrAuthor _author({
  int books = 12,
  int files = 3,
  bool monitored = true,
  bool hasStatistics = true,
}) => ReadarrAuthor(
  id: 1,
  authorName: 'Samantha Harvey',
  monitored: monitored,
  bookCount: books,
  bookFileCount: files,
  hasStatistics: hasStatistics,
);

void main() {
  group('an author\'s availability is its own counts', () {
    test('some books on disk is partial', () {
      expect(readarrAuthorAvailability(_author()), MediaAvailability.partial);
    });

    test('every book on disk is available', () {
      expect(
        readarrAuthorAvailability(_author(books: 12, files: 12)),
        MediaAvailability.available,
      );
    });

    test('nothing on disk is missing', () {
      expect(
        readarrAuthorAvailability(_author(books: 12, files: 0)),
        MediaAvailability.missing,
      );
    });

    test('a record with no statistics is unknown, not empty', () {
      // Readarr omits `statistics` on an author it has not scanned: the count
      // is missing, not zero.
      expect(
        readarrAuthorAvailability(_author(hasStatistics: false)),
        MediaAvailability.unknown,
      );
    });

    test('an author with no tracked book expects nothing', () {
      expect(
        readarrAuthorAvailability(_author(books: 0, files: 0)),
        MediaAvailability.unavailable,
      );
      expect(
        readarrAuthorAvailability(_author(books: 0, files: 2)),
        MediaAvailability.available,
      );
    });
  });

  group('the badge over the queue', () {
    test('an unmonitored author keeps its unmonitored word', () {
      final status = readarrAuthorStatus(
        _author(books: 12, files: 12, monitored: false),
      );
      expect(status.unmonitored, isTrue);
    });

    test('a book in the queue is the author\'s download', () {
      final entry = ArrQueueEntry.fromQueueItem(const {
        'status': 'downloading',
        'size': 100,
        'sizeleft': 50,
      });
      final status = readarrAuthorStatus(
        _author(books: 12, files: 0),
        queueEntry: entry,
      );

      expect(status.pipeline, MediaPipeline.downloading);
      expect(status.progress, 0.5);
    });

    test('a queue that did not answer never reads Missing', () {
      final status = readarrAuthorStatus(
        _author(books: 12, files: 0),
        queueUnknown: true,
      );

      expect(status.availability, MediaAvailability.unknown);
    });
  });
}
