import 'dart:math' as math;

import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/utils/episode_code.dart';
import 'package:cupola/features/import/domain/manual_import_models.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// Container extensions the video \*arrs actually import.
///
/// Deliberately generous: this list only decides how a row is **presented**,
/// never what gets sent to the service, and a file classified as "other" is
/// still fully fixable and importable if the user opens it. So the cost of a
/// miss is one extra tap, while the win is large: a Sonarr scan of a mixed
/// downloads folder otherwise files playlists and music alongside genuine
/// unmatched episodes, and the "needs attention" count stops meaning anything.
const _videoExtensions = {
  'MKV',
  'MP4',
  'M4V',
  'AVI',
  'MPG',
  'MPEG',
  'WMV',
  'MOV',
  'FLV',
  'TS',
  'M2TS',
  'MTS',
  'WEBM',
  'OGV',
  'DIVX',
  'VOB',
  'ISO',
  'IFO',
  'RMVB',
  'ASF',
  'STRM',
};

/// Extensions Readarr imports: ebook and audiobook files.
const _bookExtensions = {
  'EPUB',
  'MOBI',
  'AZW',
  'AZW3',
  'PDF',
  'TXT',
  'M4B',
  'M4A',
  'MP3',
  'FLAC',
  'OGG',
  'OPUS',
  'MKA',
};

/// Extensions Lidarr imports.
const _audioExtensions = {
  'MP3',
  'FLAC',
  'M4A',
  'M4B',
  'OGG',
  'OGA',
  'OPUS',
  'WAV',
  'WMA',
  'AAC',
  'ALAC',
  'APE',
  'AIFF',
  'AIF',
  'WV',
  'MKA',
};

/// Whether this file is the kind of media the service imports at all.
bool manualImportIsSupportedFile(ServiceKey service, ManualImportItem item) {
  final extension = item.extension.toUpperCase();
  return switch (service) {
    ServiceKey.radarr ||
    ServiceKey.sonarr => _videoExtensions.contains(extension),
    ServiceKey.lidarr => _audioExtensions.contains(extension),
    ServiceKey.readarr => _bookExtensions.contains(extension),
    _ => true,
  };
}

/// Leading articles, dropped from both sides of a title comparison.
///
/// Radarr stores "The Batman" while the release is `Batman.2022.1080p…`, and
/// Sonarr the reverse. An article is the one word that routinely differs
/// between a library title and the file named after it.
const _titleArticles = {'the', 'a', 'an'};

/// [value] as lowercase word tokens, punctuation and separators dropped.
///
/// Unicode-aware rather than `[a-z0-9]`: stripping accents on one side only
/// would make `Amélie` and `Amelie` two different titles *and* two different
/// filenames, which is worse than not matching at all.
List<String> _titleTokens(String value) => value
    .toLowerCase()
    .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
    .where((token) => token.isNotEmpty && !_titleArticles.contains(token))
    .toList(growable: false);

/// The text a guessed identity is checked against: the release folder and the
/// file's own name.
///
/// Never the whole absolute path: a scan root like `/media/The Matrix/` would
/// otherwise vouch for every file under it, which is exactly the failure mode
/// the check exists to prevent.
String _nameContext(ManualImportItem item) {
  final parts = [item.folderName ?? '', item.relativePath ?? item.fileName];
  final joined = parts.where((part) => part.trim().isNotEmpty).join(' ');
  return joined.isEmpty ? item.path : joined;
}

/// Whether [item]'s name actually says it is [title].
///
/// **The guard on guessing an identity the user never chose.** A launch from a
/// movie/series/artist page carries that title into the scan, and without this
/// the only thing tying it to a file was the file extension, so browsing to a
/// shared downloads root and scanning wrote "Target Movie" onto every
/// unidentified rip in it, one "Select all ready files" from importing a
/// stranger's film under the wrong title and moving it into the wrong library
/// folder.
///
/// The rule is contiguity: every significant token of [title], in order, next
/// to each other somewhere in the release folder or the filename. That is what
/// `Target.Movie.2019.1080p-GRP.mkv` and `Target Movie (2019)/rip.mkv` both
/// satisfy and `Some Other Movie.mkv` does not.
///
/// Deliberately conservative in the other direction: an abbreviated series name
/// (`Boruto.S01E01.mkv` against "Boruto: Naruto Next Generations") does not
/// match and gets no guess. The cost of a miss is one tap in the Fix sheet,
/// where the launch title is already on offer; the cost of a false positive is
/// a wrong import the service performs by moving files.
bool manualImportFileNamesTitle(String title, ManualImportItem item) {
  final wanted = _titleTokens(title);
  if (wanted.isEmpty) return false;

  final actual = _titleTokens(_nameContext(item));
  for (var start = 0; start + wanted.length <= actual.length; start++) {
    var matches = true;
    for (var i = 0; i < wanted.length; i++) {
      if (actual[start + i] != wanted[i]) {
        matches = false;
        break;
      }
    }
    if (matches) return true;
  }
  return false;
}

