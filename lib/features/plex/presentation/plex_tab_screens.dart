import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/capability/connection_capability.dart';
import 'package:cupola/core/lifecycle/page_activity.dart';
import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/utils/string_utils.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/jellyfin/presentation/jellyfin_admin_placeholder.dart';
import 'package:cupola/features/plex/data/plex_client.dart';
import 'package:cupola/features/plex/domain/models/plex_models.dart';
import 'package:cupola/features/plex/presentation/plex_activity_history.dart';
import 'package:cupola/features/plex/presentation/plex_capability.dart';
import 'package:cupola/features/plex/presentation/plex_provider.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/services/domain/services_semantics.dart';
import 'package:cupola/features/services/presentation/service_tab_well.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/stream/domain/stream_view.dart';
import 'package:cupola/features/stream/presentation/stream_activity_provider.dart';
import 'package:cupola/features/stream/presentation/stream_connection_provider.dart';
import 'package:cupola/features/stream/presentation/stream_watching.dart';
import 'package:cupola/features/stream/presentation/widgets/stream_now_playing_section.dart';
import 'package:cupola/features/stream/presentation/widgets/stream_playlist_row.dart';
import 'package:cupola/features/stream/presentation/widgets/stream_tab_views.dart';
import 'package:cupola/features/tracearr/presentation/tracearr_navigation.dart';
import 'package:cupola/features/tracearr/presentation/tracearr_person_provider.dart';

/// What is happening on the Plex server, in two views behind one pill: **Now**,
/// who is playing and what the household is partway through, and **History**,
/// what the server recorded a section a day.
///
/// The pill is [SelectionPills], the row Bazarr's History/Blacklist tab uses and
/// the one Jellyfin's and Emby's Activity tabs draw: one tab, two readings of
/// it, no second destination.
///
/// The playback tab was spelled `activities` on Plex until the three servers
/// shared one word for it: Activity. The old spelling, query included, still
/// redirects here.
///
/// [instanceId] is the connection to read (`?i=`); null, or one that is not a
/// Plex connection, reads the active one.
class PlexActivityScreen extends ConsumerWidget {
  const PlexActivityScreen({super.key, this.topPadding = 0, this.instanceId});

  final double topPadding;
  final String? instanceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!_isConfigured(ref)) return _notConfigured();
    return _PlexActivityBody(
      topPadding: topPadding,
      instanceId: streamInstanceOf(
        ref,
        ServiceKey.plex,
        instanceId,
        pinned: false,
      ),
    );
  }
}

/// The Activity tab's two views on Plex.
enum _PlexActivityView {
  now('Now'),
  history('History');

  const _PlexActivityView(this.label);

  final String label;
}

class _PlexActivityBody extends ConsumerStatefulWidget {
  const _PlexActivityBody({required this.topPadding, required this.instanceId});

  final double topPadding;
  final String instanceId;

  @override
  ConsumerState<_PlexActivityBody> createState() => _PlexActivityBodyState();
}

class _PlexActivityBodyState extends ConsumerState<_PlexActivityBody> {
  _PlexActivityView _view = _PlexActivityView.now;

  @override
  Widget build(BuildContext context) {
    // The host's two bands and the status bar the upper one consumes: this
    // page has no `SafeArea` and no app bar to take the inset off first.
    final top = widget.topPadding + MediaQuery.paddingOf(context).top;
    final well = ServiceTabWell.insetOf(context);
    return AmbientScaffold(
      accent: ServiceKey.plex.accent,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: top),
          // The pill stands outside the views' states: a History that did not
          // answer still offers Now, and a dark server still offers the log its
          // own read may answer.
          SelectionPills<_PlexActivityView>(
            values: _PlexActivityView.values,
            selected: _view,
            labelBuilder: (value) => value.label,
            onSelected: (value) => setState(() => _view = value),
            padding: EdgeInsets.fromLTRB(
              AppSpacing.gutter + well,
              0,
              AppSpacing.gutter + well,
              AppSpacing.m,
            ),
          ),
          Expanded(
            child: switch (_view) {
              _PlexActivityView.now => _PlexNow(instanceId: widget.instanceId),
              _PlexActivityView.history => PlexActivityHistory(
                instanceId: widget.instanceId,
              ),
            },
          ),
        ],
      ),
    );
  }
}

