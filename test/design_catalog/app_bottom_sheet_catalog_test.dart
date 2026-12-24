@Tags(['catalog'])
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/sheet_utils.dart';
import 'package:cupola/core/widgets/app_bottom_sheet.dart';
import 'package:cupola/core/widgets/media_value_sheet.dart';
import 'package:cupola/features/opened/domain/opened_item.dart';
import 'package:cupola/features/opened/presentation/add_to_sheet.dart';
import 'package:cupola/features/opened/presentation/opened_item_host.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';
import 'package:cupola/features/stream/domain/stream_players.dart';
import 'package:cupola/features/stream/presentation/play_with.dart';

import 'catalog.dart';

/// The sheet as it stands open: the page under the modal barrier, and the
/// panel risen from the bottom edge. An open sheet is a route of its own and
/// paints above the page, so the scene draws the same panel in place.
Widget _open(Widget sheet, {double maxWidth = double.infinity}) => Builder(
  builder: (context) => Stack(
    fit: StackFit.expand,
    children: [
      ColoredBox(color: Theme.of(context).colorScheme.surface),
      // `showModalBottomSheet`'s default barrier.
      const ColoredBox(color: Colors.black54),
      Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: sheet,
        ),
      ),
    ],
  ),
);

/// The sheet `playWith` opens for a title of [service]: one row per player the
/// server has, the browser last, as the phone offers them.
Widget _playWith(ServiceKey service) => AppBottomSheet(
  title: 'Play with',
  subtitle: 'Sintel',
  showClose: true,
  child: PlayWithSheet(
    players: StreamPlayer.of(service),
    serviceTitle: service.title,
  ),
);

ServiceInstance _client(ServiceKey service, [String label = '']) =>
    ServiceInstance(
      id: '${service.name}$label',
      service: service,
      label: label,
      url: 'http://${service.name}.home.arpa',
      username: 'cupola',
      credential: 'secret',
    );

/// Where a torrent the system opened Cupola with goes, over [clients]: what
/// `OpenedItemHost` asks when the answer is not the only one there is.
Widget _addTo(List<ServiceInstance> clients) => ProviderScope(
  overrides: [
    currentSettingsProvider.overrideWithValue(
      SettingsModel(instances: clients),
    ),
  ],
  child: AppBottomSheet(
    title: addToTitle(DownloadKind.torrent),
    subtitle: clients.isEmpty ? nothingToAddTo(DownloadKind.torrent) : 'Sintel',
    icon: Symbols.add_link_rounded,
    child: const AddToSheet(kind: DownloadKind.torrent),
  ),
);

const _profiles = ['Any', 'HD-720p', 'HD-1080p', 'Ultra-HD'];

Widget _qualityPicker() => AppBottomSheet(
  title: 'Quality profile',
  subtitle: 'Currently HD-1080p',
  icon: Symbols.tune_rounded,
  accent: ServiceKey.radarr.accent,
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final profile in _profiles)
        MediaValueOptionRow(
          label: profile,
          isSelected: profile == 'HD-1080p',
          accent: ServiceKey.radarr.accent,
          onTap: () {},
        ),
    ],
  ),
);

/// qBittorrent's Add torrent form, as the caller builds it. [link] and [name]
/// are a magnet link the system opened Cupola with.
Widget _addTorrent({String? link, String? name}) => AppBottomSheet(
  title: 'Add torrent',
  subtitle: name,
  icon: Symbols.add_link_rounded,
  accent: ServiceKey.qbittorrent.accent,
  bodyPadding: EdgeInsets.fromLTRB(
    AppSpacing.gutter,
    name == null ? 0 : AppSpacing.m,
    AppSpacing.gutter,
    AppSpacing.gutter,
  ),
  child: Builder(
    builder: (context) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          initialValue: link,
          decoration: const InputDecoration(
            labelText: 'Magnet / URL',
            hintText: 'magnet:?xt=urn:btih:...',
          ),
        ),
        const SizedBox(height: AppSpacing.l),
        OutlinedButton.icon(
          icon: const Icon(Symbols.attach_file_rounded, size: 18),
          label: const Text('Pick .torrent files'),
          onPressed: () {},
        ),
        const SizedBox(height: AppSpacing.l),
        const TextField(
          decoration: InputDecoration(labelText: 'Category (optional)'),
        ),
        const SizedBox(height: AppSpacing.l),
        const TextField(
          decoration: InputDecoration(labelText: 'Save path (optional)'),
        ),
        const SizedBox(height: AppSpacing.x2l),
        FilledButton(
          style: FilledButton.styleFrom(
            textStyle: Theme.of(
              context,
            ).textTheme.labelLarge!.weight(FontWeight.w600),
            minimumSize: const Size.fromHeight(46),
          ),
          onPressed: () {},
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Symbols.add_rounded, size: 18),
              SizedBox(width: 8),
              Text('Add torrent'),
            ],
          ),
        ),
      ],
    ),
  ),
);

