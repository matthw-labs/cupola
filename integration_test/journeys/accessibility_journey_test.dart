/// Every page of the big house, for whoever cannot read a phone as it comes.
///
/// ~~~bash
/// python3 test/e2e/testlab/testlab.py journeys accessibility --set large-text --set bold-text
/// ~~~
///
/// `--set` sets the phone up, not the app (`phone_settings.py`), so this is the
/// size, the weight and the scaling a person's own phone would ask for. Without
/// it the same pages are held at the size they come in.
///
/// The widget tests hold each piece on its own, with data made for it. This
/// goes down the pages as they are, drawn from real servers, and asks of each
/// that nothing overflows, that what can be tapped has a name and room for a
/// finger, and that nothing is said as a sign (`62%`, a dash), or said twice.
@Tags(['e2e'])
library;

import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:cupola/core/spoken_semantics.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import 'testlab_journey_harness.dart';

/// The rooms that are no service's.
const _rooms = [
  '/home',
  '/home/edit',
  '/discover',
  '/discover/calendar',
  '/activity',
  '/activity/downloads',
  '/activity/requests',
  '/stack',
];

const _settings = [
  '/settings',
  '/settings/connections',
  '/settings/appearance',
  '/settings/notifications',
  '/settings/home',
  '/settings/region',
  '/settings/certificates',
];

/// The titles every kind of page is opened on. The catalogue is the lab's.
const _titles = ['/media/movie/10378', '/media/movie/329865', '/media/tv/1437'];

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final all = LabEndpoints.ports.keys.toSet();

  testWidgets('the rooms', (tester) => _visit(tester, all, _rooms));
  testWidgets('Settings', (tester) => _visit(tester, all, _settings));
  testWidgets('a title', (tester) => _visit(tester, all, _titles));
  for (final service in all) {
    testWidgets(service.title, (tester) {
      final tabs = tabsFor(service);
      final room = ServiceRoutes.forService(service);
      return _visit(
        tester,
        {service},
        [
          if (tabs == null)
            room
          else
            ...tabs.map((tab) => '$room/${tab.segment}'),
          ServiceRoutes.settingsFor(service),
        ],
      );
    });
  }
}

/// Opens the app on [services], goes down each of [pages], and says everything
/// that is wrong at once: one line a flaw, with the pages it is on.
Future<void> _visit(
  WidgetTester tester,
  Set<ServiceKey> services,
  List<String> pages,
) async {
  final semantics = tester.ensureSemantics();
  final flaws = <String, Set<String>>{};
  var page = 'opening';
  void flaw(String what) => flaws.putIfAbsent(what, () => {}).add(page);

  final report = FlutterError.onError;
  FlutterError.onError = (details) {
    if (!_isFlutters(details)) flaw(_said(details));
  };
  try {
    final app = await LabApp.asOperator(tester, services: services);
    for (page in pages) {
      await app.go(tester, page);
      for (var down = 0; down < 8; down++) {
        _read(tester, flaw);
        final before = _where(tester);
        await tester.dragFrom(
          tester.getCenter(find.byType(Directionality).first),
          const Offset(0, -420),
        );
        await settle(tester, const Duration(milliseconds: 700));
        if (listEquals(before, _where(tester))) break;
      }
    }
  } finally {
    FlutterError.onError = report;
    semantics.dispose();
  }
  final lines = [
    for (final MapEntry(key: what, value: pages) in flaws.entries)
      '$what\n      on ${pages.join(', ')}',
  ];
  expect(lines, isEmpty, reason: '\n  ${lines.join('\n  ')}\n');
}

/// Where every list on the page has got to: a drag that moves none of them has
/// reached the end.
List<double> _where(WidgetTester tester) => [
  for (final state in tester.stateList<ScrollableState>(
    find.byType(Scrollable),
  ))
    if (state.position.hasPixels && state.position.axis == Axis.vertical)
      state.position.pixels,
];

/// Flutter's own fault, for now: while a form comes and goes, 3.50 can lose its
/// place in the middle of an update of the semantics tree. It is mended after
/// it (flutter/flutter#195316): with the version that has it, this goes.
bool _isFlutters(FlutterErrorDetails details) =>
    details.exceptionAsString().startsWith('Null check operator') &&
    '${details.stack}'.split('\n').first.contains('_RenderObjectSemantics.');

