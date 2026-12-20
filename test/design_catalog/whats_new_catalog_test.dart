@Tags(['catalog'])
library;

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_identity.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/widgets/app_bottom_sheet.dart';
import 'package:cupola/features/settings/domain/whats_new.dart';
import 'package:cupola/features/settings/presentation/widgets/whats_new_sheet.dart';

import 'catalog.dart';

/// The notes the store ships for this build, read as the app reads them.
final _lines = whatsNewLines(
  File(
    'fastlane/metadata/android/en-US/changelogs/$kAppBuild.txt',
  ).readAsStringSync(),
);

/// The sheet as the Home offers it: the title, the notes and Done.
Widget _sheet(BuildContext context) => AppBottomSheet(
  title: "What's new in $kAppRelease",
  icon: Symbols.auto_awesome_rounded,
  bodyPadding: const EdgeInsets.fromLTRB(
    AppSpacing.gutter,
    0,
    AppSpacing.gutter,
    AppSpacing.gutter,
  ),
  child: WhatsNewBody(lines: _lines),
);

void main() {
  catalogCard(
    'WhatsNew',
    scenes: [
      CatalogScene(
        "What's new · this build's notes in the app's sheet, one line each, "
        'with Done',
        _sheet,
        width: 390,
      ),
      CatalogScene(
        "What's new · at 200%, the lines wrap under their bullets and Done "
        'stays whole',
        _sheet,
        width: 390,
        textScale: catalogTextScale,
      ),
    ],
  );
}