/// Why a file is in the "other files" bucket, in the user's words.
String manualImportUnsupportedReason(
  ServiceKey service,
  ManualImportItem item,
) {
  final kind = switch (service) {
    ServiceKey.lidarr => 'an audio file',
    ServiceKey.readarr => 'a book file',
    _ => 'a video file',
  };
  return 'Not $kind, ${service.title} cannot import ${item.extension} files.';
}

/// The title a file is grouped under: its matched media, or "Unmatched".
///
/// Grouping is what makes a 400-file scan workable: the user thinks in shows
/// and albums, not in filenames, so "select every Boruto file" has to be one
/// gesture rather than forty.
String manualImportGroupTitle(ServiceKey service, ManualImportItem item) {
  final title = switch (service) {
    ServiceKey.radarr => stringOrNull(item.movie?['title']),
    ServiceKey.sonarr => stringOrNull(item.series?['title']),
    ServiceKey.lidarr =>
      stringOrNull(item.artist?['artistName']) ??
          stringOrNull(item.artist?['title']),
    ServiceKey.readarr =>
      stringOrNull(item.author?['authorName']) ??
          stringOrNull(item.author?['title']),
    _ => null,
  };
  final trimmed = title?.trim();
  return trimmed == null || trimmed.isEmpty ? 'Unmatched' : trimmed;
}

/// What a matched file resolved to, split so the eye can verify it fast.
///
/// The verification question on the Review screen is always "did the service
/// guess right?", and answering it means comparing the parsed identity against
/// the filename. So the pieces are kept separate: a short [code] the eye can
/// match against the filename's `S02E01`, the [title] of the episode/album, and
/// the technical [quality], instead of being mashed into one truncated line
/// where the episode code is the first thing to disappear.
class ManualImportIdentity {
  /// Short positional code: `S2 E1`, a release year, a track number.
  final String? code;

  /// The name of the matched child: episode title, track title (the album's
  /// title when no track title is known).
  final String? title;

  /// The album a Lidarr file belongs to. Null for every other service: the
  /// album reads on the row's meta line, where a track title is the headline.
  final String? album;

  /// Quality, and language when it is not the default.
  final String? quality;

  const ManualImportIdentity({this.code, this.title, this.album, this.quality});
}

/// [multiDisc] is true when the album's scanned files span more than one disc:
/// a Lidarr track code then names its disc, since "Track 1" twice means two
/// different songs. See [manualImportMultiDiscAlbums].
ManualImportIdentity manualImportIdentityFor(
  ServiceKey service,
  ManualImportItem item, {
  bool multiDisc = false,
}) {
  final quality = item.qualityLabel == 'Unknown' ? null : item.qualityLabel;

  return switch (service) {
    ServiceKey.radarr => ManualImportIdentity(
      code: stringOrNull(item.movie?['year']),
      quality: quality,
    ),
    ServiceKey.sonarr => ManualImportIdentity(
      code: _episodeCode(item.episodes),
      title: _joinTitles(item.episodes),
      quality: quality,
    ),
    ServiceKey.lidarr => ManualImportIdentity(
      code: _trackCode(item.tracks, withDisc: multiDisc),
      title: _joinTitles(item.tracks) ?? stringOrNull(item.album?['title']),
      album: stringOrNull(item.album?['title']),
      quality: quality,
    ),
    ServiceKey.readarr => ManualImportIdentity(
      code: stringOrNull(
        DateTime.tryParse(
          stringOrNull(item.book?['releaseDate']) ?? '',
        )?.year.toString(),
      ),
      title: stringOrNull(item.book?['title']),
      album: stringOrNull(item.author?['authorName']),
      quality: quality,
    ),
    _ => ManualImportIdentity(quality: quality),
  };
}

/// `S2 E1`, or `S2 E1–E2` for a multi-episode file.
String? _episodeCode(List<Map<String, dynamic>> episodes) {
  final run = _episodeRun(episodes);
  if (run == null) return null;
  return formatEpisodeRange(run.season, run.numbers);
}

