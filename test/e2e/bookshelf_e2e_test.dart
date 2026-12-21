@Tags(['e2e'])
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/api/api_client.dart';
import 'package:cupola/features/readarr/data/readarr_service.dart';
import 'package:cupola/features/readarr/domain/readarr_server.dart';
import 'package:cupola/features/settings/data/service_status_probe.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// A Bookshelf reached as a Readarr connection: the fork keeps Readarr's v1
/// API and its name, so the client, the connection test and the reads are the
/// same ones. Runs against the `bookshelf` container of
/// docker-compose.e2e.yml. Auto-skipped unless `--tags e2e --run-skipped`.
///
/// A fresh Bookshelf holds no author, so this proves the transport, the
/// identity and the shape of the envelopes, not a library.
void main() {
  const url = 'http://127.0.0.1:8788';
  late ApiClient client;
  late ReadarrService service;

  setUpAll(() {
    client = ApiClient(baseUrl: url, apiKey: 'test-key');
    service = ReadarrService(client);
  });

  tearDownAll(() => client.close());

  test(
    'the connection test takes it for the Readarr it stands in for',
    () async {
      // Throws when the server does not name itself Readarr: the day the fork
      // renames itself, a Bookshelf would be turned away as a wrong address.
      final version = await readServiceStatus(
        client,
        ServiceKey.readarr,
        url: url,
      );
      expect(version, startsWith('0.4.'));
    },
  );

  test('it says it is a Bookshelf', () async {
    expect(await service.getServer(), ReadarrServer.bookshelf);
  });

  test('the reads behind the tabs answer', () async {
    expect(await service.getAuthorsOrThrow(), isEmpty);
    expect((await service.getQueuePage()).total, 0);
    expect((await service.getMissingPage()).total, 0);
    expect((await service.getCutoffPage()).total, 0);
    expect((await service.getHistoryPage()).total, 0);
    expect(await service.getQualityProfilesOrThrow(), isNotEmpty);
    expect(await service.getMetadataProfilesOrThrow(), isNotEmpty);
  });

  test('a wrong key is refused', () async {
    final stranger = ApiClient(baseUrl: url, apiKey: 'not-the-key');
    addTearDown(stranger.close);
    await expectLater(
      ReadarrService(stranger).getAuthorsOrThrow(),
      throwsA(anything),
    );
  });
}
