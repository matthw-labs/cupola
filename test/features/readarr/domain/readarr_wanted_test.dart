import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/readarr/domain/readarr_wanted.dart';

void main() {
  final now = DateTime(2026, 12, 9);

  Map<String, dynamic> book({
    int id = 11,
    int authorId = 3,
    String title = 'Orbital',
    String author = 'Samantha Harvey',
    String? release = '2026-01-01',
  }) => {
    'id': id,
    'authorId': authorId,
    'title': title,
    'author': {'id': authorId, 'authorName': author},
    'releaseDate': release,
    'quality': {
      'quality': {'name': 'epub'},
    },
  };

  test('a book is the title, its author the line, its author the page', () {
    final sections = readarrWantedSections([book()], cutoff: false, now: now);
    final item = sections.single.items.single;

    expect(item.type, isNull);
    expect(item.title, 'Orbital');
    expect(item.line, 'Samantha Harvey');
    // The only page the app has for a book is its author's.
    expect(item.mediaId, 3);
    // One unheaded section, as the shared tab draws a list it has no split for.
    expect(sections.single.title, isNull);
  });

  test('a cutoff row names the file it holds as well as the author', () {
    final sections = readarrWantedSections([book()], cutoff: true, now: now);

    expect(sections.single.items.single.line, 'Samantha Harvey\u00A0· epub');
  });

  test('a record with no author falls back to its own fields', () {
    final sections = readarrWantedSections(
      [
        {
          'id': 4,
          'title': 'James',
          'authorId': 9,
          'authorName': 'Percival Everett',
        },
      ],
      cutoff: false,
      now: now,
    );
    final item = sections.single.items.single;

    expect(item.line, 'Percival Everett');
    expect(item.mediaId, 9);
  });

  test('a record that is not a map is skipped, and none is no section', () {
    expect(readarrWantedSections(['nope'], cutoff: false, now: now), isEmpty);
    expect(readarrWantedSections(const [], cutoff: true, now: now), isEmpty);
  });

  test('a book is out when its date has passed or it has none', () {
    final future = readarrWantedSections(
      [book(release: '2027-06-01')],
      cutoff: false,
      now: now,
    );
    final undated = readarrWantedSections(
      [book(release: null)],
      cutoff: false,
      now: now,
    );

    expect(future.single.items.single.out, isFalse);
    expect(undated.single.items.single.out, isTrue);
  });
}