/// What Flutter complained of, and whose line it was: the widget it names, or
/// the first of ours on the way there.
String _said(FlutterErrorDetails details) {
  final ours = RegExp(
    r'cupola/(?:lib/)?((?:core|features|demo)/\S+\.dart:\d+)',
  );
  final named = RegExp(r'/lib/(\S+\.dart:\d+)');
  final place =
      named.firstMatch(details.toString().replaceAll(RegExp(r'\n\s*'), '')) ??
      ours.firstMatch('${details.stack}');
  final said = details.exceptionAsString().split('\n').first;
  if (place != null) return '$said (${place.group(1)})';
  // Flutter's own code, all the way down: where it was is all there is.
  final frames = '${details.stack}'.split('\n').take(8);
  return '$said\n      ${frames.join('\n      ')}';
}

void _read(WidgetTester tester, void Function(String) flaw) {
  for (final view in tester.binding.renderViews) {
    final root = view.owner?.semanticsOwner?.rootSemanticsNode;
    if (root != null) _node(view.flutterView, root, flaw);
  }
}

void _node(
  ui.FlutterView view,
  SemanticsNode node,
  void Function(String) flaw,
) {
  node.visitChildren((child) {
    _node(view, child, flaw);
    return true;
  });
  if (node.isMergedIntoParent || node.isInvisible) return;
  final data = node.getSemanticsData();
  if (data.flagsCollection.isHidden) return;

  // As the phone gets it: `CupolaBinding` is the app's, and a test has its own.
  final spoken = [data.label, data.value, data.hint, data.tooltip]
      .where((text) => text.isNotEmpty)
      .map(spokenByPhone)
      .join(' / ')
      .replaceAll('\n', ' ');
  if (RegExp('[%—·]').hasMatch(spoken)) flaw('spoken as a sign: "$spoken"');

  // A name that says what its parts say again right after it.
  final facts = '${data.label}, ${data.value}'.split(RegExp(r', |\n')).toSet();
  node.visitChildren((child) {
    final part = child.getSemanticsData();
    final again =
        part.actions == 0 &&
        part.label.isNotEmpty &&
        part.label.split(RegExp(r', |\n')).every(facts.contains);
    if (again) flaw('said twice: "$spoken"');
    return !again;
  });

  final taps =
      data.hasAction(SemanticsAction.tap) ||
      data.hasAction(SemanticsAction.longPress);
  if (!taps) return;
  final box = _onScreen(view, node);
  if (spoken.isEmpty && !data.flagsCollection.isTextField) {
    flaw('no name: ${box == null ? 'off the edge' : _size(box.size)}');
  }
  if (box != null && (box.width < 43.99 || box.height < 43.99)) {
    flaw('small for a finger, ${_size(box.size)}: "$spoken"');
  }
}

String _size(Size size) =>
    '${size.width.toStringAsFixed(1)} by ${size.height.toStringAsFixed(1)}';

/// The node's box in points, or null when a list or the screen's edge cuts it:
/// what is left of it there says nothing of its size.
Rect? _onScreen(ui.FlutterView view, SemanticsNode node) {
  bool cut(Rect box, Rect by) =>
      box.left < by.left + 0.5 ||
      box.top < by.top + 0.5 ||
      box.right > by.right - 0.5 ||
      box.bottom > by.bottom - 0.5;
  var box = node.rect;
  for (final clip in [node.parentSemanticsClipRect, node.parentPaintClipRect]) {
    if (clip != null && cut(box, clip)) return null;
  }
  for (SemanticsNode? at = node; at != null; at = at.parent) {
    final transform = at.transform;
    if (transform != null) box = MatrixUtils.transformRect(transform, box);
    if (at != node &&
        at.flagsCollection.hasImplicitScrolling &&
        cut(box, at.rect)) {
      return null;
    }
  }
  if (cut(box, Offset.zero & view.physicalSize)) return null;
  final points = view.devicePixelRatio;
  return Rect.fromLTRB(
    box.left / points,
    box.top / points,
    box.right / points,
    box.bottom / points,
  );
}
