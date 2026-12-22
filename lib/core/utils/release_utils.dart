import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/utils/byte_format.dart';
import 'package:cupola/core/utils/unit_space.dart';

/// Term separator for the title query. Hoisted out of [filterAndSortReleases]
/// because that function runs on every keystroke of the interactive-search
/// filter field, and a literal there recompiles the pattern each time.
final _whitespace = RegExp(r'\s+');

/// Sort options for releases in Interactive Search.
enum ReleaseSortType {
  score('CF score', Symbols.star_rounded),
  size('Size', Symbols.storage_rounded),
  seeders('Seeders', Symbols.arrow_upward_rounded),
  age('Age', Symbols.schedule_rounded);

  final String label;
  final IconData icon;
  const ReleaseSortType(this.label, this.icon);
}

/// Download protocol of a release, used both as a facet and as a filter value.
enum ReleaseProtocol {
  usenet('Usenet', Symbols.cloud_download_rounded),
  torrent('Torrent', Symbols.swap_vert_rounded);

  final String label;
  final IconData icon;
  const ReleaseProtocol(this.label, this.icon);
}

/// Resolves the [ReleaseProtocol] of a release map, or null when unknown.
ReleaseProtocol? releaseProtocolOf(dynamic release) {
  final raw = (release['protocol'] as String?)?.toLowerCase();
  return switch (raw) {
    'usenet' => ReleaseProtocol.usenet,
    'torrent' => ReleaseProtocol.torrent,
    _ => null,
  };
}

/// Returns the protocols present in [releases], in enum order.
List<ReleaseProtocol> extractAvailableProtocols(List<dynamic> releases) {
  final found = releases.map(releaseProtocolOf).nonNulls.toSet();
  return ReleaseProtocol.values.where(found.contains).toList();
}

/// Whether a release was rejected by the *Arr quality/decision engine.
bool releaseIsRejected(dynamic release) {
  final rejections = release['rejections'] as List<dynamic>? ?? const [];
  return rejections.isNotEmpty;
}

/// Normalises the `rejections` payload (strings or `{reason: ...}` maps) into
/// a plain list of human-readable reasons.
List<String> releaseRejectionReasons(dynamic release) {
  final rejections = release['rejections'] as List<dynamic>? ?? const [];
  return rejections.map<String>((rejection) {
    if (rejection is String) return rejection;
    if (rejection is Map) {
      return rejection['reason'] as String? ?? rejection.toString();
    }
    return rejection.toString();
  }).toList();
}

/// Whether the *Arr decision engine approved this release.
///
/// The single definition of "approved" in the app. It used to be spelled three
/// different ways: the filter chip dropped only releases with rejections, the
/// summary counted the same, but the row's badge required `approved == true`.
/// A release with `approved: false` and no rejections therefore passed the
/// "Approved only" filter, was counted as approved, and still rendered an amber
/// "Not approved" badge.
///
/// A release is approved when it carries no rejections *and* the engine did not
/// mark it unapproved. When the payload omits `approved` entirely; not the case
/// for Radarr/Sonarr v3, but cheap to tolerate: the absence of rejections is
/// taken as approval so the filter cannot silently empty the list.
bool releaseIsApproved(dynamic release) {
  if (releaseIsRejected(release)) return false;
  final approved = release['approved'];
  if (approved is bool) return approved;
  return true;
}

/// Number of releases in [releases] the decision engine approved.
int countApprovedReleases(List<dynamic> releases) {
  return releases.where(releaseIsApproved).length;
}

/// Pure function that filters and sorts releases.
///
/// This function is extracted from InteractiveSearchSheet to enable
/// unit testing without widget context.
///
/// Parameters:
/// - [releases]: List of release maps from *Arr APIs
/// - [sortType]: The field to sort by
/// - [sortAscending]: Whether to reverse the default sort order
/// - [hideRejected]: Whether to keep only releases [releaseIsApproved] accepts
/// - [selectedIndexer]: Optional indexer name to filter by
/// - [selectedProtocol]: Optional download protocol to filter by
/// - [rejectionKey]: Optional kind of refusal ([releaseRejectionKey]) to keep
/// - [query]: Optional case-insensitive substring match on the release title
///
/// Returns a new filtered and sorted list (does not modify the original).
List<dynamic> filterAndSortReleases(
  List<dynamic> releases, {
  required ReleaseSortType sortType,
  required bool sortAscending,
  required bool hideRejected,
  String? selectedIndexer,
  ReleaseProtocol? selectedProtocol,
  String? rejectionKey,
  String query = '',
}) {
  var result = List<dynamic>.from(releases);

  if (rejectionKey != null) {
    result = result
        .where(
          (r) => releaseRejectionReasons(
            r,
          ).any((reason) => releaseRejectionKey(reason) == rejectionKey),
        )
        .toList();
  }

  // Apply filters. Uses the same predicate as the count and the row badge, so
  // "Approved only" cannot show a row labelled "Not approved".
  if (hideRejected) {
    result = result.where(releaseIsApproved).toList();
  }

  if (selectedIndexer != null) {
    result = result.where((r) {
      return r['indexer'] == selectedIndexer;
    }).toList();
  }

  if (selectedProtocol != null) {
    result = result
        .where((r) => releaseProtocolOf(r) == selectedProtocol)
        .toList();
  }

  final trimmedQuery = query.trim().toLowerCase();
  if (trimmedQuery.isNotEmpty) {
    // Every whitespace-separated term must appear, so "1080 remux" narrows
    // the list the way users expect from a scene-name search.
    final terms = trimmedQuery.split(_whitespace);
    result = result.where((r) {
      final title = (r['title'] as String? ?? '').toLowerCase();
      return terms.every(title.contains);
    }).toList();
  }

  // Apply sorting
  result.sort((a, b) {
    int comparison;
    switch (sortType) {
      case ReleaseSortType.score:
        final aScore = (a['customFormatScore'] as num?)?.toInt() ?? 0;
        final bScore = (b['customFormatScore'] as num?)?.toInt() ?? 0;
        comparison = bScore.compareTo(aScore); // Default desc for score
      case ReleaseSortType.size:
        final aSize = (a['size'] as num?)?.toInt() ?? 0;
        final bSize = (b['size'] as num?)?.toInt() ?? 0;
        comparison = bSize.compareTo(aSize); // Default desc for size
      case ReleaseSortType.seeders:
        final aSeeders = (a['seeders'] as num?)?.toInt() ?? 0;
        final bSeeders = (b['seeders'] as num?)?.toInt() ?? 0;
        comparison = bSeeders.compareTo(aSeeders); // Default desc
      case ReleaseSortType.age:
        final aAge = (a['ageMinutes'] as num?)?.toInt() ?? 0;
        final bAge = (b['ageMinutes'] as num?)?.toInt() ?? 0;
        comparison = aAge.compareTo(bAge); // Default asc (newest first)
    }
    return sortAscending ? -comparison : comparison;
  });

  return result;
}

