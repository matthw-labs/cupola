@Tags(['catalog'])
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/widgets/download_selection_bar.dart';

import 'catalog.dart';

/// The four commands qBittorrent's bar carries.
List<DownloadSelectionAction> _four() => [
  DownloadSelectionAction(
    buttonKey: const ValueKey('resume'),
    icon: Icons.play_arrow_rounded,
    label: 'Resume',
    onPressed: () {},
  ),
  DownloadSelectionAction(
    buttonKey: const ValueKey('force-resume'),
    icon: Icons.flash_on_rounded,
    label: 'Force resume',
    onPressed: () {},
  ),
  DownloadSelectionAction(
    buttonKey: const ValueKey('stop'),
    icon: Icons.pause_rounded,
    label: 'Stop',
    onPressed: () {},
  ),
  DownloadSelectionAction(
    buttonKey: const ValueKey('remove'),
    icon: Icons.delete_outline_rounded,
    label: 'Remove torrents',
    semanticLabel: 'Remove selected torrents',
    filled: true,
    onPressed: () {},
  ),
];

/// The three commands the two usenet clients carry.
List<DownloadSelectionAction> _three() => [
  DownloadSelectionAction(
    buttonKey: const ValueKey('resume'),
    icon: Icons.play_arrow_rounded,
    label: 'Resume',
    onPressed: () {},
  ),
  DownloadSelectionAction(
    buttonKey: const ValueKey('stop'),
    icon: Icons.pause_rounded,
    label: 'Stop',
    onPressed: () {},
  ),
  DownloadSelectionAction(
    buttonKey: const ValueKey('remove'),
    icon: Icons.delete_outline_rounded,
    label: 'Remove jobs',
    semanticLabel: 'Remove selected jobs',
    filled: true,
    onPressed: () {},
  ),
];

Widget _bar(int count, List<DownloadSelectionAction> actions) => Material(
  color: const Color(0xFF101014),
  child: Align(
    alignment: Alignment.bottomCenter,
    child: DownloadSelectionBar(
      count: count,
      onCancel: () {},
      actions: actions,
    ),
  ),
);

void main() {
  catalogCard(
    'DownloadSelectionBar',
    scenes: [
      CatalogScene(
        'Four actions on a phone',
        (_) => _bar(4, _four()),
        width: 390,
        height: 260,
      ),
      CatalogScene(
        'Three actions on a phone',
        (_) => _bar(2, _three()),
        width: 390,
        height: 260,
        id: 'usenet-three',
      ),
      CatalogScene(
        'At 200% reading size',
        (_) => _bar(2, _three()),
        width: 390,
        height: 700,
        textScale: catalogTextScale,
        id: 'usenet-200',
      ),
      CatalogScene(
        'In a wide window',
        (_) => _bar(3, _four()),
        width: 1280,
        height: 200,
        platform: CatalogPlatform.desktop,
        id: 'wide',
      ),
    ],
  );
}
