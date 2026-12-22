import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/features/truenas/data/network_api.dart';
import 'package:cupola/features/truenas/data/system_api.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/domain/truenas_settings_form.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_system_config_screens.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_settings_form.dart';

import 'package:cupola/core/widgets/app_card.dart';

import '../../test_helpers/settings_scope.dart';
import '../../test_helpers/tooltip_finders.dart';

const _restart =
    'TrueNAS restarts its web UI. Cupola reconnects in a few seconds.';

final _config = <String, Object?>{
  'description': 'Home',
  'name': 'nas',
  'port': 8080,
  'timezone': 'Europe/Rome',
  'kbdmap': 'us',
  'ui_httpsredirect': false,
  'ui_httpsport': 443,
};

const _zones = [
  TrueNasChoice('Europe/Rome', 'Europe/Rome'),
  TrueNasChoice('UTC', 'UTC'),
];

List<TrueNasSettingSection> _sections({
  Future<List<TrueNasChoice>> Function()? zones,
}) => [
  TrueNasSettingSection('Place', [
    const TrueNasTextField(key: 'description', label: 'Description'),
    const TrueNasTextField(key: 'name', label: 'Name', requiredValue: true),
    const TrueNasIntField(key: 'port', label: 'Port', min: 1, max: 65535),
    TrueNasChoiceField(
      key: 'timezone',
      label: 'Time zone',
      loadChoices: zones ?? () async => _zones,
    ),
    TrueNasChoiceField(
      key: 'kbdmap',
      label: 'Console keyboard',
      loadChoices: () async => const [TrueNasChoice('us', 'English (US)')],
    ),
    const TrueNasToggleField(
      key: 'ui_httpsredirect',
      label: 'Send HTTP to HTTPS',
      consequences: [_restart],
    ),
  ]),
  const TrueNasSettingSection('Web UI', [
    TrueNasReadOnlyField(
      key: 'ui_httpsport',
      label: 'HTTPS port',
      webPath: '/ui/system/general',
    ),
  ]),
];

/// Opens the form from a plain page, so a saved form can pop back to it.
class _Host extends StatelessWidget {
  const _Host({required this.form});

  final Widget Function(BuildContext context) form;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Builder(
      builder: (context) => Center(
        child: TextButton(
          onPressed: () => Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: form)),
          child: const Text('Open'),
        ),
      ),
    ),
  );
}

