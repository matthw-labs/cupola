/// The media page's "On your server" rows and the operator's sections under
/// them: files, copy controls, subtitles and history. Split from
/// `media_page.dart`.
library;

import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/features/media/domain/quality_words.dart';
import 'package:cupola/features/media/domain/media_reading.dart';
import 'package:cupola/features/media/domain/media_copies.dart';
import 'package:cupola/core/utils/byte_format.dart';
import 'package:cupola/core/models/arr_media_file.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/widgets/failure_remedy.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/bazarr/presentation/widgets/bazarr_detail_sections.dart';
import 'package:cupola/features/media/domain/media_row_view.dart';
import 'package:cupola/features/media/domain/media_rows.dart';
import 'package:cupola/features/movies/data/radarr_service.dart';
import 'package:cupola/features/movies/domain/models/radarr_movie.dart';
import 'package:cupola/features/media/presentation/media_parts.dart';
import 'package:cupola/features/import/presentation/manual_import_routes.dart';
import 'package:cupola/features/media/presentation/media_sources_provider.dart';
import 'package:cupola/features/media/presentation/media_manage_parts.dart';
import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';

/// One row of "On your server", in the shape its case takes
/// ([MediaRowShape]): the connection on the left, a fixed 92; what it holds;
/// on the right the state, or the row's one way forward. A row with a way
/// forward is tapped whole, and speaks one sentence.
class MediaPageServerRow extends StatelessWidget {
  const MediaPageServerRow(this.view, {super.key, this.onTap});

  final MediaRowView view;