/// Who is playing now, then On deck and what was added, whole.
class _PlexNow extends ConsumerWidget {
  const _PlexNow({required this.instanceId});

  final String instanceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const service = ServiceKey.plex;
    final connection = (service: service, instanceId: instanceId);
    ref.watchWhileLive(context, streamSessionsPollProvider(connection));
    final sessions = ref.watch(streamSessionsForProvider(connection));
    // A refusal that turns out to be a shared account's token is Now
    // playing's to say, in blue, and so is the moment before the probe has
    // said: the view is not offline.
    if (sessions.hasError &&
        !sessions.hasValue &&
        plexSessionsRefusal(
              ref,
              instanceId.isEmpty
                  ? capabilityConnectionId(ref, service)
                  : instanceId,
              sessions.error,
            ) ==
            PlexSessionsRefusal.failure) {
      return ServiceOfflineState.failure(
        service: service,
        instanceId: instanceId,
        error: sessions.error!,
        onRetry: () => refreshStreamSessions(ref, service, instanceId),
      );
    }
    final shelves = streamWatchingShelvesOf(service);
    return RefreshIndicator(
      onRefresh: () async {
        refreshStreamSessions(ref, service, instanceId);
        for (final shelf in shelves) {
          ref.invalidate(
            streamWatchingProvider((
              service: service,
              instanceId: instanceId,
              shelf: shelf,
            )),
          );
        }
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          ServiceTabWell.insetOf(context),
          AppSpacing.l,
          ServiceTabWell.insetOf(context),
          FloatingNavBarMetrics.getScrollViewBottomPadding(context),
        ),
        children: [
          StreamNowPlayingSection(
            service: service,
            instanceId: instanceId,
            sessions: sessions,
          ),
          // On deck and what was added, whole: Plex's on deck lived on a tab
          // of its own, and is here now beside who is watching (decision
          // `P-stream-library-browse`).
          for (final shelf in shelves) ...[
            const SizedBox(height: AppSpacing.gutter),
            StreamWatchingSection(
              service: service,
              instanceId: instanceId,
              shelf: shelf,
            ),
          ],
        ],
      ),
    );
  }
}

class PlexDevicesScreen extends ConsumerWidget {
  const PlexDevicesScreen({super.key, this.topPadding = 0, this.instanceId});

  final double topPadding;
  final String? instanceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!_isConfigured(ref)) return _notConfigured();
    final connection = streamInstanceOf(
      ref,
      ServiceKey.plex,
      instanceId,
      pinned: false,
    );
    return ServiceListPage<PlexDevice>(
      service: ServiceKey.plex,
      instanceId: connection,
      topPadding: topPadding,
      value: ref.watch(plexDevicesForProvider(connection)),
      serviceName: 'Plex devices',
      emptyIcon: Symbols.devices_other_rounded,
      emptyTitle: 'No devices',
      emptyMessage: 'Plex returned no authorized devices.',
      onRetry: () {
        ref.invalidate(plexDevicesForProvider(connection));
        ref.invalidate(plexDevicesProvider);
      },
      summary: (devices) => countLabel(devices.length, 'device'),
      rowBuilder: (device) => _DeviceRow(device: device),
    );
  }
}

/// Read-only Home accounts from Plex's `/accounts` (the OpenAPI path of the
/// same name, an admin token), drawn like Jellyfin's Users.
///
/// A 401 or 403 here is the token not being an administrator's (Plex spells a
/// missing scope the same way as a bad token), so it reads as the calm
/// "needs an administrator" note Jellyfin's Users draws, not as a fault: a
/// control that could only fail is a promise Cupola cannot keep.
///
/// A real server's answer carries Plex's own nameless system placeholders
/// beside its people, and the parser drops them (`plexAccountsFromJson`), so
/// this list counts persons only and an all-placeholder answer is the empty
/// state, never a fault. The row draws the name and, when a language code's
/// meaning is certain, the audio and subtitle preferences in words; the
/// capture's `thumb` is empty on every row, which draws the person glyph.
class PlexUsersScreen extends ConsumerWidget {
  const PlexUsersScreen({super.key, this.topPadding = 0, this.instanceId});

