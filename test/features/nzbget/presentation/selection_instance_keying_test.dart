import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/deluge/presentation/deluge_provider.dart';
import 'package:cupola/features/nzbget/presentation/nzbget_provider.dart';
import 'package:cupola/features/qbittorrent/presentation/qbittorrent_provider.dart';
import 'package:cupola/features/sabnzbd/presentation/sabnzbd_provider.dart';
import 'package:cupola/features/transmission/presentation/transmission_provider.dart';

void main() {
  test('a selection made on one connection is empty on another', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final subscriptions = [
      container.listen(selectedNzbgetIdsProvider('a'), (_, _) {}),
      container.listen(selectedNzbgetIdsProvider('b'), (_, _) {}),
      container.listen(selectedSabnzbdIdsProvider('a'), (_, _) {}),
      container.listen(selectedSabnzbdIdsProvider('b'), (_, _) {}),
      container.listen(selectedTransmissionIdsProvider('a'), (_, _) {}),
      container.listen(selectedTransmissionIdsProvider('b'), (_, _) {}),
      container.listen(selectedDelugeHashesProvider('a'), (_, _) {}),
      container.listen(selectedDelugeHashesProvider('b'), (_, _) {}),
      container.listen(selectedTorrentHashesProvider('a'), (_, _) {}),
      container.listen(selectedTorrentHashesProvider('b'), (_, _) {}),
    ];
    addTearDown(() {
      for (final subscription in subscriptions) {
        subscription.close();
      }
    });

    container.read(selectedNzbgetIdsProvider('a').notifier).state = {1, 2};
    container.read(selectedSabnzbdIdsProvider('a').notifier).state = {'x'};
    container.read(selectedTransmissionIdsProvider('a').notifier).state = {'y'};
    container.read(selectedDelugeHashesProvider('a').notifier).state = {'w'};
    container.read(selectedTorrentHashesProvider('a').notifier).state = {'z'};

    expect(container.read(selectedNzbgetIdsProvider('a')), {1, 2});
    expect(container.read(selectedNzbgetIdsProvider('b')), isEmpty);
    expect(container.read(selectedSabnzbdIdsProvider('a')), {'x'});
    expect(container.read(selectedSabnzbdIdsProvider('b')), isEmpty);
    expect(container.read(selectedTransmissionIdsProvider('a')), {'y'});
    expect(container.read(selectedTransmissionIdsProvider('b')), isEmpty);
    expect(container.read(selectedDelugeHashesProvider('a')), {'w'});
    expect(container.read(selectedDelugeHashesProvider('b')), isEmpty);
    expect(container.read(selectedTorrentHashesProvider('a')), {'z'});
    expect(container.read(selectedTorrentHashesProvider('b')), isEmpty);
  });
}
