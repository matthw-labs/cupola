import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/platform/browser_opener.dart';
import 'package:cupola/core/utils/url_utils.dart';
import 'package:cupola/features/settings/data/connection_reach_provider.dart';

/// Opens [path] of connection [instanceId]'s own web pages in the browser: the
/// way out to what this app does not carry (an \*arr's settings, its health
/// checks). At the address the connection is reached at now, since away from
/// home the one at home would not open.
///
/// False when the connection is gone or nothing could open the page, so the
/// caller can say so.
Future<bool> openServicePage(
  BuildContext context, {
  required String instanceId,
  required String path,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final base = container.read(connectionReachProvider(instanceId))?.url ?? '';
  return openServiceAddress(context, UrlUtils.buildUrl(base, path));
}

/// Opens [address], a service's own pages, in the browser: for a connection
/// still being typed, which has nothing saved to be reached at.
Future<bool> openServiceAddress(BuildContext context, String address) async {
  final page = Uri.tryParse(UrlUtils.normalizeBaseUrl(address));
  if (page == null || !UrlUtils.isLaunchableWebUri(page)) return false;
  return ProviderScope.containerOf(
    context,
    listen: false,
  ).read(browserOpenerProvider).open(page);
}
