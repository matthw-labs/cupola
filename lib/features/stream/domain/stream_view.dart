import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// A view inside one of a media server's tabs: the Libraries tab holds two
/// (Libraries, Playlists) on every server.
///
/// A view is a query value of its tab's root (`?view=playlists`), exactly as a
/// TrueNAS view is (`TrueNasView`): the tab bar's views and a deep link to one
/// are one address each, and the tab's first view is the tab root alone. The
/// word Playlists has one home here rather than a `ServiceTab` of its own,
/// because it is no longer a tab of anybody's bar.
enum StreamView {
  libraries(ServiceTab.libraries, 'Libraries'),
  playlists(ServiceTab.libraries, 'Playlists');

  const StreamView(this.tab, this.label);

  /// The tab this view is a view of.
  final ServiceTab tab;

  /// The word the tab's views bar prints.
  final String label;

  /// Whether [service] answers this view.
  ///
  /// Both views on all three: Plex reads `/playlists`, and Jellyfin and Emby
  /// read `GET /Items?includeItemTypes=Playlist` (Jellyfin's OpenAPI, `paths.
  /// /Items`), so no server has a Libraries tab of one view.
  bool appliesTo(ServiceKey service) => service.isMediaServer;

  /// The views of [tab] on [service], in the order its bar shows them. Empty
  /// for a tab with no views of its own.
  static List<StreamView> of(ServiceTab tab, ServiceKey service) => [
    for (final view in values)
      if (view.tab == tab && view.appliesTo(service)) view,
  ];

  /// The view a `view=` query names, or the tab's first view when the query is
  /// absent or unknown. Null for a tab with no views.
  static StreamView? fromQuery(
    ServiceTab tab,
    String? value,
    ServiceKey service,
  ) {
    final views = of(tab, service);
    if (views.isEmpty) return null;
    for (final view in views) {
      if (view.name == value) return view;
    }
    return views.first;
  }

  /// The address of this view: its tab's root, `?view=<name>` for any view but
  /// the tab's first, and the connection (`?i=`) the page was opened on.
  String location(ServiceKey service, {String? instanceId}) {
    final root = Uri.parse(
      '${ServiceRoutes.forService(service)}/${tab.segment}',
    );
    final named = of(tab, service).first != this;
    final query = <String, String>{
      if (named) 'view': name,
      if (instanceId != null && instanceId.isNotEmpty) 'i': instanceId,
    };
    return query.isEmpty
        ? root.toString()
        : root.replace(queryParameters: query).toString();
  }
}
