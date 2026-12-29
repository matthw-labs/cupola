/// What Proxmox keeps as lists of things, and what one can do to them: users,
/// storages, firewall rules, backup jobs. Each is a declaration, read by one
/// page.
library;

import 'package:cupola/core/status/media_status.dart' show StatusTone;
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/features/proxmox/domain/pve_access.dart';
import 'package:cupola/features/proxmox/domain/pve_form.dart';
import 'package:cupola/features/proxmox/domain/pve_version.dart';

typedef PveRow = Map<String, dynamic>;

/// What to do once a command was sent.
enum PveFollow {
  /// It is done when it answers.
  none,

  /// It is a task of seconds: wait for its end.
  wait,

  /// It is a task of minutes: open its page.
  page,
}

/// How sure one has to be before a command goes.
enum PveCare {
  /// It goes at once.
  none,

  /// It asks.
  ask,

  /// It asks for the name of the thing to be typed: it destroys data, or cuts
  /// the way back to the server.
  typed,
}

/// One entry of Proxmox's administration: a list, a set of settings, a report,
/// something to do, or a page of its own.
sealed class PveEntry {
  const PveEntry();

  String get title;

  /// A sentence for what it is about.
  String? get about => null;
}

/// One thing to do to a row, or to the thing a page is about.
final class PveCommand extends PveEntry {
  const PveCommand({
    required this.label,
    required this.path,
    this.verb = 'POST',
    this.body = const {},
    this.form,
    this.held,
    this.need,
    this.care = PveCare.none,
    this.warning,
    this.options = const [],
    this.follow = PveFollow.none,
    this.doing,
    this.done,
    this.when,
    this.submit,
    this.leaves = false,
  });

  /// The verb and its object: `Clone VM`.
  final String label;
  final String verb;

  @override
  String get title => label;

  /// With the values of the row and of the page in braces.
  final String path;

  /// What is always sent.
  final Map<String, Object?> body;

  /// What to ask before it goes, for a command that has parameters.
  final PveForm? form;

  /// What the form starts from, out of the row.
  final PveRow Function(PveRow row)? held;
  final PveNeed? need;
  final PveCare care;

  /// The consequence, said where it asks.
  final String? warning;

  /// The switches of the question, by parameter.
  final List<PveConfirmSwitch> options;
  final PveFollow follow;

  /// The word while it runs: `Cloning`.
  final String? doing;

  /// The sentence once it is done: `Snapshot deleted`.
  final String? done;

  /// Whether the row has it.
  final bool Function(PveRow row)? when;

  /// The words of the form's button, where they are not [label].
  final String? submit;

  /// Whether the thing is gone afterwards, and its page with it.
  final bool leaves;

  bool isFor(PveRow row) => when?.call(row) ?? true;

  PveControl get control => pveControlFor(verb, path.replaceAll('{vmid}', '1'));
}

/// A switch in the question a command asks.
class PveConfirmSwitch {
  const PveConfirmSwitch(
    this.parameter,
    this.label, {
    this.detail,
    this.on = false,
    this.assumed = false,
    this.since,
  });

  final String parameter;
  final String label;
  final String? detail;
  final bool on;

  /// Whether Proxmox does it when nobody says. Leaving the switch off has to
  /// be sent then: silence would do it all the same.
  final bool assumed;

  /// The first release that takes it: an older one refuses the whole command
  /// for a parameter it does not know.
  final PveVersion? since;
}

/// What the answers to [switches] send to a server of [version]. An unknown
/// release is taken for a new one.
Map<String, Object?> pveSwitched(
  List<PveConfirmSwitch> switches,
  Map<String, bool> picked,
  PveVersion? version,
) => {
  for (final one in switches)
    if (picked[one.parameter] case final on? when on || one.assumed)
      if (one.since == null ||
          version == null ||
          version.compareTo(one.since!) >= 0)
        one.parameter: on,
};

