import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:cupola/core/network/home_names.dart';
import 'package:cupola/features/settings/data/settings_service.dart';
import 'package:cupola/features/settings/domain/connection_address.dart';
import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';

import '../../../test_helpers/fake_secure_settings_store.dart';
import '../../../test_helpers/home_names.dart';

/// A name whose `http://` address was taken because it leads home is held
/// from the save on, across restarts, or a start away from home would send
/// the key wherever the name leads there.
void main() {
  late SharedPreferences prefs;
  late FakeSecureSettingsStore secureStore;
  late SettingsService service;

  const url = 'http://radarr.example.com:7878';
  final uri = Uri.parse(url);
  const radarr = ServiceInstance(
    id: 'radarr',
    service: ServiceKey.radarr,
    url: url,
    credential: 'radarr-key',
  );
  const before = SettingsModel();
  const saved = SettingsModel(instances: [radarr]);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    secureStore = FakeSecureSettingsStore();
    service = SettingsService(prefs, secureStore);
    answerNames({
      'radarr.example.com': ['192.168.1.20'],
    });
  });

  /// The app opened again, away from home.
  Future<SettingsModel> restart() {
    answerNames();
    return SettingsService(prefs, secureStore).loadSettings();
  }

  test('held at the save, and after a restart', () async {
    await HomeNames.look(url);
    await service.saveSettings(saved, previous: before);
    expect(HomeNames.isGuarded(uri), isTrue);

    final loaded = await restart();
    expect(loaded.instances.single.url, url);
    expect(HomeNames.isGuarded(uri), isTrue);
  });

  test('the address away counts as much', () async {
    await HomeNames.look(url);
    await service.saveSettings(
      SettingsModel(
        instances: [
          radarr.copyWith(
            url: 'http://nas.local:7878',
            away: const ConnectionAddress(url: url),
          ),
        ],
      ),
      previous: before,
    );
    await restart();
    expect(HomeNames.isGuarded(uri), isTrue);
  });

  test('another save keeps it, and the last address with it lets go', () async {
    await HomeNames.look(url);
    await service.saveSettings(saved, previous: before);
    final dark = saved.copyWith(themeMode: AppThemeMode.dark);
    await service.saveSettings(dark, previous: saved);
    expect(HomeNames.isGuarded(uri), isTrue);

    await service.saveSettings(before, previous: dark);
    expect(HomeNames.isGuarded(uri), isFalse);
    expect(prefs.getKeys(), isNot(contains('home_names')));
  });

  test('an address saved before the fields refused any goes on as it did, '
      'even once its name was seen at home', () async {
    await service.saveSettings(saved, previous: before);
    expect(HomeNames.isGuarded(uri), isFalse);

    await HomeNames.look(url);
    final dark = saved.copyWith(themeMode: AppThemeMode.dark);
    await service.saveSettings(dark, previous: saved);
    expect(HomeNames.isGuarded(uri), isFalse);
  });

  test('forgetting everything forgets the names', () async {
    await HomeNames.look(url);
    await service.saveSettings(saved, previous: before);
    await service.clearAll();
    expect(HomeNames.isGuarded(uri), isFalse);
    await restart();
    expect(HomeNames.isGuarded(uri), isFalse);
  });
}