  /// The row's one way forward ([MediaRowView.way]).
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    final stacked = mediaStacked(context);
    final content = Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.row),
      child: view.shape == MediaRowShape.notSetUp
          ? _notSetUp(room, stacked: stacked)
          : _reading(context, room, stacked: stacked),
    );
    final onTap = this.onTap;
    // A fault reads as one sentence, and its remedy is a button of its own:
    // the one amber fill.
    if (view.shape == MediaRowShape.fault) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            label: [view.name, view.state, view.detail].join('. '),
            excludeSemantics: true,
            child: content,
          ),
          if (view.action case final action?)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.row),
              child: FilledButton(
                onPressed: onTap,
                style: remedyFillStyle(context),
                child: Text(action),
              ),
            ),
        ],
      );
    }
    if (onTap == null) {
      return Semantics(
        container: true,
        label: view.spoken,
        excludeSemantics: true,
        child: content,
      );
    }
    return PressableScale(
      onTap: onTap,
      semanticLabel: view.spoken,
      excludeChildSemantics: true,
      child: content,
    );
  }

  /// Case a, dimmed and still the way in: the name, `Not
  /// set up` and what it would bring, and the pill that names the service.
  Widget _notSetUp(CupolaRoom room, {required bool stacked}) {
    final name = Text(
      view.name,
      style: AppType.row.copyWith(color: room.ink.withValues(alpha: 0.55)),
    );
    final state = Text(
      view.state,
      style: AppType.meta
          .weight(FontWeight.w600)
          .copyWith(color: room.inkSecondary.withValues(alpha: 0.72)),
    );
    final reason = Text(
      view.detail,
      style: AppType.caption
          .weight(FontWeight.w400)
          .copyWith(color: room.inkTertiary),
    );
    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          name,
          state,
          if (view.detail.isNotEmpty) reason,
          if (view.action case final action?) ...[
            const SizedBox(height: AppSpacing.m),
            _SetUpPill(action),
          ],
        ],
      );
    }
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  SizedBox(width: 92, child: name),
                  const SizedBox(width: AppSpacing.row),
                  Expanded(child: state),
                ],
              ),
              if (view.detail.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.x2s),
                reason,
              ],
            ],
          ),
        ),
        if (view.action case final action?) ...[
          const SizedBox(width: AppSpacing.row),
          _SetUpPill(action),
        ],
      ],
    );
  }

  Widget _reading(
    BuildContext context,
    CupolaRoom room, {
    required bool stacked,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final tone = statusToneColor(scheme, view.tone, surface: room.ground);
    final waiting = view.state.isEmpty;
    final secondary = AppType.meta
        .weight(FontWeight.w400)
        .copyWith(color: room.inkTertiary);
    final stateStyle = AppType.meta
        .weight(FontWeight.w600)
        .copyWith(color: room.inkSecondary);

    Widget state() => ConstrainedBox(
      // The state takes its own width, up to a third of the row: the detail
      // gets the rest, and a long state wraps inside its own column.
      constraints: const BoxConstraints(maxWidth: 150),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: view.hollow ? null : tone,
              border: view.hollow
                  ? Border.all(color: room.inkSecondary, width: 1.5)
                  : null,
            ),
          ),
          const SizedBox(width: AppSpacing.s),
          Flexible(child: Text(view.state, style: stateStyle)),
        ],
      ),
    );

    final middle = switch (view.shape) {
      _ when waiting => const Align(
        alignment: Alignment.centerLeft,
        child: ShimmerPlaceholder(width: 120, height: 12),
      ),
      MediaRowShape.failed => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(view.state, style: stateStyle.copyWith(color: tone)),
          if (view.detail.isNotEmpty) Text(view.detail, style: secondary),
        ],
      ),
      MediaRowShape.fault => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                // On the first line's centre.
                padding: const EdgeInsets.only(top: AppSpacing.s),
                child: Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: tone,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.s),
              Expanded(
                child: Text(
                  view.state,
                  style: stateStyle.copyWith(color: tone),
                ),
              ),
            ],
          ),
          if (view.detail.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(view.detail, style: secondary),
          ],
        ],
      ),
      _ => Text(view.detail, style: secondary),
    };

    final trailing = switch (view.shape) {
      _ when waiting => null,
      MediaRowShape.fault => null,
      MediaRowShape.failed => Text(
        view.action ?? '',
        style: AppType.label.copyWith(color: room.ink),
      ),
      _ => state(),
    };

    final name = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(view.name, style: AppType.row.copyWith(color: room.ink)),
        if (view.via case final via?)
          Text(via, style: AppType.caption.copyWith(color: room.inkTertiary)),
      ],
    );
    // The quiet way to a server or a copy the household does not have yet.
    final add =
        (view.shape == MediaRowShape.claim ||
                view.way == MediaRowWay.addCopy) &&
            view.action != null
        ? Padding(
            padding: const EdgeInsets.only(top: AppSpacing.m),
            child: Row(
              children: [
                Icon(
                  Symbols.add_rounded,
                  size: DesignTokens.sizeIconS,
                  color: room.ink,
                ),
                const SizedBox(width: AppSpacing.s),
                Expanded(
                  child: Text(
                    view.action!,
                    style: AppType.label.copyWith(color: room.ink),
                  ),
                ),
              ],
            ),
          )
        : null;
    // At a large reading size each part takes the whole width, one under
    // the other: the name, what it holds, its state or its way forward.
    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          name,
          if (waiting ||
              view.detail.isNotEmpty ||
              view.shape == MediaRowShape.failed) ...[
            const SizedBox(height: AppSpacing.xs),
            middle,
          ],
          if (trailing != null) ...[
            const SizedBox(height: AppSpacing.xs),
            trailing,
          ],
          ?add,
        ],
      );
    }
    return Column(
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 36),
          child: Row(
            children: [
              SizedBox(width: 92, child: name),
              const SizedBox(width: AppSpacing.row),
              Expanded(child: middle),
              if (trailing != null) ...[
                const SizedBox(width: AppSpacing.row),
                trailing,
              ],
            ],
          ),
        ),
        ?add,
      ],
    );
  }
}

/// `+ Set up Seerr`: the quiet pill a row that is not set up ends with. The
/// row around it is the target; the pill names where it leads.
class _SetUpPill extends StatelessWidget {
  const _SetUpPill(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    final ink = room.inkSecondary.withValues(alpha: 0.8);
    return Container(
      constraints: const BoxConstraints(minHeight: 36),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.row),
      decoration: ShapeDecoration(
        color: room.fillControl,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(AppRadius.chip),
          side: BorderSide(color: room.edge),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Symbols.add_rounded, size: DesignTokens.sizeIconS, color: ink),
          const SizedBox(width: AppSpacing.xs),
          Text(
            label,
            style: AppType.meta.weight(FontWeight.w600).copyWith(color: ink),
          ),
        ],
      ),
    );
  }
}

/// Files & quality, open: every copy under its connection's name, its file
/// as the service records it, or the row a copy with nothing on disk keeps.
class MediaPageFiles extends StatelessWidget {
  const MediaPageFiles({
    super.key,
    required this.rows,
    required this.settings,
    required this.onChanged,
  });

  final List<MediaRow> rows;
  final SettingsModel settings;