/// The season and episode numbers a file's code is spelled from: the first
/// season that has both numbers, and every episode number that has both.
({int season, List<int> numbers})? _episodeRun(
  List<Map<String, dynamic>> episodes,
) {
  final numbers = <int>[];
  int? season;
  for (final episode in episodes) {
    final seasonNumber = intOrNull(episode['seasonNumber']);
    final episodeNumber = intOrNull(episode['episodeNumber']);
    if (seasonNumber == null || episodeNumber == null) continue;
    season ??= seasonNumber;
    numbers.add(episodeNumber);
  }
  if (season == null) return null;
  return (season: season, numbers: numbers);
}

/// Where two files of one group sit relative to each other: broadcast order for
/// episodes, album then track number for songs, the year for movies.
///
/// Numeric on purpose. The [ManualImportIdentity.code] is spelled for the eye
/// and has no zero padding, so sorting it as text puts `S1 E10` before `S1 E2`
/// and `S10 E1` before `S2 E1`. A file with no place sorts first, as an empty
/// code always did; ties fall back to the name.
int compareManualImportOrder(
  ServiceKey service,
  ManualImportItem a,
  ManualImportItem b,
) {
  final byPlace = switch (service) {
    ServiceKey.sonarr => _compareEpisodes(a.episodes, b.episodes),
    ServiceKey.lidarr => _compareTracks(a, b),
    ServiceKey.readarr => _compareNumbers(
      DateTime.tryParse(stringOrNull(a.book?['releaseDate']) ?? '')?.year,
      DateTime.tryParse(stringOrNull(b.book?['releaseDate']) ?? '')?.year,
    ),
    ServiceKey.radarr => _compareNumbers(
      intOrNull(a.movie?['year']),
      intOrNull(b.movie?['year']),
    ),
    _ => 0,
  };
  return byPlace != 0 ? byPlace : a.name.compareTo(b.name);
}

/// Nulls first, then ascending.
int _compareNumbers(int? a, int? b) {
  if (a == null || b == null) {
    return a == b
        ? 0
        : a == null
        ? -1
        : 1;
  }
  return a.compareTo(b);
}

int _compareEpisodes(
  List<Map<String, dynamic>> a,
  List<Map<String, dynamic>> b,
) {
  final runA = _episodeRun(a);
  final runB = _episodeRun(b);
  final bySeason = _compareNumbers(runA?.season, runB?.season);
  if (bySeason != 0) return bySeason;
  return _compareNumbers(
    runA?.numbers.reduce(math.min),
    runB?.numbers.reduce(math.min),
  );
}

/// Album, then disc, then track: files of disc 1 sort before disc 2, and a
/// file with no disc (a single-disc album, or an unknown number) sorts first.
int _compareTracks(ManualImportItem a, ManualImportItem b) {
  final byAlbum = (stringOrNull(a.album?['title']) ?? '')
      .toLowerCase()
      .compareTo((stringOrNull(b.album?['title']) ?? '').toLowerCase());
  if (byAlbum != 0) return byAlbum;
  final byDisc = _compareNumbers(
    _firstMediumNumber(a.tracks),
    _firstMediumNumber(b.tracks),
  );
  if (byDisc != 0) return byDisc;
  return _compareNumbers(
    _firstTrackNumber(a.tracks),
    _firstTrackNumber(b.tracks),
  );
}

int? _firstTrackNumber(List<Map<String, dynamic>> tracks) => tracks
    .map(
      (track) =>
          intOrNull(track['trackNumber']) ??
          intOrNull(track['absoluteTrackNumber']),
    )
    .whereType<int>()
    .firstOrNull;

int? _firstMediumNumber(List<Map<String, dynamic>> tracks) => tracks
    .map((track) => intOrNull(track['mediumNumber']))
    .whereType<int>()
    .firstOrNull;

/// The album keys ([manualImportAlbumKey]) whose scanned files span more than one
/// disc. Computed over the whole scan, not per row: the chip on one file names
/// its disc only because another file of the same album sits on a different one.
Set<String> manualImportMultiDiscAlbums(
  ServiceKey service,
  Iterable<ManualImportItem> items,
) {
  if (service != ServiceKey.lidarr) return const {};
  final media = <String, Set<int>>{};
  for (final item in items) {
    final key = manualImportAlbumKey(item);
    if (key == null) continue;
    media
        .putIfAbsent(key, () => {})
        .addAll(
          item.tracks
              .map((track) => intOrNull(track['mediumNumber']))
              .whereType<int>(),
        );
  }
  return {
    for (final entry in media.entries)
      if (entry.value.length > 1) entry.key,
  };
}