  final double topPadding;

  /// The `?i=` of the location the tab was built for; null reads the lens.
  final String? instanceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!_isConfigured(ref)) return _notConfigured();
    final connection = streamInstanceOf(
      ref,
      ServiceKey.plex,
      instanceId,
      pinned: false,
    );
    final value = ref.watch(plexAccountsForProvider(connection));
    if (_refusesAdministrator(value)) {
      return AmbientScaffold(
        accent: ServiceKey.plex.accent,
        body: JellyfinAdminPlaceholder(
          service: ServiceKey.plex,
          what: 'users',
          topPadding: topPadding + MediaQuery.paddingOf(context).top,
          connectionId: streamConnectionIdOf(ref, ServiceKey.plex, connection),
        ),
      );
    }
    return ServiceListPage<PlexAccount>(
      service: ServiceKey.plex,
      instanceId: connection,
      topPadding: topPadding,
      value: value,
      serviceName: 'Plex accounts',
      emptyIcon: Symbols.people_rounded,
      emptyTitle: 'No accounts',
      emptyMessage: 'Plex returned no Home accounts.',
      onRetry: () {
        ref.invalidate(plexAccountsForProvider(connection));
        ref.invalidate(plexAccountsProvider);
      },
      summary: (accounts) => countLabel(accounts.length, 'account'),
      rowBuilder: (account) =>
          _AccountRow(account: account, instanceId: connection),
    );
  }
}

/// Read-only Butler jobs from Plex's `/butler` (the OpenAPI path of the same
/// name, admin token), drawn like Jellyfin's Tasks.
///
/// `Run now` is not drawn, for the reason Jellyfin's Tasks draws none: the
/// sibling's contract is read-only, and `POST /butler/{butlerTask}` exists in
/// the spec without a confirmation or failure copy this app has ever shown.
/// The task's `name` is the key that write takes and is never printed.
///
/// The same administrator refusal as Users: `/butler` is an admin read too.
class PlexTasksScreen extends ConsumerWidget {
  const PlexTasksScreen({super.key, this.topPadding = 0, this.instanceId});

  final double topPadding;
  final String? instanceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!_isConfigured(ref)) return _notConfigured();
    final connection = streamInstanceOf(
      ref,
      ServiceKey.plex,
      instanceId,
      pinned: false,
    );
    final value = ref.watch(plexButlerTasksForProvider(connection));
    if (_refusesAdministrator(value)) {
      return AmbientScaffold(
        accent: ServiceKey.plex.accent,
        body: JellyfinAdminPlaceholder(
          service: ServiceKey.plex,
          what: 'scheduled tasks',
          topPadding: topPadding + MediaQuery.paddingOf(context).top,
          connectionId: streamConnectionIdOf(ref, ServiceKey.plex, connection),
        ),
      );
    }
    return ServiceListPage<PlexButlerTask>(
      service: ServiceKey.plex,
      instanceId: connection,
      topPadding: topPadding,
      value: value,
      serviceName: 'Plex tasks',
      emptyIcon: Symbols.task_alt_rounded,
      emptyTitle: 'No maintenance tasks',
      emptyMessage: 'Plex returned no Butler tasks.',
      onRetry: () {
        ref.invalidate(plexButlerTasksForProvider(connection));
        ref.invalidate(plexButlerTasksProvider);
      },
      summary: _tasksSummary,
      rowBuilder: (task) => _ButlerTaskRow(task: task),
    );
  }
}

/// Whether a Plex read was refused for an administrator's scope: a 401 or a
/// 403, which the client already carries as [ServiceFailureReason.unauthorized]
/// (`classifyConnectionFailure` maps both). A gateway's 401 is not this: it
/// never reached Plex, and it carries its own reason.
bool _refusesAdministrator(AsyncValue<Object?> value) {
  final error = value.error;
  return !value.hasValue &&
      error is PlexException &&
      error.reason == ServiceFailureReason.unauthorized;
}

