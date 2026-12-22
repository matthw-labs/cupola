import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/features/containers/domain/models/managed_container.dart';
import 'package:cupola/features/containers/domain/models/managed_stack.dart';

/// One picture per condition, the ones Unraid's containers wear.
IconData containerGlyph(ContainerCondition condition) => switch (condition) {
  ContainerCondition.running => Symbols.play_circle_rounded,
  ContainerCondition.starting => Symbols.hourglass_top_rounded,
  ContainerCondition.unhealthy => Symbols.monitor_heart_rounded,
  ContainerCondition.paused => Symbols.pause_circle_rounded,
  ContainerCondition.stopped => Symbols.stop_circle_rounded,
  ContainerCondition.exitedUnexpectedly ||
  ContainerCondition.dead => Symbols.error_rounded,
  ContainerCondition.restarting => Symbols.sync_problem_rounded,
  ContainerCondition.created => Symbols.schedule_rounded,
  ContainerCondition.unknown => Symbols.help_rounded,
};

/// A stack is the stacked sheets whatever it is doing: the tone says how it
/// stands, and its second line which container is at fault.
const IconData stackGlyph = Symbols.layers_rounded;

/// The one command a row carries, start or stop, in the ring Unraid's and
/// TrueNAS's rows draw it in: alone at the end of a row, the bare square is
/// small enough to miss.
IconData rowCommandGlyph({required bool starts}) =>
    starts ? Symbols.play_circle_rounded : Symbols.stop_circle_rounded;

/// The pictures of the commands beside their words on a page's bar, the same on
/// a stack and on a container.
IconData stackVerbGlyph(StackVerb verb) => switch (verb) {
  StackVerb.start => Symbols.play_arrow_rounded,
  StackVerb.stop => Symbols.stop_rounded,
  StackVerb.restart => Symbols.restart_alt_rounded,
  StackVerb.update => Symbols.system_update_alt_rounded,
};

IconData containerVerbGlyph(ContainerVerb verb) => switch (verb) {
  ContainerVerb.start => Symbols.play_arrow_rounded,
  ContainerVerb.stop => Symbols.stop_rounded,
  ContainerVerb.restart => Symbols.restart_alt_rounded,
};
