import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/settings/data/service_connection_provider.dart';
import 'package:cupola/features/settings/domain/connection_presentation.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../../../test_helpers/home_names.dart';
import '../../../test_helpers/real_network.dart';

/// `Use http` for a name on a real domain: the probe that finds the port
/// serving plain http also asks where the name leads, so the remedy is there
/// when that is home and only then (issue 22).
void main() {
  useRealNetwork();

  Future<String?> offeredFor(List<String> addresses) async {
    answerNames({'radarr.example.com': addresses});
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) => request.response.close());
    final finding = await IOOverrides.runZoned(
      () => probeUntrustedCertificate('radarr.example.com:7878'),
      socketConnect:
          (
            host,
            port, {
            Object? sourceAddress,
            int sourcePort = 0,
            Duration? timeout,
          }) => Zone.root.run(
            () => Socket.connect(InternetAddress.loopbackIPv4, server.port),
          ),
    );
    expect(finding, isA<PlainHttpPort>());
    return plainHttpAddress(ServiceKey.radarr, 'radarr.example.com:7878');
  }

  test('is offered where the name leads home', () async {
    expect(
      await offeredFor(['192.168.1.20']),
      'http://radarr.example.com:7878',
    );
  });

  test('is not where it leads outside', () async {
    expect(await offeredFor(['203.0.113.7']), isNull);
  });
}