/// A long form on the draggable frame, and the keyboard rising once it
/// stands: its first field is typed in.
class _Typing extends StatefulWidget {
  const _Typing();

  @override
  State<_Typing> createState() => _TypingState();
}

class _TypingState extends State<_Typing> {
  var _keyboard = 0.0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _keyboard = 328);
    });
  }

  @override
  Widget build(BuildContext context) => MediaQuery(
    data: MediaQuery.of(
      context,
    ).copyWith(viewInsets: EdgeInsets.only(bottom: _keyboard)),
    child: Stack(
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 62),
          child: _open(
            DraggableSheetFrame(
              initialSize: 0.7,
              builder: (context, controller) => AppBottomSheet(
                title: 'New SMB share',
                accent: ServiceKey.truenas.accent,
                showClose: true,
                scrollController: controller,
                bodyPadding: EdgeInsets.zero,
                child: ListView(
                  controller: controller,
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.gutter,
                    AppSpacing.m,
                    AppSpacing.gutter,
                    AppSpacing.gutter,
                  ),
                  children: [
                    TextFormField(
                      initialValue: '/mnt/tank/media',
                      decoration: const InputDecoration(labelText: 'Path'),
                    ),
                    const SizedBox(height: AppSpacing.l),
                    for (final label in ['Share name', 'Comment']) ...[
                      TextField(decoration: InputDecoration(labelText: label)),
                      const SizedBox(height: AppSpacing.l),
                    ],
                    FilledButton(onPressed: () {}, child: const Text('Create')),
                  ],
                ),
              ),
            ),
          ),
        ),
        // The room the system's keyboard takes: it draws its own.
        Align(
          alignment: Alignment.bottomCenter,
          child: Container(
            height: _keyboard,
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            alignment: Alignment.center,
            child: const Text('Keyboard'),
          ),
        ),
      ],
    ),
  );
}

const _releases = [
  'Nosferatu.1922.1080p.BluRay.x264',
  'Nosferatu.1922.720p.BluRay.x264',
  'Nosferatu.1922.Restored.1080p.WEB-DL.H264',
  'Nosferatu.1922.2160p.UHD.BluRay.x265',
  'Nosferatu.1922.480p.DVDRip.XviD',
  'Nosferatu.1922.1080p.BluRay.FLAC.x264',
  'Nosferatu.1922.Tinted.720p.WEB.H264',
];

/// What `showScrollable` builds: the panel in draggable mode, its body the
/// caller's list on the sheet's own controller.
class _ScrollableSheet extends StatefulWidget {
  const _ScrollableSheet();

  @override
  State<_ScrollableSheet> createState() => _ScrollableSheetState();
}

class _ScrollableSheetState extends State<_ScrollableSheet> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    // `initialSize: 0.6` of an 812pt phone.
    height: 487,
    child: AppBottomSheet(
      title: 'Choose a release',
      subtitle: 'Nosferatu (1922)',
      icon: Symbols.manage_search_rounded,
      accent: ServiceKey.radarr.accent,
      showClose: true,
      bodyPadding: EdgeInsets.zero,
      scrollController: _controller,
      child: ListView(
        controller: _controller,
        padding: const EdgeInsets.only(bottom: AppSpacing.gutter),
        children: [
          for (final release in _releases)
            ListTile(
              title: Text(
                release,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: const Text('Indexer · 2.1 GB · 48 seeders'),
            ),
        ],
      ),
    ),
  );
}

