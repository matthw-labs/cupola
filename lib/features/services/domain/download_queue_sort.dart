import 'package:cupola/features/qbittorrent/domain/torrent_list_order.dart'
    show compareNatural;

enum DownloadQueueSort {
  queue('Queue order', 'First to last', 'Last to first'),
  name('Name', 'A–Z', 'Z–A'),
  progress('Progress', 'Highest first', 'Lowest first', descending: true),
  eta('Time left', 'Shortest first', 'Longest first'),
  download(
    'Download speed',
    'Fastest first',
    'Slowest first',
    descending: true,
  ),
  upload('Upload speed', 'Fastest first', 'Slowest first', descending: true),
  size('Size', 'Largest first', 'Smallest first', descending: true),
  added('Date added', 'Newest first', 'Oldest first', descending: true);

  const DownloadQueueSort(
    this.label,
    this.forwardLabel,
    this.reverseLabel, {
    this.descending = false,
  });

  final String label;
  final String forwardLabel;
  final String reverseLabel;
  final bool descending;

  List<T> orderRows<T>(
    List<T> items,
    Object? Function(T item) valueOf, {
    required bool reverse,
  }) {
    final rows = items.indexed.toList();
    final flip = reverse != descending;
    rows.sort((left, right) {
      final (i, a) = left;
      final (j, b) = right;
      final x = valueOf(a);
      final y = valueOf(b);
      if (x == null || y == null) {
        if (x == y) return i.compareTo(j);
        return x == null ? 1 : -1;
      }
      final comparison = switch ((x, y)) {
        (final String a, final String b) => compareNatural(a, b),
        (final num a, final num b) => a.compareTo(b),
        _ => 0,
      };
      return comparison == 0
          ? i.compareTo(j)
          : flip
          ? -comparison
          : comparison;
    });
    return [for (final (_, item) in rows) item];
  }
}
