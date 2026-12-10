import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The rule this file enforces: **a poll tick never throws away a read that is
/// still in flight.**
///
/// A tick that calls `ref.invalidate(provider)` while that provider is still
/// loading cancels the answer the server was about to give and asks again. When
/// the server takes longer than the interval to answer, no read ever finishes
/// and the page sits on its last figure, or on a spinner, for as long as it
/// stays open. A tick reads again only when nothing is loading: through
/// `ref.readAgainUnlessInFlight(...)` in a provider, or the same rule inline in
/// a widget (`ref.exists(p) && ref.read(p).isLoading` skips the tick), since
/// that extension is on `Ref` and not on `WidgetRef`.
///
/// It is a source scan, so it reads the `onTick:` of every poll and flags one
/// that invalidates with none of those words in it. A pull-to-refresh
/// (`onRefresh:`) is not a poll and is not read here: the person asked for it.
void main() {
  const guardWords = ['isLoading', 'readAgainUnlessInFlight', 'InFlight'];

  final libFiles = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList(growable: false);

  /// The text of every `onTick:` closure in [source]: a block body to its
  /// closing brace, an arrow body to the comma or bracket that ends it.
  Iterable<String> tickBodies(String source) sync* {
    final start = RegExp(r'onTick:\s*(?:\([^)]*\)\s*)?(async\s*)?(\{|=>)');
    for (final match in start.allMatches(source)) {
      final block = match.group(2) == '{';
      var depth = block ? 1 : 0;
      var i = match.end;
      for (; i < source.length; i++) {
        final c = source[i];
        if (c == '{' || c == '(' || c == '[') {
          depth++;
        } else if (c == '}' || c == ')' || c == ']') {
          depth--;
          if (depth < (block ? 1 : 0)) {
            if (block && c == '}') break;
            if (!block) break;
          }
        } else if (!block && depth == 0 && c == ',') {
          break;
        }
      }
      yield source.substring(match.end, i.clamp(match.end, source.length));
    }
  }

  test('lib/ has files to scan', () {
    expect(libFiles, isNotEmpty);
  });

  test('a poll tick invalidates only a read that is not in flight', () {
    final offenders = <String>{};
    for (final file in libFiles) {
      final source = file.readAsStringSync();
      for (final body in tickBodies(source)) {
        if (!body.contains('invalidate(')) continue;
        if (guardWords.any(body.contains)) continue;
        offenders.add(file.path);
      }
    }

    expect(
      offenders,
      isEmpty,
      reason:
          'A poll tick that calls `ref.invalidate` on a provider still loading '
          'throws its answer away: a server slower than the interval never '
          'finishes a read. In a provider use '
          '`ref.readAgainUnlessInFlight([...])`; in a widget skip the tick when '
          '`ref.exists(p) && ref.read(p).isLoading`.',
    );
  });

  test('the scan sees the tick bodies it is meant to', () {
    // The control case: an empty result above proves nothing if the scan
    // cannot read a closure, a block or an arrow.
    final block = tickBodies(
      'gatedPoll(id: "a", onTick: () { ref.invalidate(p); }, x: 1)',
    ).toList();
    final arrow = tickBodies(
      'gatedPoll(id: "a", onTick: () => ref.invalidate(p), x: 1)',
    ).toList();
    expect(block.single, contains('ref.invalidate(p)'));
    expect(arrow.single, contains('ref.invalidate(p)'));
    expect(arrow.single, isNot(contains('x: 1')));
  });
}