Future<void> _pumpForm(
  WidgetTester tester, {
  Future<String?> Function(Map<String, Object?> patch)? save,
  Future<Map<String, Object?>> Function()? reread,
  Map<String, Object?>? config,
  Map<String, Object?> initialEdits = const {},
  List<TrueNasFieldError> initialRefusal = const [],
  Future<List<TrueNasChoice>> Function()? zones,
  List<ProviderOrFamily> invalidate = const [],
  void Function(WidgetRef ref)? watch,
  double textScale = 1,
}) async {
  // What TrueNAS holds after a save: the config with every saved patch on it.
  final written = <String, Object?>{};
  final write = save ?? (_) async => null;
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final overrides = await settingsScopeOverrides();
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Consumer(
          builder: (context, ref, _) {
            // A provider the page's save makes stale, watched by the host so
            // an invalidation shows as a rebuild.
            watch?.call(ref);
            return _Host(
              form: (_) => TrueNasSettingsForm(
                title: 'General',
                summary: 'TrueNAS · System',
                sections: _sections(zones: zones),
                config: config ?? _config,
                save: (patch) async {
                  final notice = await write(patch);
                  written.addAll(patch);
                  return notice;
                },
                reread:
                    reread ??
                    (() async => {...(config ?? _config), ...written}),
                invalidate: invalidate,
                initialEdits: initialEdits,
                initialRefusal: initialRefusal,
              ),
            );
          },
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

Finder _reviewButton(String label) => find.widgetWithText(FilledButton, label);

Future<void> _editName(WidgetTester tester, String value) async {
  await tester.enterText(find.widgetWithText(TextField, 'Name'), value);
  await tester.pumpAndSettle();
}

Future<void> _applyOneChange(WidgetTester tester) async {
  await tester.tap(_reviewButton('Review 1 change'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Apply 1 change'));
  await tester.pumpAndSettle();
}

/// A client whose `call` answers from [answers] and throws the values given
/// as errors, so the General save can be driven without a NAS.
class _FakeClient extends TrueNasWsClient {
  _FakeClient({this.failing = const {}})
    : super(baseUrl: 'https://nas.test', apiKey: 'k');

  final Set<String> failing;
  final List<String> calls = [];

  /// The timeout each call was made with, in the order of [calls].
  final List<Duration?> timeouts = [];

  @override
  Future<dynamic> call(
    String method, [
    List<dynamic> params = const [],
    Duration? timeout,
  ]) async {
    calls.add(method);
    timeouts.add(timeout);
    if (failing.contains(method)) {
      throw const TrueNasException(
        'TrueNAS was reached but did not reply in time',
        reason: ServiceFailureReason.timeout,
      );
    }
    return null;
  }
}

void main() {
  testWidgets('renders each field kind, with the ports read only', (
    tester,
  ) async {
    await _pumpForm(tester);

    expect(find.text('TrueNAS · System'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Description'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Name'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Port'), findsOneWidget);
    expect(find.text('Time zone'), findsOneWidget);
    expect(find.text('Europe/Rome'), findsOneWidget);
    expect(find.text('Send HTTP to HTTPS'), findsOneWidget);
    expect(find.text('HTTPS port'), findsOneWidget);
    expect(find.text('443'), findsOneWidget);
    expect(find.text('Change in TrueNAS'), findsOneWidget);
    // The read-only port has no control to type into.
    expect(find.widgetWithText(TextField, 'HTTPS port'), findsNothing);
  });

  testWidgets('the bottom action stays off until something changes', (
    tester,
  ) async {
    await _pumpForm(tester);

    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Review changes'),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('one edit reads Review 1 change and enables it', (tester) async {
    await _pumpForm(tester);
    await _editName(tester, 'backup');

    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Review 1 change'),
    );
    expect(button.onPressed, isNotNull);
  });

  testWidgets('the review lists each change, the old value struck through', (
    tester,
  ) async {
    await _pumpForm(tester);
    await _editName(tester, 'backup');
    await tester.enterText(find.widgetWithText(TextField, 'Port'), '9090');
    await tester.pumpAndSettle();

    await tester.tap(_reviewButton('Review 2 changes'));
    await tester.pumpAndSettle();

    expect(find.text('Apply 2 changes?'), findsOneWidget);
    expect(find.text('Apply 2 changes'), findsOneWidget);
    expect(find.text('Keep editing'), findsOneWidget);
    final old = tester.widget<Text>(find.text('nas'));
    expect(old.style?.decoration, TextDecoration.lineThrough);
    expect(find.text('backup'), findsWidgets);
  });

  testWidgets('a consequence of a changed field is shown under the rows', (
    tester,
  ) async {
    await _pumpForm(tester);
    await tester.tap(find.widgetWithText(SwitchListTile, 'Send HTTP to HTTPS'));
    await tester.pumpAndSettle();

    await tester.tap(_reviewButton('Review 1 change'));
    await tester.pumpAndSettle();

    expect(find.text(_restart), findsOneWidget);
  });

  testWidgets('Keep editing closes the review and saves nothing', (
    tester,
  ) async {
    final saves = <Map<String, Object?>>[];
    await _pumpForm(
      tester,
      save: (patch) async {
        saves.add(patch);
        return null;
      },
    );
    await _editName(tester, 'backup');
    await tester.tap(_reviewButton('Review 1 change'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();

    expect(saves, isEmpty);
    expect(_reviewButton('Review 1 change'), findsOneWidget);
  });

  testWidgets(
    'applying sends only the changed keys and closes with the toast',
    (tester) async {
      final saves = <Map<String, Object?>>[];
      await _pumpForm(
        tester,
        save: (patch) async {
          saves.add(patch);
          return null;
        },
      );
      await _editName(tester, 'backup');
      await _applyOneChange(tester);

      expect(saves, [
        {'name': 'backup'},
      ]);
      expect(find.text('Open'), findsOneWidget);
      expect(find.text('Settings saved'), findsOneWidget);
    },
  );

  testWidgets('a value the server kept stays on the page with the kept note', (
    tester,
  ) async {
    // The server keeps Europe/Rome whatever was sent.
    await _pumpForm(
      tester,
      reread: () async => {..._config, 'timezone': 'Europe/Rome'},
    );
    await tester.tap(find.text('Europe/Rome'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('UTC'));
    await tester.pumpAndSettle();
    await _applyOneChange(tester);

    expect(find.text('Open'), findsNothing);
    expect(find.text('TrueNAS kept Europe/Rome'), findsOneWidget);
  });

  testWidgets('a refusal names its field in amber and keeps the edits', (
    tester,
  ) async {
    await _pumpForm(
      tester,
      save: (_) async => throw TrueNasRpcException(
        '[EINVAL] general_settings.port: Out of range',
        fieldErrors: const [
          TrueNasFieldError(
            attribute: 'general_settings.port',
            field: 'port',
            message: 'Port is in use',
          ),
        ],
      ),
    );
    await tester.enterText(find.widgetWithText(TextField, 'Port'), '443');
    await tester.pumpAndSettle();
    await _applyOneChange(tester);

    expect(find.text('Port is in use'), findsOneWidget);
    expect(find.text('Open'), findsNothing);
    expect(_reviewButton('Review 1 change'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.widgetWithText(TextField, 'Port'))
          .controller!
          .text,
      '443',
    );
  });

  testWidgets('a refusal no field claims sits in the one banner', (
    tester,
  ) async {
    await _pumpForm(
      tester,
      initialRefusal: const [
        TrueNasFieldError(
          attribute: 'general_settings.weird',
          field: 'weird',
          message: 'Something no field names',
        ),
      ],
    );

    expect(find.text('TrueNAS refused the changes:'), findsOneWidget);
    expect(find.text('Something no field names'), findsOneWidget);
  });

  testWidgets('a save that may have landed reads back and says so', (
    tester,
  ) async {
    await _pumpForm(
      tester,
      save: (_) async => throw const TrueNasException(
        'TrueNAS was reached but did not reply in time',
        reason: ServiceFailureReason.timeout,
      ),
    );
    await _editName(tester, 'backup');
    await _applyOneChange(tester);

    expect(
      find.text('TrueNAS saved part of it. This is what it holds now.'),
      findsOneWidget,
    );
    expect(find.text('TrueNAS kept nas'), findsOneWidget);
    expect(find.text('Open'), findsNothing);
  });

  testWidgets('a timed-out save whose read-back holds every sent value closes '
      'with Settings saved', (tester) async {
    await _pumpForm(
      tester,
      save: (_) async => throw const TrueNasException(
        'TrueNAS was reached but did not reply in time',
        reason: ServiceFailureReason.timeout,
      ),
      reread: () async => {..._config, 'name': 'backup'},
    );
    await _editName(tester, 'backup');
    await _applyOneChange(tester);

    expect(find.text('Settings saved'), findsOneWidget);
    expect(find.text('Open'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Name'), findsNothing);
    expect(
      find.text('TrueNAS saved part of it. This is what it holds now.'),
      findsNothing,
    );
  });

  testWidgets('a while a save is out the bottom action reads Saving… and is '
      'off', (tester) async {
    final answer = Completer<String?>();
    await _pumpForm(tester, save: (_) => answer.future);
    await _editName(tester, 'backup');
    await tester.tap(_reviewButton('Review 1 change'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply 1 change'));
    await tester.pump();

    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Saving…'),
    );
    expect(button.onPressed, isNull);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    answer.complete();
    await tester.pumpAndSettle();
    expect(find.text('Settings saved'), findsOneWidget);
  });

  testWidgets('while a save is out the form cannot be edited or left', (
    tester,
  ) async {
    final answer = Completer<String?>();
    await _pumpForm(tester, save: (_) => answer.future);
    await _editName(tester, 'backup');
    await tester.tap(_reviewButton('Review 1 change'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply 1 change'));
    await tester.pump();

    // Cancel is off, the fields hold still and the back route does nothing:
    // the write may already be landing, so discarding the page must not
    // discard it.
    expect(
      tester.widget<TextButton>(find.widgetWithText(TextButton, 'Cancel')),
      isA<TextButton>(),
    );
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Cancel'))
          .onPressed,
      isNull,
    );
    expect(
      tester.widget<TextField>(find.widgetWithText(TextField, 'Name')).enabled,
      isFalse,
    );
    expect(
      tester
          .widget<SwitchListTile>(
            find.widgetWithText(SwitchListTile, 'Send HTTP to HTTPS'),
          )
          .onChanged,
      isNull,
    );
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('Saving…'), findsOneWidget);
    expect(find.text('Open'), findsNothing);

    answer.complete();
    await tester.pumpAndSettle();
    expect(find.text('Settings saved'), findsOneWidget);
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('a kept value still says the notice the save came back with', (
    tester,
  ) async {
    const notice =
        'Settings saved. TrueNAS applies the change when its web UI next restarts.';
    // The server keeps Europe/Rome whatever was sent, and the save landed
    // with a notice: the form stays, showing both the kept note and it.
    await _pumpForm(
      tester,
      save: (_) async => notice,
      reread: () async => {..._config, 'timezone': 'Europe/Rome'},
    );
    await tester.tap(find.text('Europe/Rome'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('UTC'));
    await tester.pumpAndSettle();
    await _applyOneChange(tester);

    expect(find.text('Open'), findsNothing);
    expect(find.text('TrueNAS kept Europe/Rome'), findsOneWidget);
    expect(find.text(notice), findsOneWidget);
  });

  testWidgets(
    'an empty field set to a value reviews as Not set struck through',
    (tester) async {
      await _pumpForm(tester, config: {..._config, 'description': null});
      await tester.enterText(
        find.widgetWithText(TextField, 'Description'),
        '1.1.1.1',
      );
      await tester.pumpAndSettle();
      await tester.tap(_reviewButton('Review 1 change'));
      await tester.pumpAndSettle();

      final sheet = find.byType(TrueNasChangeReviewSheet);
      expect(
        find.descendant(of: sheet, matching: find.text('Not set')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('1.1.1.1')),
        findsOneWidget,
      );
    },
  );

  testWidgets('the picker marks the value the field holds with a check', (
    tester,
  ) async {
    await _pumpForm(tester);
    await tester.tap(find.text('Europe/Rome'));
    await tester.pumpAndSettle();

    Finder checkIn(int index) => find.descendant(
      of: find.byType(PopupMenuItem<TrueNasChoice>).at(index),
      matching: find.byIcon(Symbols.check_rounded),
    );
    expect(checkIn(0), findsOneWidget);
    expect(checkIn(1), findsNothing);
  });

  testWidgets('an address, an email and a message take their keyboards', (
    tester,
  ) async {
    final overrides = await settingsScopeOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: MaterialApp(
          home: Scaffold(
            body: TrueNasSettingsForm(
              title: 'Network',
              summary: 'TrueNAS · Network',
              sections: const [
                TrueNasSettingSection('Kinds', [
                  TrueNasTextField(
                    key: 'gw',
                    label: 'Host',
                    kind: TrueNasTextKind.address,
                  ),
                  TrueNasTextField(
                    key: 'mail',
                    label: 'Mail',
                    kind: TrueNasTextKind.email,
                  ),
                  TrueNasTextField(
                    key: 'motd',
                    label: 'Note',
                    kind: TrueNasTextKind.message,
                  ),
                ]),
              ],
              config: const {'gw': '10.0.0.1', 'mail': 'a@b.c', 'motd': 'Hi'},
              save: (_) async => null,
              reread: () async => const {},
              invalidate: const [],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final host = tester.widget<TextField>(
      find.widgetWithText(TextField, 'Host'),
    );
    expect(host.keyboardType, TextInputType.url);
    expect(host.autocorrect, isFalse);
    expect(host.enableSuggestions, isFalse);

    final mail = tester.widget<TextField>(
      find.widgetWithText(TextField, 'Mail'),
    );
    expect(mail.keyboardType, TextInputType.emailAddress);
    expect(mail.autocorrect, isFalse);
    expect(mail.enableSuggestions, isFalse);

    final note = tester.widget<TextField>(
      find.widgetWithText(TextField, 'Note'),
    );
    expect(note.maxLines, 5);
    expect(note.keyboardType, TextInputType.multiline);
    expect(note.enableSuggestions, isTrue);
  });

  testWidgets('the config writes take the config write timeout', (
    tester,
  ) async {
    final client = _FakeClient();
    await TrueNasSystemApi(client).updateGeneralConfig({'timezone': 'UTC'});
    await TrueNasSystemApi(client).updateAdvancedConfig({'consolemenu': true});
    await TrueNasSystemApi(client).updateMailConfig({'fromname': 'NAS'});
    await TrueNasNetworkApi(client).updateConfig({'domain': 'lan'});

    expect(client.timeouts, everyElement(truenasConfigWriteTimeout));
    expect(client.timeouts, hasLength(4));
  });

  testWidgets('a write that landed but whose read-back fails is not a failure: '
      'the page closes with Settings saved and the provider it names is '
      'invalidated', (tester) async {
    var built = 0;
    final probe = Provider<int>((ref) {
      built++;
      return built;
    });
    await _pumpForm(
      tester,
      reread: () async => throw const TrueNasException(
        'TrueNAS did not answer',
        reason: ServiceFailureReason.unreachable,
      ),
      invalidate: [probe],
      watch: (ref) => ref.watch(probe),
    );
    final before = built;
    await _editName(tester, 'backup');
    await _applyOneChange(tester);

    expect(find.text('Could not save'), findsNothing);
    expect(find.text('Open'), findsOneWidget);
    expect(find.text('Settings saved'), findsOneWidget);
    expect(built, greaterThan(before));
  });

  testWidgets('a save whose restart failed closes with the blue notice, not a '
      'failure', (tester) async {
    const notice =
        'Settings saved. TrueNAS applies the change when its web UI next restarts.';
    await _pumpForm(tester, save: (_) async => notice);
    await _editName(tester, 'backup');
    await _applyOneChange(tester);

    expect(find.text('Open'), findsOneWidget);
    expect(find.text(notice), findsOneWidget);
    expect(find.text('Could not save'), findsNothing);
    expect(find.text('Settings saved'), findsNothing);
  });

  testWidgets('leaving with edits asks before discarding them', (tester) async {
    await _pumpForm(tester);
    await _editName(tester, 'backup');

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Discard 1 change?'), findsOneWidget);
    expect(find.text('Discard 1 change'), findsOneWidget);

    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('Discard 1 change?'), findsNothing);
    expect(find.text('Open'), findsNothing);
  });

  testWidgets('a required text cannot be emptied', (tester) async {
    await _pumpForm(tester);
    await _editName(tester, '');

    expect(find.text('Required'), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Review changes'),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('an optional text clears to null, shown as Not set', (
    tester,
  ) async {
    final saves = <Map<String, Object?>>[];
    await _pumpForm(
      tester,
      save: (patch) async {
        saves.add(patch);
        return null;
      },
    );
    await tester.tap(find.byUiTooltip('Clear'));
    await tester.pumpAndSettle();
    await tester.tap(_reviewButton('Review 1 change'));
    await tester.pumpAndSettle();

    expect(find.text('Not set'), findsOneWidget);
    await tester.tap(find.text('Apply 1 change'));
    await tester.pumpAndSettle();
    expect(saves, [
      {'description': null},
    ]);
  });

  testWidgets('a message text takes up to five lines', (tester) async {
    final overrides = await settingsScopeOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: MaterialApp(
          home: Scaffold(
            body: TrueNasSettingsForm(
              title: 'Advanced',
              summary: 'TrueNAS · System',
              sections: const [
                TrueNasSettingSection('Message of the day', [
                  TrueNasTextField(
                    key: 'motd',
                    label: 'Message',
                    emptyWhenCleared: true,
                    kind: TrueNasTextKind.message,
                  ),
                ]),
              ],
              config: const {'motd': 'Welcome'},
              save: (_) async => null,
              reread: () async => const {'motd': 'Welcome'},
              invalidate: const [],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(
      find.widgetWithText(TextField, 'Message'),
    );
    expect(field.maxLines, 5);
    expect(field.minLines, 1);
  });

  testWidgets('an integer outside its range says so and blocks the review', (
    tester,
  ) async {
    await _pumpForm(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Port'), '0');
    await tester.pumpAndSettle();

    expect(find.text('Enter a whole number from 1 to 65535'), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Review changes'),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('a choice of seven or fewer opens as a menu', (tester) async {
    await _pumpForm(tester);
    await tester.tap(find.text('Europe/Rome'));
    await tester.pumpAndSettle();

    expect(find.byType(PopupMenuItem<TrueNasChoice>), findsNWidgets(2));
    await tester.tap(find.text('UTC').last);
    await tester.pumpAndSettle();

    expect(_reviewButton('Review 1 change'), findsOneWidget);
  });

  testWidgets('a choices read that fails keeps the value read-only, says why, '
      'and Retry reads them again', (tester) async {
    var reads = 0;
    await _pumpForm(
      tester,
      zones: () async {
        reads++;
        if (reads == 1) {
          throw const TrueNasException('no reply');
        }
        return _zones;
      },
    );

    expect(find.text('Europe/Rome'), findsOneWidget);
    expect(
      find.text('Could not read the choices from TrueNAS.'),
      findsOneWidget,
    );
    // Not tappable while the read has failed: no menu opens.
    await tester.tap(find.text('Europe/Rome'));
    await tester.pumpAndSettle();
    expect(find.byType(PopupMenuItem<TrueNasChoice>), findsNothing);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(reads, 2);
    expect(find.text('Could not read the choices from TrueNAS.'), findsNothing);
    await tester.tap(find.text('Europe/Rome'));
    await tester.pumpAndSettle();
    expect(find.byType(PopupMenuItem<TrueNasChoice>), findsNWidgets(2));
  });

  testWidgets(
    'the page names itself in its heading, with the summary under it',
    (tester) async {
      await _pumpForm(tester);

      expect(find.text('General'), findsOneWidget);
      expect(find.text('TrueNAS · System'), findsOneWidget);
    },
  );

  testWidgets(
    'at 200% text the port label keeps one line and the link sits under it',
    (tester) async {
      await _pumpForm(tester, textScale: 2);

      final label = find.text('HTTPS port');
      final paragraph = tester.renderObject<RenderParagraph>(label);
      // One line at this width: a one-line layout of the same text, at the
      // same scale, neither exceeds its line nor differs in height.
      final oneLine = TextPainter(
        text: paragraph.text,
        textDirection: paragraph.textDirection,
        textScaler: paragraph.textScaler,
        maxLines: 1,
      )..layout(maxWidth: paragraph.size.width);
      addTearDown(oneLine.dispose);
      expect(oneLine.didExceedMaxLines, isFalse);
      expect(tester.getSize(label).height, closeTo(oneLine.height, 1));
      expect(
        tester.getTopLeft(find.text('Change in TrueNAS')).dy,
        greaterThan(tester.getBottomLeft(label).dy),
      );
    },
  );

  for (final scale in [1.0, 2.0]) {
    testWidgets('at 200% text the port label starts on the same edge as the '
        'other labels', (tester) async {
      await _pumpForm(tester, textScale: 2);

      final port = tester.getTopLeft(find.text('HTTPS port')).dx;
      final zone = tester.getTopLeft(find.text('Time zone')).dx;
      expect((port - zone).abs(), lessThanOrEqualTo(0.5));
    });

    testWidgets('a failed choice row keeps its value in the column the other '
        'rows use', (tester) async {
      await _pumpForm(
        tester,
        zones: () async => throw const TrueNasException('no reply'),
      );

      final failed = tester.getTopLeft(find.text('Europe/Rome')).dx;
      final keyboard = tester.getTopLeft(find.text('English (US)')).dx;
      expect((failed - keyboard).abs(), lessThanOrEqualTo(0.5));
    });

    testWidgets('a section heading sits flush with its card', (tester) async {
      await _pumpForm(tester);

      final heading = tester.getTopLeft(find.text('Place')).dx;
      final card = tester.getTopLeft(find.byType(AppCard).first).dx;
      expect((heading - card).abs(), lessThanOrEqualTo(0.5));
    });

    testWidgets('a chosen value is never cut at $scale× text', (tester) async {
      await _pumpForm(tester, textScale: scale);

      final value = tester.widget<Text>(find.text('Europe/Rome'));
      expect(value.overflow, isNot(TextOverflow.ellipsis));
      expect(value.maxLines, isNull);
    });
  }

  group('trueNasGeneralSave', () {
    test('a patch that needs no restart is written and nothing more', () async {
      final client = _FakeClient();
      final notice = await trueNasGeneralSave(TrueNasSystemApi(client), {
        'timezone': 'UTC',
      });

      expect(notice, isNull);
      expect(client.calls, ['system.general.update']);
    });

    test(
      'a certificate change restarts the web UI once the write is in',
      () async {
        final client = _FakeClient();
        final notice = await trueNasGeneralSave(TrueNasSystemApi(client), {
          'ui_certificate': 2,
        });

        expect(notice, isNull);
        expect(client.calls, [
          'system.general.update',
          'system.general.ui_restart',
        ]);
      },
    );

    test('a restart that fails after the write still counts as saved, '
        'with the blue notice', () async {
      final client = _FakeClient(failing: {'system.general.ui_restart'});
      final notice = await trueNasGeneralSave(TrueNasSystemApi(client), {
        'ui_httpsredirect': true,
      });

      expect(
        notice,
        'Settings saved. TrueNAS applies the change when its web UI next restarts.',
      );
    });

    test('a write that fails is still a failure, not a notice', () async {
      final client = _FakeClient(failing: {'system.general.update'});
      await expectLater(
        trueNasGeneralSave(TrueNasSystemApi(client), {
          'ui_httpsredirect': true,
        }),
        throwsA(isA<TrueNasException>()),
      );
      expect(client.calls, ['system.general.update']);
    });
  });
}
