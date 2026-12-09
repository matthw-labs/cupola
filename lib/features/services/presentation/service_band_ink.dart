import 'package:flutter/widgets.dart';

import 'package:cupola/core/service_theme.dart';
import 'package:cupola/core/widgets/service_tab_bar.dart'
    show ServiceBandSurface;
import 'package:cupola/features/settings/domain/service_key.dart';

/// A service's accent as ink on the header it sits in: the lit band on a
/// desktop window, the plain surface on a phone.
///
/// The raw accent is measured nowhere (the monochrome rule): a band action's
/// glyph is the service's own mark, so it walks its accent against the surface
/// that actually sits behind it. Every download client's header action (the
/// torrents' Add, the usenet agents' own) reads this one answer rather than
/// spelling the walk again.
Color serviceBandInk(BuildContext context, ServiceKey service) =>
    ServiceTheme.onTint(
      service.accent,
      surface: ServiceBandSurface.of(context),
      tintAlpha: 0,
    );