/// The album key [manualImportMultiDiscAlbums] uses for [item], or null: the
/// album's id, so two albums sharing a title (two "Greatest Hits") stay apart;
/// its lowercase title only when the service named no id.
String? manualImportAlbumKey(ManualImportItem item) {
  final id = intOrNull(item.album?['id']);
  if (id != null && id > 0) return 'id:$id';
  return stringOrNull(item.album?['title'])?.toLowerCase();
}

/// Joins the titles of a file's episodes or tracks: `A + B`, then `A + B +N`.
String? _joinTitles(List<Map<String, dynamic>> children) {
  final titles = children
      .map((child) => stringOrNull(child['title']))
      .whereType<String>()
      .where((title) => title.trim().isNotEmpty)
      .toList(growable: false);
  if (titles.isEmpty) return null;
  if (titles.length <= 2) return titles.join(' + ');
  return '${titles.take(2).join(' + ')} +${titles.length - 2}';
}

/// `Track 3`, `Tracks 3–5`, and with [withDisc] the disc first: `Disc 2 · Track 3`.
String? _trackCode(List<Map<String, dynamic>> tracks, {bool withDisc = false}) {
  final numbers = tracks
      .map(
        (track) =>
            intOrNull(track['trackNumber']) ??
            intOrNull(track['absoluteTrackNumber']),
      )
      .whereType<int>()
      .toList(growable: false);
  final trackPart = numbers.isEmpty
      ? (tracks.isEmpty ? null : '${tracks.length} tracks')
      : numbers.length == 1
      ? 'Track ${numbers.first}'
      : 'Tracks ${numbers.first}–${numbers.last}';
  if (trackPart == null) return null;
  final disc = withDisc ? _firstMediumNumber(tracks) : null;
  return disc == null ? trackPart : 'Disc $disc$dotSeparator$trackPart';
}

/// Does this file match the user's filter text?
///
/// Searches everything the row shows: matched title, positional code, episode
/// or album name, and the filename, so typing "boruto" finds the files
/// whether the service recognised them or not.
bool manualImportMatchesQuery(
  ServiceKey service,
  ManualImportItem item,
  String query,
) {
  final normalized = query.trim().toLowerCase();
  if (normalized.isEmpty) return true;

  final identity = manualImportIdentityFor(service, item);
  final haystack = [
    manualImportGroupTitle(service, item),
    identity.code,
    identity.title,
    identity.album,
    identity.quality,
    // The name as rendered, not the service's `name` field: the \*arrs strip
    // the extension there, so filtering on `.mkv` would have found nothing.
    item.fileName,
    item.path,
  ].whereType<String>().join(' ').toLowerCase();

  return haystack.contains(normalized);
}

/// The folders a service's downloads land in, from the output paths of its
/// queue: the parent of each path, most used first, at most two. A path with no
/// parent below the root (`/Album`) names no folder worth a shortcut.
List<String> manualImportDownloadFolders(Iterable<String> outputPaths) {
  final counts = <String, int>{};
  for (final raw in outputPaths) {
    final path = raw.trim().replaceFirst(RegExp(r'[\\/]+$'), '');
    final cut = path.lastIndexOf(RegExp(r'[\\/]'));
    if (cut <= 0) continue;
    counts.update(path.substring(0, cut), (n) => n + 1, ifAbsent: () => 1);
  }
  final ordered = counts.keys.toList(growable: false)
    ..sort((a, b) {
      final byCount = counts[b]!.compareTo(counts[a]!);
      return byCount != 0 ? byCount : a.compareTo(b);
    });
  return ordered.take(2).toList(growable: false);
}

/// What a folder with no subfolders says about its files: how many the scan
/// will read, or that there is nothing to read.
String manualImportFolderFilesLine(int files) => switch (files) {
  0 => 'Nothing to scan here.',
  1 => '1 file to scan in this folder.',
  _ => '$files files to scan in this folder.',
};

/// The sentence while the wizard's scan reads a folder's files:
/// `Reading the files in From Zero…`.
String manualImportScanSentence(String folderName) =>
    'Reading the files in $folderName…';

/// What the scan says once it has gone on for ten seconds. The service checks
/// every file of the folder before it answers, so a big one takes minutes.
String manualImportScanNote(ServiceKey service) =>
    '${service.title} checks every file before it answers. A large folder can '
    'take a few minutes.';