class _AccountRow extends ConsumerWidget {
  const _AccountRow({required this.account, required this.instanceId});

  final PlexAccount account;

  /// The connection whose name narrows a person Tracearr knows on two Plex
  /// servers to the one this row is about.
  final String instanceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = account.name.trim().isEmpty
        ? 'Unnamed account'
        : account.name.trim();
    // The way to the person's page in Tracearr, only where Tracearr is set up
    // and knows this account: the door the first report said a Plex had nowhere
    // to hold, now that it has a Users row.
    final person = _tracearrPerson(ref);
    // A Plex account carries a name and an id, and a role is not something the
    // server says: the row says the name, its language preferences in words
    // where a code's meaning is certain (never the raw code), and the one
    // word the list is ("local system accounts" in the spec), and nothing it
    // cannot support. Nameless system placeholders never reach this row (the
    // parser drops them), and the capture's empty thumb draws the person
    // glyph this row leads with.
    final audio = plexLanguageName(account.defaultAudioLanguage);
    final subtitles = plexLanguageName(account.defaultSubtitleLanguage);
    final detail = [
      if (audio != null) 'Audio in $audio',
      if (subtitles != null) 'Subtitles in $subtitles',
    ].join(dotSeparator);
    return ServiceRecordRow(
      icon: Symbols.person_rounded,
      tone: StatusTone.neutral,
      title: name,
      detail: detail,
      trailing: 'Account',
      footer: person == null ? null : const GenreChip(genre: 'In Tracearr'),
      semanticLabel: joinSpokenParts([
        name,
        'Account',
        spokenFromDotted(detail),
        person == null ? null : 'in Tracearr',
      ]),
      onTap: person == null ? null : () => openTracearrPerson(context, person),
      semanticHint: person == null ? null : 'opens the person in Tracearr',
    );
  }

  String? _tracearrPerson(WidgetRef ref) {
    final settings = ref.watch(currentSettingsProvider);
    if (!settings.isServiceConfigured(ServiceKey.tracearr)) return null;
    return ref
        .watch(
          tracearrPersonByAccountProvider((
            service: ServiceKey.plex,
            serverUserId: account.id,
            serverName: settings.connectionName(instanceId),
          )),
        )
        .value;
  }
}

class _ButlerTaskRow extends StatelessWidget {
  const _ButlerTaskRow({required this.task});

  final PlexButlerTask task;

  @override
  Widget build(BuildContext context) {
    final title = [
      task.title.trim(),
      task.name.trim(),
    ].firstWhere((value) => value.isNotEmpty, orElse: () => '');
    final name = title.isEmpty ? 'Unnamed task' : title;
    final description = task.description.trim();
    final detail = [
      if (description.isNotEmpty) description,
      if (task.scheduleRandomized) 'At a random time',
    ].join(dotSeparator);
    final schedule = _scheduleLabel(task);
    return ServiceRecordRow(
      icon: switch (task.enabled) {
        true => Symbols.schedule_rounded,
        false => Symbols.pause_rounded,
        null => Symbols.help_rounded,
      },
      tone: StatusTone.neutral,
      title: name,
      detail: detail,
      trailing: schedule,
      semanticLabel: joinSpokenParts([
        name,
        schedule,
        spokenFromDotted(detail),
      ]),
    );
  }

  /// The interval in the spec's own unit: **days** (`ButlerTask.interval`, "1
  /// is run every day, 7 is every week"), never seconds.
  static String _scheduleLabel(PlexButlerTask task) {
    if (task.enabled == false) return 'Off';
    if (task.enabled == null) return '—';
    final days = task.intervalDays;
    if (days == null || days <= 0) return '—';
    return days == 1 ? 'Every day' : 'Every $days days';
  }
}

String _tasksSummary(List<PlexButlerTask> tasks) {
  final off = tasks.where((task) => task.enabled == false).length;
  final suffix = off == 0 ? '' : '\u00A0· $off off';
  return '${countLabel(tasks.length, 'task')}$suffix';
}

