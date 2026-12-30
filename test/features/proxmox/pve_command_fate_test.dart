import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/proxmox/data/pve_command_fate.dart';
import 'package:cupola/features/proxmox/data/pve_failures.dart';

void main() {
  DioException failed(DioExceptionType type) =>
      DioException(requestOptions: RequestOptions(), type: type);
  PveRefused refused(String message) =>
      PveRefused(status: 500, message: message);

  test('no answer after it was sent: nobody knows', () {
    expect(
      pveCommandFate(failed(DioExceptionType.receiveTimeout)),
      PveCommandFate.unknown,
    );
    expect(
      pveCommandFate(const PveNodeUnanswered('pve')),
      PveCommandFate.unknown,
    );
  });

  test('the machine took too long to take it: nobody knows', () {
    for (final command in ['guest-exec', 'human-monitor-command']) {
      expect(
        pveCommandFate(
          refused("VM 1 qmp command '$command' failed - got timeout"),
        ),
        PveCommandFate.unknown,
      );
    }
  });

  test('refused, held back, or the agent not found: it did not run', () {
    for (final error in [
      refused('QEMU guest agent is not running'),
      refused("VM 1 qga command 'guest-ping' failed - got timeout"),
      refused("VM 1 qga command 'guest-exec' failed - No such file"),
      const PveInsecureTransport(),
      failed(DioExceptionType.connectionError),
    ]) {
      expect(pveCommandFate(error), PveCommandFate.notRun, reason: '$error');
    }
  });

  test('taken on, whatever stopped the reading of its end: it started', () {
    for (final cause in [
      failed(DioExceptionType.connectionError),
      refused('Permission check failed'),
    ]) {
      expect(
        pveCommandFate(PveCommandUnfollowed(4242, cause)),
        PveCommandFate.started,
      );
    }
  });
}