/// The sheet where there is room: the theme's dialog over the room's scrim,
/// as `SheetUtils.showCupolaModalSheet` opens it, [width] wide and, for a
/// list, [tall] at its share of the window.
Widget _asDialog(
  Widget sheet, {
  double width = SheetUtils.formWidth,
  double? tall,
}) => Builder(
  builder: (context) => Stack(
    fit: StackFit.expand,
    children: [
      ColoredBox(color: Theme.of(context).colorScheme.surface),
      ColoredBox(color: CupolaRoom.of(context).scrim),
      Center(
        child: Dialog(
          insetPadding: const EdgeInsets.all(AppSpacing.x2l),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: width),
            child: SizedBox(
              height: tall,
              child: SheetInDialog(child: sheet),
            ),
          ),
        ),
      ),
    ],
  ),
);

CatalogScene _dialog(
  String caption,
  Widget sheet, {
  double width = SheetUtils.formWidth,
  double? tall,
  double height = 520,
  double textScale = 1,
}) => CatalogScene(
  caption,
  (_) => _asDialog(sheet, width: width, tall: tall),
  width: 880,
  height: height,
  platform: CatalogPlatform.desktop,
  textScale: textScale,
);

CatalogScene _scene(
  String caption,
  Widget Function() sheet, {
  double height = 420,
  double width = 390,
  CatalogPlatform platform = CatalogPlatform.phone,
  double maxWidth = double.infinity,
  double textScale = 1,
}) => CatalogScene(
  caption,
  (_) => _open(sheet(), maxWidth: maxWidth),
  width: width,
  height: height,
  platform: platform,
  textScale: textScale,
);

/// A sheet of Material rows, as the manual import's language picker builds
/// it: their ink is drawn on the nearest Material.
Widget _languages() => AppBottomSheet(
  title: 'Select languages',
  icon: Symbols.translate_rounded,
  accent: ServiceKey.radarr.accent,
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final language in const ['English', 'French', 'Italian'])
        InkWell(
          onTap: () {},
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.gutter,
              vertical: AppSpacing.l,
            ),
            child: Text(language),
          ),
        ),
    ],
  ),
);