/// A list of things of one kind.
final class PveCollection extends PveEntry {
  const PveCollection({
    required this.title,
    required this.noun,
    required this.path,
    required this.idKey,
    required this.name,
    this.alsoBy = const [],
    this.plural,
    this.about,
    this.item,
    this.create,
    this.createVerb = 'POST',
    this.updateVerb = 'PUT',
    this.form,
    this.editForm,
    this.canCreate = true,
    this.canEdit = true,
    this.canDelete = true,
    this.detail,
    this.tone,
    this.stateWord,
    this.need,
    this.query = const {},
    this.parse,
    this.adapt,
    this.readsItem = true,
    this.deleteCare = PveCare.ask,
    this.deleteWarning,
    this.deleteOptions = const [],
    this.deleteBody = const {},
    this.deleteFollow = PveFollow.none,
    this.follow = PveFollow.none,
    this.commands = const [],
    this.pageCommands = const [],
    this.children = const [],
    this.log,
    this.scopeOf,
    this.empty,
    this.ordered = false,
    this.facts,
    this.after,
    this.until,
  });

  /// The last major release that has it, for what a later one replaced.
  final int? until;

  /// `Users`, `user` and, where adding an s will not do, the plural.
  @override
  final String title;
  final String noun;
  final String? plural;
  @override
  final String? about;

  /// Where the list is read, with the values of the page in braces.
  final String path;

  /// The key of a row that names it in a path.
  final String idKey;

  /// The other keys that tell one row from another, where [idKey] does not do
  /// it alone: a path has as many permissions as it was given.
  final List<String> alsoBy;

  /// The path of one row. `$path/{idKey}` unless said otherwise.
  final String? item;

  /// Where creating goes, when it is not [path]. The form's own values fill
  /// its braces.
  final String? create;
  final String createVerb;
  final String updateVerb;
  final PveForm? form;

  /// The form of a row that exists, where it is another one.
  final PveForm? editForm;
  final bool canCreate;
  final bool canEdit;
  final bool canDelete;

  /// What the row says.
  final String Function(PveRow row) name;
  final List<String?> Function(PveRow row)? detail;
  final StatusTone? Function(PveRow row)? tone;
  final String? Function(PveRow row)? stateWord;

  /// The privilege its writes need.
  final PveNeed? need;
  final Map<String, String> query;

  /// The rows of an answer that is not a plain list.
  final List<PveRow> Function(Object? body)? parse;

  /// The change a row takes before anything reads it.
  final PveRow Function(PveRow row)? adapt;

  /// Whether one row is read again on its own before it is edited: the list
  /// says less than the row does.
  final bool readsItem;
  final PveCare deleteCare;
  final String? deleteWarning;
  final List<PveConfirmSwitch> deleteOptions;

  /// What deleting always sends, with the row's values in braces.
  final Map<String, Object?> deleteBody;
  final PveFollow deleteFollow;

  /// What creating and saving end in.
  final PveFollow follow;

  /// What else a row can do, and what the list itself can.
  final List<PveCommand> commands;
  final List<PveCommand> pageCommands;

  /// The lists inside a row: the rules of a group.
  final List<PveCollection> children;

  /// What Proxmox wrote while it worked on a row, opened from the row's page.
  final PveReport? log;

  /// What a row's children find in the braces of their paths, beside the row's
  /// id.
  final Map<String, String> Function(PveRow row)? scopeOf;

  /// The sentence of an empty list.
  final String? empty;

  /// Whether the order of the rows says something and can be changed: firewall
  /// rules, first match first.
  final bool ordered;

  /// What a row says when it is opened and cannot be edited: every fact, by
  /// its name. Null shows the row's own keys.
  final List<(String, String?)> Function(PveRow row)? facts;

  /// A sentence once something was saved: a change that waits for `Apply`.
  final String? after;

  List<PveRow> rowsOf(Object? body) => [
    for (final row in parse?.call(body) ?? pveRows(body))
      adapt?.call(row) ?? row,
  ];

  /// Whether the two are the same thing, read at two moments.
  bool isSame(PveRow a, PveRow b) =>
      [idKey, ...alsoBy].every((key) => '${a[key]}' == '${b[key]}');

  String get many => plural ?? '${noun}s';
  String get itemPath => item ?? '$path/{$idKey}';

  /// The names a path of this collection takes from the row: its id and
  /// whatever else the row says.
  Map<String, String> scopeWith(Map<String, String> scope, PveRow row) => {
    ...scope,
    for (final entry in row.entries)
      if (entry.value is String || entry.value is num)
        entry.key: '${entry.value}',
    ...?scopeOf?.call(row),
  };
}

