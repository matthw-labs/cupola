import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/cross_service_action.dart';
import 'package:cupola/core/widgets/pressable_scale.dart';
import 'package:cupola/core/widgets/service_record_row.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/features/discover/presentation/widgets/hide_owned_switch.dart';
import 'package:cupola/features/media/presentation/media_parts.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../../test_helpers/capability_overrides.dart';
import '../../test_helpers/semantics_tree.dart';
import '../../test_helpers/settings_scope.dart';

// The rule: every node that offers a tap has a name, so a screen reader never
// lands on a button it cannot describe. The helper [unnamedTappables] is shared
// with the design catalog, which reports the same finding on every card rather
// than failing it. A new shared tappable widget adds its case to this file, so
// the rule holds for it from the day it lands.

void main() {
  testWidgets('a tappable with a text child is named by that child', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(
          body: PressableScale(onTap: () {}, child: const Text('Open')),
        ),
      ),
    );

    expect(unnamedTappables(tester), isEmpty);
    handle.dispose();
  });

  testWidgets('a tappable icon carries its own semantic label', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(
          body: PressableScale(
            onTap: () {},
            semanticLabel: 'Open',
            child: const Icon(Symbols.add_rounded),
          ),
        ),
      ),
    );

    expect(unnamedTappables(tester), isEmpty);
    handle.dispose();
  });

  testWidgets('an icon-only button is named by its icon', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(
          body: Tooltip(
            message: 'Videos',
            excludeFromSemantics: true,
            child: FilledButton(
              onPressed: () {},
              child: const Icon(
                Symbols.play_circle_rounded,
                semanticLabel: 'Videos',
              ),
            ),
          ),
        ),
      ),
    );

    expect(unnamedTappables(tester), isEmpty);
    expect(
      find.semantics.byLabel('Videos'),
      isSemantics(hasTapAction: true, isButton: true),
    );
    handle.dispose();
  });

  testWidgets('a media plate is named by its label', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(
          body: MediaPlate(
            label: 'Back',
            icon: Symbols.chevron_left_rounded,
            onTap: () {},
          ),
        ),
      ),
    );

    expect(unnamedTappables(tester), isEmpty);
    handle.dispose();
  });

  testWidgets('a record row is named and carries its hint', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: Scaffold(
          body: SizedBox(
            width: 390,
            child: ServiceRecordRow(
              icon: Symbols.sync_rounded,
              tone: StatusTone.info,
              title: 'One Piece',
              detail: 'Started 2 min ago',
              trailing: 'Watched',
              semanticLabel: 'One Piece, watched',
              onTap: () {},
              semanticHint: 'opens the details',
            ),
          ),
        ),
      ),
    );

    expect(unnamedTappables(tester), isEmpty);
    handle.dispose();
  });

  testWidgets('the hide-owned switch is one named, toggled, tappable row', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(body: HideOwnedSwitch(value: false, onChanged: (_) {})),
      ),
    );

    expect(unnamedTappables(tester), isEmpty);
    expect(
      find.semantics.byLabel('Hide what I have'),
      isSemantics(hasTapAction: true, isToggled: false),
    );
    handle.dispose();
  });

  testWidgets('a gated toggle with a label is named', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...await settingsScopeOverrides(
            configured: const [ServiceKey.unraid],
          ),
          // Answers the capability probe without a request: a live probe
          // would leave a timer in flight when the test ends.
          capabilityOverride(),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(
            body: CapabilityGatedAction.toggle(
              service: ServiceKey.unraid,
              connectionId: 'unraid',
              value: false,
              onChanged: (_) {},
              blockedMessage: 'This key cannot change the setting.',
              semanticLabel: 'Media',
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(unnamedTappables(tester), isEmpty);
    handle.dispose();
  });

  testWidgets('the helper reports a tappable with no name', (tester) async {
    // The control case: a tap with nothing to read out must be seen, or every
    // empty result above proves nothing.
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(
          body: Semantics(
            container: true,
            button: true,
            onTap: () {},
            child: const SizedBox(width: 48, height: 48),
          ),
        ),
      ),
    );

    expect(unnamedTappables(tester), hasLength(1));
    handle.dispose();
  });
}