/// Extracts unique indexer names from a list of releases.
///
/// Returns a Set of indexer names. Null or missing indexers are
/// replaced with 'Unknown'.
Set<String> extractAvailableIndexers(List<dynamic> releases) {
  return releases.map((r) => r['indexer'] as String? ?? 'Unknown').toSet();
}

/// Formats a release's byte size for the interactive-search list.
///
/// Delegates to the shared [formatBytes] ladder. This used to be its own
/// fifth copy of the byte formatter, with a per-rung precision (one decimal at
/// KB and MB, two at GB) and no rung above GB, so a 2 TiB season pack printed
/// as `2048.00 GB`. One decimal, so two releases of 4.3 and 4.4 GB read apart.
///
/// Examples:
/// - 512 -> "512 B"
/// - 1024 -> "1.0 KB"
/// - 1073741824 -> "1.0 GB"
/// - 2199023255552 -> "2.0 TB"
String formatReleaseSize(int bytes) => formatBytes(bytes);

/// Formats age in minutes into a human-readable string.
///
/// Examples:
/// - 30 -> "30 min"
/// - 120 -> "2 h"
/// - 2880 -> "2 d"
/// - 525600 -> "1 y"
///
/// Days up to a year, then years: `2509 d` was a number to divide in the
/// head, and nobody chooses between a release of 2496 and 2509 days.
String formatReleaseAge(int minutes) {
  if (minutes < 60) return withUnit(minutes, 'min');
  if (minutes < 1440) return withUnit((minutes / 60).round(), 'h');
  final days = (minutes / 1440).round();
  if (days < 365) return withUnit(days, 'd');
  return withUnit((days / 365).round(), 'y');
}

/// A figure inside a rejection reason, with its unit when it has one:
/// `21.2 GB`, `2160p`, `3`.
final _reasonFigure = RegExp(r'\d+(?:[.,]\d+)?(?:\s?(?:[KMGT]i?B|B|p)\b)?');

/// One kind of refusal across a release list: the reasons that differ only
/// in their figures (`21.2 GB is larger than maximum allowed 20 GB`, `14.7 GB
/// is larger…`) are one kind.
///
/// [label] keeps a figure every member shares and puts `…` where they differ,
/// so it never states a size only some of them have. [key] is what
/// [filterAndSortReleases] takes to keep only those releases.
typedef ReleaseRejectionGroup = ({String key, String label, int count});

/// Where a figure stood in a [releaseRejectionKey]: a character no reason
/// carries, so a `#` in the words stays a `#`.
const _figureMark = '\u0000';

/// The kind [reason] belongs to: its words with every figure blanked.
String releaseRejectionKey(String reason) =>
    reason.trim().replaceAll(_reasonFigure, _figureMark);

/// The kinds of refusal in [releases], the most common first, each release
/// counted once per kind. A release with no rejections counts in none.
List<ReleaseRejectionGroup> groupRejectionReasons(List<dynamic> releases) {
  final counts = <String, int>{};
  final figures = <String, List<String?>>{};
  for (final release in releases) {
    final seen = <String>{};
    for (final reason in releaseRejectionReasons(release)) {
      final text = reason.trim();
      if (text.isEmpty) continue;
      final key = releaseRejectionKey(text);
      if (!seen.add(key)) continue;
      counts[key] = (counts[key] ?? 0) + 1;
      final found = [for (final m in _reasonFigure.allMatches(text)) m[0]];
      final known = figures[key];
      if (known == null) {
        figures[key] = found;
      } else {
        for (var i = 0; i < known.length; i++) {
          if (i >= found.length || known[i] != found[i]) known[i] = null;
        }
      }
    }
  }
  String labelOf(String key) {
    final shared = figures[key]!;
    var i = 0;
    return key.replaceAllMapped(
      _figureMark,
      (_) => (i < shared.length ? shared[i++] : null) ?? '…',
    );
  }

  final groups = [
    for (final entry in counts.entries)
      (key: entry.key, label: labelOf(entry.key), count: entry.value),
  ];
  groups.sort((a, b) => b.count.compareTo(a.count));
  return groups;
}