  /// Told after a copy's profile or monitoring changed.
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    final copies = [
      for (final row in rows)
        if (row case MediaConnectionRow(
          :final connection,
          reading: MediaReadingAnswered(:final answer),
        ))
          if (answer.value case MediaRadarrCopy(:final movie?))
            (
              connection: connection,
              movie: movie,
              file: movie.movieFile,
              folder: movie.path,
            ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final copy in copies) ...[
          Padding(
            padding: const EdgeInsets.only(
              top: AppSpacing.m,
              bottom: AppSpacing.xs,
            ),
            child: Text(
              [
                settings.connectionTitle(
                  copy.connection.id,
                  copy.connection.service,
                ),
                if (copy.file?.qualityName case final quality?
                    when quality.isNotEmpty)
                  qualityWords(quality),
                if (copy.file?.size case final size? when size > 0)
                  formatBytes(size),
              ].join(dotSeparator),
              style: AppType.label.copyWith(color: room.inkSecondary),
            ),
          ),
          switch (copy.file) {
            ArrMediaFile(:final fileName?) => FileInfoSection.file(
              fileName: fileName,
              releasedAs: copy.file!.releasedAs,
              path: copy.folder,
            ),
            _ => const FileInfoSection.missing(),
          },
          _CopyControls(
            connection: copy.connection,
            name: settings.connectionTitle(
              copy.connection.id,
              copy.connection.service,
            ),
            movie: copy.movie,
            onChanged: onChanged,
          ),
        ],
      ],
    );
  }
}

/// What a copy's arr does about it, edited where it is read: its quality
/// profile and whether it is monitored, in the words the add sheet uses.
/// A change shows at once and is written to the arr; [onChanged] then reads
/// the copy again, and a write that failed puts the old value back.
class _CopyControls extends ConsumerStatefulWidget {
  const _CopyControls({
    required this.connection,
    required this.name,
    required this.movie,
    required this.onChanged,
  });

  final ServiceInstance connection;
  final String name;
  final RadarrMovie movie;
  final VoidCallback onChanged;

  @override
  ConsumerState<_CopyControls> createState() => _CopyControlsState();
}

class _CopyControlsState extends ConsumerState<_CopyControls> {
  /// What the user chose, until the copy read again says so.
  int? _profileId;
  bool? _monitored;

  @override
  void didUpdateWidget(_CopyControls old) {
    super.didUpdateWidget(old);
    if (old.movie != widget.movie) {
      _profileId = null;
      _monitored = null;
    }
  }

  Future<void> _write(
    Future<void> Function() write,
    VoidCallback undo,
    String failure,
  ) async {
    try {
      await write();
      widget.onChanged();
    } catch (error) {
      if (!mounted) return;
      setState(undo);
      SnackBarHelper.error(context, failure, detail: error);
    }
  }

  Future<void> _pickProfile(Map<int, String> profiles, int current) async {
    final picked = await showMediaValueSheet<int>(
      context,
      title: 'Quality profile',
      value: current,
      currentLabel: profiles[current] ?? '',
      options: [
        for (final MapEntry(:key, :value) in profiles.entries)
          MediaDetailValueOption(value: key, label: value),
      ],
    );
    if (picked == null || picked.value == current || !mounted) return;
    setState(() => _profileId = picked.value);
    await _write(
      () => ref
          .read(radarrServiceForProvider(widget.connection.id))
          .updateMovieProfile(widget.movie.id, picked.value),
      () => _profileId = null,
      'Could not change the profile in ${widget.name}',
    );
  }

