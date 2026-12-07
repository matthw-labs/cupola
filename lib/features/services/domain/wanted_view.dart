/// Which list the Wanted tab opens on, read from its `?view=` query.
///
/// A door that names a view (the cutoff row, the missing rows) puts it in the
/// location, so the tab opens on what the row names. An unknown or absent view
/// is the first list, Missing, as the tab has always opened.
enum WantedView {
  missing,
  cutoff;

  /// The spelling in a location's query (`?view=cutoff`).
  String get query => name;

  /// The view a query names, or null for an absent or unknown one.
  static WantedView? fromQuery(String? value) => switch (value) {
    'missing' => WantedView.missing,
    'cutoff' => WantedView.cutoff,
    _ => null,
  };
}
