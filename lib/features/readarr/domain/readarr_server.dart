/// Which server is behind a Readarr connection.
///
/// Readarr is retired upstream. Bookshelf is the fork that carries it on: it
/// keeps the v1 API, the port and even the name (`appName` still reads
/// `Readarr`), and points at metadata sources of its own. What Cupola says of
/// Readarr being retired is not true of it.
enum ReadarrServer { readarr, bookshelf }

/// Who published the build [status] describes, from `GET
/// /api/v1/system/status`.
///
/// `packageAuthor` is what tells the two apart: Bookshelf's image writes its
/// maintainer there (`docker/Dockerfile`, `package_info`), where a Readarr
/// image names its own packager or nobody. Anything else is a Readarr,
/// including a Bookshelf someone built without that file: it reads as it
/// always did.
ReadarrServer readarrServerOf(Object? status) {
  final author = status is Map ? status['packageAuthor'] : null;
  return author is String && author.toLowerCase().contains('pennydreadful')
      ? ReadarrServer.bookshelf
      : ReadarrServer.readarr;
}