  Future<void> _setMonitored(bool value) async {
    setState(() => _monitored = value);
    await _write(
      () => ref
          .read(radarrServiceForProvider(widget.connection.id))
          .updateMovieMonitored(widget.movie.id, value),
      () => _monitored = null,
      value
          ? 'Could not monitor it in ${widget.name}'
          : 'Could not stop monitoring it in ${widget.name}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    final profiles =
        ref.watch(mediaRadarrProfilesProvider(widget.connection.id)).value ??
        const <int, String>{};
    final profileId = _profileId ?? widget.movie.qualityProfileId;
    final profile = profiles[profileId];
    final monitored = _monitored ?? widget.movie.monitored;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Unnamed until Radarr has said what its profiles are called.
        if (profile != null)
          MediaValueRow(
            label: 'Quality profile',
            value: Text(
              profile,
              textAlign: TextAlign.end,
              style: AppType.meta.copyWith(color: room.inkSecondary),
            ),
            onTap: profiles.length > 1 && profileId != null
                ? () => _pickProfile(profiles, profileId)
                : null,
          ),
        MediaSwitchRow(
          label: 'Monitor',
          detail: monitored
              ? 'Grabs it and upgrades it to ${profile ?? 'its profile'}'
              : '${widget.name} lists it and never looks for it',
          value: monitored,
          onChanged: _setMonitored,
        ),
        // A file the user already has, on this copy's server: the wizard is
        // bound to this connection, so it lands in this copy's library.
        MediaLinkRow(
          label: 'Import a file',
          detail: 'From a folder on the server',
          onTap: () async {
            await context.push(
              manualImportLocation(
                manualImportBrowsePath,
                ServiceKey.radarr,
                targetId: widget.movie.id,
                instanceId: widget.connection.id,
              ),
            );
            widget.onChanged();
          },
        ),
      ],
    );
  }
}

/// Subtitles, open: each Bazarr's languages for the movie, the ones on disk
/// and the ones it is still looking for.
class MediaPageSubtitles extends StatelessWidget {
  const MediaPageSubtitles({
    super.key,
    required this.rows,
    required this.settings,
  });

  final List<MediaRow> rows;
  final SettingsModel settings;

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    final copies = [
      for (final row in rows)
        if (row case MediaConnectionRow(
          :final connection,
          reading: MediaReadingAnswered(:final answer),
        ))
          if (answer.value case MediaBazarrCopy(:final movie?))
            (connection: connection, movie: movie),
    ];
    Widget label(String text) => Padding(
      padding: const EdgeInsets.only(top: AppSpacing.m, bottom: AppSpacing.s),
      child: Text(
        text,
        style: AppType.label.copyWith(color: room.inkSecondary),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final copy in copies) ...[
          if (copies.length > 1)
            label(
              settings.connectionTitle(
                copy.connection.id,
                copy.connection.service,
              ),
            ),
          if (copy.movie.presentLanguages.isNotEmpty) ...[
            label('On disk'),
            BazarrSubtitleLanguageWrap(languages: copy.movie.presentLanguages),
          ],
          if (copy.movie.missingLanguages.isNotEmpty) ...[
            label('Wanted'),
            BazarrSubtitleLanguageWrap(languages: copy.movie.missingLanguages),
          ],
        ],
      ],
    );
  }
}

/// History, open: each Radarr copy's own events, newest first, read when the
/// section opens.
class MediaPageHistory extends ConsumerWidget {
  const MediaPageHistory({
    super.key,
    required this.rows,
    required this.settings,
  });

  final List<MediaRow> rows;
  final SettingsModel settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final room = CupolaRoom.of(context);
    final scheme = Theme.of(context).colorScheme;
    final copies = [
      for (final row in rows)
        if (row case MediaConnectionRow(
          :final connection,
          reading: MediaReadingAnswered(:final answer),
        ))
          if (answer.value case MediaRadarrCopy(:final movie?))
            (connection: connection, movieId: movie.id),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final copy in copies) ...[
          Padding(
            padding: const EdgeInsets.only(
              top: AppSpacing.m,
              bottom: AppSpacing.xs,
            ),
            child: Text(
              settings.connectionTitle(
                copy.connection.id,
                copy.connection.service,
              ),
              style: AppType.label.copyWith(color: room.inkSecondary),
            ),
          ),
          switch (ref.watch(
            mediaRadarrHistoryProvider((
              connectionId: copy.connection.id,
              movieId: copy.movieId,
            )),
          )) {
            AsyncValue(:final value?) when value.isEmpty => Text(
              'Nothing in its history yet',
              style: AppType.meta.copyWith(color: room.inkTertiary),
            ),
            AsyncValue(:final value?) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final record in value.take(8))
                  MediaHistoryLine(record: record, scheme: scheme),
              ],
            ),
            AsyncValue(:final error?) => InlineErrorRetry(
              message: 'Could not read the history',
              error: error,
              service: copy.connection.service,
              instanceId: copy.connection.id,
              onRetry: () => ref.invalidate(
                mediaRadarrHistoryProvider((
                  connectionId: copy.connection.id,
                  movieId: copy.movieId,
                )),
              ),
            ),
            _ => const ShimmerPlaceholder(height: 36),
          },
        ],
      ],
    );
  }
}