/// Plex's playlists: the Libraries tab's second view, not a tab of its own.
///
/// The tab's views bar sits above the rooms (`StreamView`), and this is the
/// same tab at `?view=playlists`. The address playlists shipped under as a tab
/// still redirects here in one hop (`router.dart`).
///
/// Read-only, because the client has no write on `/playlists`: the empty state
/// names Plex itself rather than drawing a create control that could only fail.
class PlexPlaylistsScreen extends ConsumerWidget {
  const PlexPlaylistsScreen({
    super.key,
    this.topPadding = 0,
    this.instanceId,
    this.view = StreamView.playlists,
  });

  final double topPadding;
  final String? instanceId;

  /// Which of the Libraries tab's views the address named. The screen is that
  /// tab's Playlists view, so the bar it draws is the tab's, with this one
  /// selected.
  final StreamView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!_isConfigured(ref)) return _notConfigured();
    final connection = streamInstanceOf(
      ref,
      ServiceKey.plex,
      instanceId,
      pinned: false,
    );
    return ServiceListPage<PlexPlaylist>(
      service: ServiceKey.plex,
      instanceId: connection,
      topPadding: topPadding,
      header: StreamTabViews(
        service: ServiceKey.plex,
        tab: ServiceTab.libraries,
        view: view,
        instanceId: connection,
      ),
      value: ref.watch(plexPlaylistsForProvider(connection)),
      serviceName: 'Plex playlists',
      emptyIcon: Symbols.playlist_play_rounded,
      emptyTitle: 'No playlists',
      emptyMessage: 'Create a Plex playlist to see it here.',
      onRetry: () {
        ref.invalidate(plexPlaylistsForProvider(connection));
        ref.invalidate(plexPlaylistsProvider);
      },
      summary: (playlists) => countLabel(playlists.length, 'playlist'),
      rowBuilder: (playlist) => StreamPlaylistRow(
        title: playlist.title,
        itemCount: playlist.itemCount,
        durationMs: playlist.durationMs,
        mediaLabel: playlist.playlistType.trim().isEmpty
            ? null
            : playlist.playlistType.trim(),
        smart: playlist.smart,
        // The one date this endpoint carries; absent reads as such rather than
        // as a silence, because the row is the only place it can be said.
        updatedNote: playlist.updatedAt == null
            ? 'Updated unavailable'
            : 'Updated ${formatRelativeDateTime(playlist.updatedAt!)}',
        onTap: playlist.ratingKey.isEmpty
            ? null
            : () => context.push(
                ServiceRoutes.streamPlaylist(
                  ServiceKey.plex,
                  playlist.ratingKey,
                  title: playlist.title,
                  instanceId: connection,
                ),
              ),
      ),
    );
  }
}

bool _isConfigured(WidgetRef ref) =>
    ref.watch(currentSettingsProvider).isServiceConfigured(ServiceKey.plex);

Widget _notConfigured() => NotConfiguredPlaceholder.forService(ServiceKey.plex);

class _DeviceRow extends StatelessWidget {
  const _DeviceRow({required this.device});

  final PlexDevice device;

  @override
  Widget build(BuildContext context) {
    final name = device.name.trim().isEmpty ? 'Unnamed device' : device.name;
    final product = device.product.trim().isEmpty
        ? 'Client unavailable'
        : device.product.trim();
    final platform = device.platform.trim().isEmpty
        ? 'Platform unavailable'
        : device.platform.trim();
    final lastSeen = device.lastSeenAt == null
        ? 'Last seen unavailable'
        : 'Last seen ${formatRelativeDateTime(device.lastSeenAt!)}';
    final provides = device.provides.isEmpty
        ? 'Capabilities unavailable'
        : device.provides.join(', ');
    return ServiceRecordRow(
      icon: Symbols.devices_other_rounded,
      tone: StatusTone.neutral,
      title: name,
      detail: '$product\u00A0· $platform\u00A0· $lastSeen',
      trailing: device.provides.isEmpty
          ? '—'
          : device.provides.join(dotSeparator),
      semanticLabel: '$name, $product, $platform, $provides, $lastSeen',
    );
  }
}
