import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/utils/date_format.dart';

/// What the phone says of its clock and region, before it is read as
/// [PhoneFormats]: the platform's 24-hour flag and the region of its locale.
typedef PhoneReading = ({bool alwaysUse24Hour, String? countryCode});

/// The phone's reading right now (`dart:ui`).
PhoneReading readPlatformReading() {
  final platform = PlatformDispatcher.instance;
  return (
    alwaysUse24Hour: platform.alwaysUse24HourFormat,
    countryCode: platform.locale.countryCode,
  );
}

/// Where the notifier reads the phone from. Tests override it with a reading
/// of their own; the app keeps [readPlatformReading].
final phoneReadingProvider = Provider<PhoneReading Function()>(
  (ref) => readPlatformReading,
);

/// How a reading is read as formats. Tests override it to hold a read open;
/// the app keeps [readPhoneFormats].
final phoneFormatsReadProvider =
    Provider<
      Future<PhoneFormats> Function({
        required bool alwaysUse24HourFormat,
        required String? countryCode,
      })
    >((ref) => readPhoneFormats);

/// What the phone says of its clock and day order, read from the platform now.
Future<PhoneFormats> readPlatformFormats() {
  final reading = readPlatformReading();
  return readPhoneFormats(
    alwaysUse24HourFormat: reading.alwaysUse24Hour,
    countryCode: reading.countryCode,
  );
}

/// The phone's clock and day-month order, kept current while the app runs.
///
/// Its state is what [AppFormats] holds: `main` applies the startup read before
/// `runApp`. The notifier compares the phone's reading again when the app
/// resumes (the phone's settings are changed outside the app) and when the
/// locale or the metrics change. A real change applies the new formats and
/// rebuilds the whole element tree: the formatters read a global, so a const or
/// unchanged subtree would keep its old text.
final phoneFormatsProvider =
    NotifierProvider<PhoneFormatsNotifier, PhoneFormats>(
      PhoneFormatsNotifier.new,
    );

class PhoneFormatsNotifier extends Notifier<PhoneFormats> {
  PhoneReading? _last;
  var _disposed = false;

  @override
  PhoneFormats build() {
    final observer = _PhoneChangeObserver(_onMaybeChanged);
    WidgetsBinding.instance.addObserver(observer);
    ref.onDispose(() {
      _disposed = true;
      WidgetsBinding.instance.removeObserver(observer);
    });
    _last = ref.read(phoneReadingProvider)();
    return AppFormats.current;
  }

  void _onMaybeChanged() {
    final reading = ref.read(phoneReadingProvider)();
    if (reading == _last) return;
    _last = reading;
    _reread(reading);
  }

  Future<void> _reread(PhoneReading reading) async {
    final formats = await ref.read(phoneFormatsReadProvider)(
      alwaysUse24HourFormat: reading.alwaysUse24Hour,
      countryCode: reading.countryCode,
    );
    // A newer reading superseded this one while it was being read: its
    // formats are already stale on arrival, whatever order the reads land in.
    if (_disposed || reading != _last || formats == state) return;
    AppFormats.apply(formats);
    state = formats;
    _rebuildTree();
  }
}

/// Marks every element of the tree dirty, so each widget builds again and the
/// formatters run with the new setting. Runs only on a real change.
void _rebuildTree() {
  final root = WidgetsBinding.instance.rootElement;
  if (root == null) return;
  void visit(Element element) {
    element.markNeedsBuild();
    element.visitChildren(visit);
  }

  visit(root);
}

/// Listens for the moments the phone's clock or region can have changed.
class _PhoneChangeObserver with WidgetsBindingObserver {
  _PhoneChangeObserver(this._onChanged);

  final void Function() _onChanged;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _onChanged();
  }

  @override
  void didChangeLocales(List<Locale>? locales) => _onChanged();

  @override
  void didChangeMetrics() => _onChanged();
}