/// One set of settings: the options of the datacenter, the firewall of a node.
final class PveSettings extends PveEntry {
  const PveSettings({
    required this.title,
    required this.path,
    required this.form,
    this.about,
    this.save,
    this.verb = 'PUT',
    this.need,
    this.adapt,
    this.rowOf,
    this.after,
    this.follow = PveFollow.none,
  });

  @override
  final String title;
  @override
  final String? about;

  /// Where they are read.
  final String path;

  /// Where they are saved, when it is elsewhere.
  final String? save;
  final String verb;
  final PveForm form;
  final PveNeed? need;
  final PveRow Function(PveRow row)? adapt;

  /// The settings in an answer that is not a plain map.
  final PveRow Function(Object? body)? rowOf;
  final String? after;
  final PveFollow follow;

  PveRow read(Object? body) {
    final row = rowOf?.call(body) ?? mapOrNull(body) ?? const {};
    return adapt?.call(row) ?? row;
  }
}

/// Something Proxmox says that nobody edits: facts by their names, or lines of
/// text.
final class PveReport extends PveEntry {
  const PveReport({
    required this.title,
    required this.path,
    this.about,
    this.query = const {},
    this.facts,
    this.lines,
    this.isLog = false,
    this.empty,
    this.commands = const [],
    this.wait,
  });

  /// A log Proxmox gives by pages, each line with its number.
  const PveReport.log({
    required this.title,
    required this.path,
    this.about,
    this.empty,
  }) : query = const {},
       facts = null,
       lines = null,
       isLog = true,
       commands = const [],
       wait = null;

  @override
  final String title;
  @override
  final String? about;
  final String path;
  final Map<String, String> query;

  /// The facts in the answer. With neither this nor [lines], every key of it.
  final List<(String, String?)> Function(Object? body)? facts;

  /// The text in the answer, a line at a time.
  final List<String> Function(Object? body)? lines;
  final bool isLog;
  final String? empty;
  final List<PveCommand> commands;

  /// How long it can take, for the ones Proxmox has to work out.
  final Duration? wait;
}

/// The pages Proxmox's administration has that are not a list, a form or a
/// report.
enum PvePage {
  allowance('What Cupola may do', 'How far it goes on this server'),
  cluster('Cluster', 'The nodes, their votes and how another joins'),
  highAvailability('Status', 'What it is watching, and where'),
  network('Network', 'The cards and the bridges of the node'),
  updates('Updates', 'What there is to install'),
  repositories('Repositories', 'Where updates come from'),
  disks('Disks', 'The drives and how healthy they are'),
  templates('Container templates', 'Systems to make a container from'),
  certificates('Certificates', 'What proves this is the node'),
  subscription('Subscription', 'The support key of the node'),
  rootOnly('Only from the shell', 'What Proxmox gives root alone'),
  clusterRootOnly('Only from the shell', 'What Proxmox gives root alone');

  const PvePage(this.title, this.about);

  final String title;
  final String about;
}

final class PvePageEntry extends PveEntry {
  const PvePageEntry(this.page);

  final PvePage page;

  @override
  String get title => page.title;

  @override
  String? get about => page.about;
}

/// Entries that go together: the firewall, the permissions.
class PveArea {
  const PveArea(this.title, this.entries, {this.about, this.from = 0});

  /// The entries a server of [major] has. All of them while its version is not
  /// known: a line too many explains itself, one missing does not.
  List<PveEntry> entriesFor(int? major) => [
    for (final entry in entries)
      if (major == null ||
          entry is! PveCollection ||
          entry.until == null ||
          major <= entry.until!)
        entry,
  ];

  final String title;
  final String? about;
  final List<PveEntry> entries;

  /// The first release that has it, by its major number.
  final int from;
}

/// The privileges [need] asks for, on the paths the page is about.
PveNeed? pveNeedFor(PveNeed? need, Map<String, String?> scope) => need == null
    ? null
    : PveNeed([
        for (final path in need.paths)
          path.replaceAllMapped(
            RegExp(r'\{([^}]+)\}'),
            (match) => scope[match.group(1)!] ?? match.group(0)!,
          ),
      ], need.anyOf);

bool pveOn(Object? value) => '$value' == '1' || value == true;
