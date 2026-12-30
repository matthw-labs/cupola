import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/utils/find_index.dart';
import 'package:cupola/core/utils/find_match.dart';

void main() {
  group('foldForFind', () {
    test('lower cases and takes the marks off', () {
      expect(foldForFind('Björk'), 'bjork');
      expect(foldForFind('Mötley Crüe'), 'motley crue');
      expect(foldForFind('Sigur Rós'), 'sigur ros');
      expect(foldForFind('Dvořák'), 'dvorak');
      expect(foldForFind('Beyoncé'), 'beyonce');
    });

    test('reads a stroke and a ligature as the letters they stand for', () {
      expect(foldForFind('Mø'), 'mo');
      expect(foldForFind('Æon'), 'aeon');
      expect(foldForFind('Straße'), 'strasse');
    });

    test('leaves what is not a Latin letter with a mark as it is', () {
      expect(foldForFind('坂本龍一 2'), '坂本龍一 2');
    });
  });

  group('matchesFindQuery', () {
    test('a word typed starts a word of the name', () {
      expect(matchesFindQuery('el', 'Ella Fitzgerald'), isTrue);
      expect(matchesFindQuery('el', 'Elephants Dream'), isTrue);
      expect(matchesFindQuery('fitz', 'Ella Fitzgerald'), isTrue);
      expect(matchesFindQuery('el', 'Edward Elgar'), isTrue);
    });

    test('never a piece from the middle of a word', () {
      expect(matchesFindQuery('phants', 'Elephants Dream'), isFalse);
      expect(matchesFindQuery('zgerald', 'Ella Fitzgerald'), isFalse);
    });

    test('is blind to case and accents, both ways', () {
      expect(matchesFindQuery('bjo', 'Björk'), isTrue);
      expect(matchesFindQuery('BJÖ', 'bjork'), isTrue);
      expect(matchesFindQuery('sigur ros', 'Sigur Rós'), isTrue);
      expect(matchesFindQuery('motley', 'Mötley Crüe'), isTrue);
    });

    test('several words must each start a word, in any order', () {
      expect(matchesFindQuery('ella fitz', 'Ella Fitzgerald'), isTrue);
      expect(matchesFindQuery('fitz ella', 'Ella Fitzgerald'), isTrue);
      expect(matchesFindQuery('ella louis', 'Ella Fitzgerald'), isFalse);
    });

    test('punctuation parts words and is not typed', () {
      expect(matchesFindQuery('ac', 'AC/DC'), isTrue);
      expect(matchesFindQuery('dc', 'AC/DC'), isTrue);
      expect(
        matchesFindQuery('sintel', 'Sintel (Anniversary Edition)'),
        isTrue,
      );
      expect(matchesFindQuery('anniv', 'Sintel (Anniversary Edition)'), isTrue);
      expect(matchesFindQuery('(ann', 'Sintel (Anniversary Edition)'), isTrue);
    });

    test('a part is found anywhere in a script with no spaces', () {
      expect(matchesFindQuery('図書館', '最後の図書館'), isTrue);
      expect(matchesFindQuery('最後', '最後の図書館'), isTrue);
      expect(matchesFindQuery('河流', '消失的河流'), isTrue);
      expect(matchesFindQuery('ความเงียบ', 'สวนแห่งความเงียบ'), isTrue);
      expect(matchesFindQuery('図書館 夏', '夏の図書館'), isTrue);
      expect(matchesFindQuery('図書館', '静かな列車'), isFalse);
      // These have spaces, and keep the rule of a word's start.
      expect(matchesFindQuery('정원', '조용한 정원'), isTrue);
      expect(matchesFindQuery('сад', 'Тихий сад'), isTrue);
      expect(matchesFindQuery('ад', 'Тихий сад'), isFalse);
    });

    test('digits are words too', () {
      expect(matchesFindQuery('19', '1989 (Taylor’s Version)'), isTrue);
      expect(matchesFindQuery('tay', '1989 (Taylor’s Version)'), isTrue);
    });

    test('a query with no word in it matches nothing', () {
      expect(matchesFindQuery('', 'Ella Fitzgerald'), isFalse);
      expect(matchesFindQuery('  ', 'Ella Fitzgerald'), isFalse);
      expect(matchesFindQuery('/', 'Ella Fitzgerald'), isFalse);
    });
  });

  group('findMarks', () {
    String marked(String query, String text) => [
      for (final range in findMarks(query, text))
        text.substring(range.start, range.end),
    ].join('|');

    test('marks the start of the word each typed word opened', () {
      expect(marked('the drag', 'The Dragon'), 'The Drag');
      expect(marked('fitz', 'Ella Fitzgerald'), 'Fitz');
      expect(marked('fitz ella', 'Ella Fitzgerald'), 'Ella Fitz');
      expect(marked('ella gerald', 'Ella Fitzgerald'), 'Ella');
    });

    test('marks words apart when another word lies between them', () {
      expect(marked('the drag', 'The Long Dragon'), 'The|Drag');
    });

    test('marks as many characters as were typed', () {
      expect(marked('dragon', 'Dragonfly'), 'Dragon');
    });

    test('marks the letters the text was written in, accents and all', () {
      expect(marked('cafe', 'Café au lait'), 'Café');
      expect(marked('bjo', 'Björk'), 'Bjö');
      expect(marked('strasse', 'Straße'), 'Straße');
    });

    test('marks a part in the middle, in a script with no spaces', () {
      const title = '最後の図書館 (2004)';
      final marks = findMarks('図書館 20', title);
      expect([for (final mark in marks) mark.textInside(title)], ['図書館 (20']);
      expect(findMarks('図書館', title).single.textInside(title), '図書館');
    });

    test('marks a letter with the accent written apart from it', () {
      expect(marked('cafe', 'Cafe\u0301 au lait'), 'Cafe\u0301');
      expect(marked('กิน', 'คนกินแดด'), 'กิน');
    });

    test('marks nothing for a query that opens no word', () {
      expect(findMarks('phants', 'Elephants Dream'), isEmpty);
      expect(findMarks('', 'Elephants Dream'), isEmpty);
    });

    test('marks a word once when two typed words open the same one', () {
      expect(marked('dr dra', 'Dragon'), 'Dr');
    });
  });

  test('Thai is matched with its vowels and tones, not by its consonants', () {
    expect(matchesFindQuery('กิน', 'นักรบ'), isFalse);
    expect(matchesFindQuery('กิน', 'คนกินแดด'), isTrue);
    expect(findWords('นักรบ'), ['นักรบ']);
  });

  test('an accent written apart from its letter is the same accent', () {
    expect(matchesFindQuery('bjork', 'Bjo\u0308rk'), isTrue);
    expect(matchesFindQuery('Bjo\u0308rk', 'Björk'), isTrue);
  });

  group('FindIndex', () {
    test('reads each thing\'s names once, and finds by folded word', () {
      var reads = 0;
      final index = FindIndex<String>(
        ['Björk', 'Ella Fitzgerald', 'Edward Elgar'],
        (name) {
          reads++;
          return [name];
        },
      );

      expect(reads, 3);
      expect(index.find('bjo'), ['Björk']);
      expect(index.find('fitz ella'), ['Ella Fitzgerald']);
      // A name the query opens comes before one it only meets later.
      expect(index.find('el').first, 'Ella Fitzgerald');
      expect(index.find(''), isEmpty);
    });
  });
}
