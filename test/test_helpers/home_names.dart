import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/network/home_names.dart';

/// Answers the app's lookups from [names] until the test ends: a name not in
/// it does not resolve. A widget test needs it wherever an `http://` name on a
/// real domain is typed, since a real lookup never ends under its clock.
void answerNames([Map<String, List<String>> names = const {}]) {
  HomeNames.reset(
    lookup: (host) async => switch (names[host]) {
      final addresses? => [for (final a in addresses) InternetAddress(a)],
      null => throw SocketException('no address for $host'),
    },
  );
  addTearDown(HomeNames.reset);
}
