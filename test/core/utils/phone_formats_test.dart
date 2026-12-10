import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/core/utils/phone_formats.dart';

/// The notifier that keeps the phone's conventions current. Each test injects
/// the phone's reading through [phoneReadingProvider] and never touches the
/// platform.
void main() {
  PhoneReading reading = (alwaysUse24Hour: true, countryCode: 'GB');

  setUp(() => reading = (alwaysUse24Hour: true, countryCode: 'GB'));
  tearDown(AppFormats.debugReset);

  ProviderContainer containerFor() => ProviderContainer(
    overrides: [phoneReadingProvider.overrideWithValue(() => reading)],
  );

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 20));

  testWidgets('a new reading applied on resume changes the state', (
    tester,
  ) async {
    final container = containerFor();
    addTearDown(container.dispose);
    expect(container.read(phoneFormatsProvider), (
      use24HourClock: true,
      monthFirst: false,
    ));

    reading = (alwaysUse24Hour: false, countryCode: 'US');
    WidgetsBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    );
    await tester.runAsync(settle);

    expect(container.read(phoneFormatsProvider), (
      use24HourClock: false,
      monthFirst: true,
    ));
    expect(AppFormats.current, container.read(phoneFormatsProvider));
  });

  testWidgets('a reading superseded while it was being read never lands '
      'after the newer one', (tester) async {
    final reads = <String?, Completer<PhoneFormats>>{};
    final container = ProviderContainer(
      overrides: [
        phoneReadingProvider.overrideWithValue(() => reading),
        phoneFormatsReadProvider.overrideWithValue(
          ({
            required bool alwaysUse24HourFormat,
            required String? countryCode,
          }) => (reads[countryCode] ??= Completer<PhoneFormats>()).future,
        ),
      ],
    );
    addTearDown(container.dispose);
    expect(container.read(phoneFormatsProvider), (
      use24HourClock: true,
      monthFirst: false,
    ));

    // Two changes in quick succession, both reads still out.
    reading = (alwaysUse24Hour: false, countryCode: 'US');
    WidgetsBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    );
    reading = (alwaysUse24Hour: true, countryCode: 'GB');
    WidgetsBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    );

    // The newer reading lands first, the older one after it.
    await tester.runAsync(() async {
      reads['GB']!.complete((use24HourClock: true, monthFirst: false));
      await Future<void>.delayed(Duration.zero);
      reads['US']!.complete((use24HourClock: false, monthFirst: true));
      await Future<void>.delayed(Duration.zero);
    });

    expect(container.read(phoneFormatsProvider), (
      use24HourClock: true,
      monthFirst: false,
    ));
    expect(AppFormats.current, (use24HourClock: true, monthFirst: false));
  });

  testWidgets('the same reading on resume changes nothing', (tester) async {
    final container = containerFor();
    addTearDown(container.dispose);
    final before = container.read(phoneFormatsProvider);

    WidgetsBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    );
    await tester.runAsync(settle);

    expect(container.read(phoneFormatsProvider), before);
    expect(AppFormats.current, before);
  });

  testWidgets('a real change rebuilds a const subtree that formats a clock', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [phoneReadingProvider.overrideWithValue(() => reading)],
        child: Consumer(
          builder: (context, ref, _) {
            ref.watch(phoneFormatsProvider);
            return const Directionality(
              textDirection: TextDirection.ltr,
              child: _Clock(),
            );
          },
        ),
      ),
    );
    expect(find.text('21:00'), findsOneWidget);

    reading = (alwaysUse24Hour: false, countryCode: 'GB');
    WidgetsBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    );
    await tester.runAsync(settle);
    await tester.pump();

    expect(find.text('9:00\u00A0PM'), findsOneWidget);
    expect(find.text('21:00'), findsNothing);
  });
}

/// Draws one fixed time through the formatter; const, so only a rebuild of the
/// tree can change its text.
class _Clock extends StatelessWidget {
  const _Clock();

  @override
  Widget build(BuildContext context) =>
      Text(formatClockTime(DateTime(2026, 9, 20, 21, 0)));
}