void main() {
  catalogCard(
    'AppBottomSheet',
    width: 880,
    scenes: [
      CatalogScene(
        'A long form while it is typed in · the keyboard opens the sheet all the '
        'way, in the room it leaves',
        (_) => const _Typing(),
        width: 402,
        height: 874,
        id: 'typing-in-a-long-form',
      ),
      CatalogScene(
        'AppBottomSheet.show · a row of Material ink held down: its highlight '
        'drawn over the sheet\'s fill',
        (_) => _open(_languages()),
        width: 390,
        height: 420,
        act: (tester, scene) async {
          // Held, not released: the highlight stays while the finger does.
          await tester.startGesture(
            tester.getCenter(
              find.descendant(of: scene, matching: find.text('Italian')),
            ),
          );
          await tester.pump(const Duration(milliseconds: 400));
        },
      ),
      _scene(
        'AppBottomSheet.show · a picker with icon, accent and subtitle · the '
        'service\'s accent is the lamp: a soft glow behind the header, the '
        'tile a 14% lamp wash under an ink glyph',
        _qualityPicker,
        height: 440,
      ),
      _scene(
        'AppBottomSheet.show · qBittorrent\'s Add torrent form · the body '
        'scrolls inside a sheet capped at 92% of the screen',
        _addTorrent,
        height: 520,
      ),
      _scene(
        'AppBottomSheet.showScrollable · a list on the sheet\'s own controller, '
        'close button in the header',
        _ScrollableSheet.new,
        height: 560,
      ),
      _scene(
        'No title, no accent · handle and body only',
        () => const AppBottomSheet(
          child: Text(
            'Cupola could not reach Radarr, so this movie was not deleted.',
          ),
        ),
        height: 160,
      ),
      _scene(
        'showHandle: false · the header takes the handle\'s place with md above',
        () => AppBottomSheet(
          title: 'Series type',
          subtitle: 'How Sonarr reads episode numbers out of a release name',
          icon: Symbols.tv_rounded,
          accent: ServiceKey.sonarr.accent,
          showHandle: false,
          child: const SizedBox(height: 48),
        ),
        height: 200,
      ),
      _scene(
        'Long title and subtitle · both stop at two lines',
        () => AppBottomSheet(
          title: 'Delete The Cabinet of Dr. Caligari and its files from Radarr',
          subtitle:
              'The Cabinet of Dr. Caligari (1920) · Das Cabinet des Dr. '
              'Caligari · restored edition from the 2014 tinted negative scan',
          icon: Symbols.delete_rounded,
          accent: ServiceKey.radarr.accent,
          showClose: true,
          child: const SizedBox(height: 48),
        ),
        height: 240,
      ),
      _scene(
        'A desktop window under 720 wide or 500 tall · still a sheet, capped '
        'at 640pt and centred',
        _qualityPicker,
        width: 700,
        height: 440,
        maxWidth: 640,
        platform: CatalogPlatform.desktop,
      ),
      _scene(
        'Play with · an Emby title · Emby\'s own app, then Emby in the '
        'browser, and no Jellyfin player among them',
        () => _playWith(ServiceKey.emby),
        height: 460,
      ),
      _scene(
        'Play with · a Jellyfin title, for contrast · its own apps and '
        'Jellyfin in the browser, and nothing from Emby',
        () => _playWith(ServiceKey.jellyfin),
        height: 620,
      ),
      _dialog(
        'Where there is room (720 wide and 500 tall: a tablet, a desktop '
        'window) · AppBottomSheet.show is a dialog: 520 wide, centred, the '
        'same header with its close button, no handle; Esc or a click outside '
        'closes it',
        _qualityPicker(),
        height: 480,
      ),
      _dialog(
        'A form as a dialog · qBittorrent\'s Add torrent, its fields at 520',
        _addTorrent(),
        height: 620,
      ),
      _dialog(
        'AppBottomSheet.showScrollable as a dialog · a long list at 680 wide '
        'and 85% of the window tall, on a scroll of its own in place of the '
        'drag',
        const _ScrollableSheet(),
        width: SheetUtils.listWidth,
        tall: 520,
        height: 620,
      ),
      _dialog(
        'Text at 200% · the picker as a dialog',
        _qualityPicker(),
        height: 800,
        textScale: catalogTextScale,
      ),
      _scene(
        'Text at 200% · a picker with icon, accent and subtitle: the header '
        'and the four rows at twice the reading size',
        _qualityPicker,
        height: 760,
        textScale: catalogTextScale,
      ),
      _scene(
        'Text at 200% · the long title and subtitle, close button in the '
        'header',
        () => AppBottomSheet(
          title: 'Delete The Cabinet of Dr. Caligari and its files from Radarr',
          subtitle:
              'The Cabinet of Dr. Caligari (1920) · Das Cabinet des Dr. '
              'Caligari · restored edition from the 2014 tinted negative scan',
          icon: Symbols.delete_rounded,
          accent: ServiceKey.radarr.accent,
          showClose: true,
          child: const SizedBox(height: 48),
        ),
        height: 560,
        textScale: catalogTextScale,
      ),
      _scene(
        'The same form opened by a magnet link tapped in a browser · the link '
        'in its field, the name the link carries under the title',
        () => _addTorrent(
          link:
              'magnet:?xt=urn:btih:08ada5a7a6183aae1e09d831df6748d566095a10'
              '&dn=Sintel',
          name: 'Sintel',
        ),
        height: 520,
      ),
      _scene(
        'Add torrent · a magnet link with more than one torrent client set '
        'up · a row per connection, its name under it where there are two of '
        'a service',
        () => _addTo([
          _client(ServiceKey.qbittorrent, 'Home'),
          _client(ServiceKey.qbittorrent, 'Seedbox'),
          _client(ServiceKey.transmission),
        ]),
        height: 420,
      ),
      _scene(
        'Add torrent · no torrent client set up · the clients that could take '
        'it, dimmed, each leading to its setup',
        () => _addTo(const []),
        height: 400,
      ),
    ],
  );
}
