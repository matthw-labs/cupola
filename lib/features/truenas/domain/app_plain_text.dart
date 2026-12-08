/// Plain text out of an app's notes or changelog.
///
/// Both arrive as markdown or HTML written by a catalog maintainer. We show
/// the words and drop the markup: nothing is rendered, so no link, image or
/// script from the server ever becomes a live element.
///
/// Pure and top-level, so it is tested value by value
/// (`test/features/truenas/domain/app_plain_text_test.dart`).
String appPlainText(String raw) {
  var text = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

  // HTML first: tags go, then the entities a changelog actually uses.
  // Block tags start a new line, so the items of a list do not run together.
  text = text.replaceAll(
    RegExp(r'</?(p|div|li|ul|ol|h[1-6]|tr|br)\b[^>]*>', caseSensitive: false),
    '\n',
  );
  text = text.replaceAll(RegExp(r'<[^>]*>'), '');
  text = text
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&amp;', '&');

  // Images vanish, links keep their label.
  text = text.replaceAll(RegExp(r'!\[[^\]]*\]\([^)]*\)'), '');
  text = text.replaceAllMapped(
    RegExp(r'\[([^\]]*)\]\([^)]*\)'),
    (match) => match.group(1)!,
  );

  final lines = <String>[];
  var inFence = false;
  for (final line in text.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.startsWith('```') || trimmed.startsWith('~~~')) {
      inFence = !inFence;
      continue;
    }
    // A horizontal rule carries no words.
    if (RegExp(r'^([-*_]\s*){3,}$').hasMatch(trimmed)) continue;

    var content = trimmed
        .replaceFirst(RegExp(r'^#{1,6}\s*'), '')
        .replaceFirst(RegExp(r'^>\s?'), '')
        .replaceFirst(RegExp(r'^[-*+]\s+'), '')
        .replaceFirst(RegExp(r'^\d+[.)]\s+'), '');

    content = content
        .replaceAll('**', '')
        .replaceAll('__', '')
        .replaceAll('`', '')
        .replaceAll('*', '')
        .replaceAllMapped(
          RegExp(r'(?<![A-Za-z0-9])_([^_]+)_(?![A-Za-z0-9])'),
          (match) => match.group(1)!,
        )
        .trim();

    // Code inside a fence is kept, as words: only its markers went above.
    if (inFence || content.isNotEmpty) lines.add(content);
  }

  // Collapse runs of blank lines to one, and trim the ends.
  final out = <String>[];
  for (final line in lines) {
    if (line.isEmpty && (out.isEmpty || out.last.isEmpty)) continue;
    out.add(line);
  }
  while (out.isNotEmpty && out.last.isEmpty) {
    out.removeLast();
  }
  return out.join('\n');
}

/// The first line that carries words, or null when there is none.
String? appPlainFirstLine(String plain) {
  for (final line in plain.split('\n')) {
    if (line.trim().isNotEmpty) return line.trim();
  }
  return null;
}
