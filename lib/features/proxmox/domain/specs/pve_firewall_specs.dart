/// The firewall, which Proxmox keeps on four levels with one shape: the
/// datacenter, a node, a guest and a virtual network. A [PveFirewall] says
/// which of its lists a level has.
library;

import 'package:cupola/core/status/media_status.dart' show StatusTone;
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/features/proxmox/domain/pve_access.dart';
import 'package:cupola/features/proxmox/domain/pve_collection.dart';
import 'package:cupola/features/proxmox/domain/pve_form.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_sources.dart';

enum PveFirewallLevel { cluster, node, guest, vnet }

/// The firewall of one level, under [base] (`/cluster/firewall`).
class PveFirewall {
  const PveFirewall(this.level, this.base, this.need);

  final PveFirewallLevel level;
  final String base;
  final PveNeed need;

  bool get isCluster => level == PveFirewallLevel.cluster;

  PveSettings get options => PveSettings(
    title: 'Firewall options',
    path: '$base/options',
    need: need,
    form: switch (level) {
      PveFirewallLevel.cluster => _clusterOptions,
      PveFirewallLevel.node => _nodeOptions,
      PveFirewallLevel.guest => _guestOptions,
      PveFirewallLevel.vnet => _vnetOptions,
    },
  );

  PveCollection get rules => _rules(
    base: '$base/rules',
    need: need,
    directions: switch (level) {
      PveFirewallLevel.vnet => const ['forward', 'group'],
      PveFirewallLevel.guest => const ['in', 'out', 'group'],
      _ => const ['in', 'out', 'forward', 'group'],
    },
  );

  /// The datacenter's rules in groups, which every level can use.
  PveCollection? get groups => !isCluster
      ? null
      : PveCollection(
          title: 'Security groups',
          noun: 'security group',
          about: 'Rules kept together, to use on a node or a guest at once.',
          path: '$base/groups',
          idKey: 'group',
          name: (row) => '${row['group']}',
          detail: (row) => [stringOrNull(row['comment'])],
          need: need,
          canEdit: false,
          readsItem: false,
          deleteWarning: 'Delete its rules first, then the group.',
          empty: 'No security groups.',
          commands: [
            _rename('security group', path: '$base/groups', from: 'group'),
          ],
          form: const PveForm(
            sections: [
              PveSection('Group', [
                PveText('group', 'Name', required: true, on: PveOn.create),
                PveText('comment', 'Comment'),
              ]),
            ],
          ),
          children: [
            _rules(
              base: '$base/groups/{group}',
              need: need,
              directions: const ['in', 'out', 'forward'],
            ),
          ],
        );

  /// Names for addresses. A node and a virtual network have none of their own.
  PveCollection? get aliases =>
      level == PveFirewallLevel.node || level == PveFirewallLevel.vnet
      ? null
      : PveCollection(
          title: 'Aliases',
          noun: 'alias',
          plural: 'aliases',
          about: 'A name for an address or a network, to use in the rules.',
          path: '$base/aliases',
          idKey: 'name',
          name: (row) => '${row['name']}',
          detail: (row) => [
            stringOrNull(row['cidr']),
            stringOrNull(row['comment']),
          ],
          need: need,
          empty: 'No aliases.',
          form: const PveForm(
            clear: PveClear.empty,
            // Proxmox writes the alias again whole: a comment left out goes.
            always: ['cidr', 'comment'],
            sections: [
              PveSection('Alias', [
                PveText('name', 'Name', required: true, on: PveOn.create),
                PveText(
                  'cidr',
                  'Address or network',
                  required: true,
                  kind: PveTextKind.address,
                  hint: '192.168.1.0/24',
                ),
                PveText('comment', 'Comment'),
              ]),
            ],
          ),
          commands: [_rename('alias', path: '$base/aliases/{name}')],
        );

  PveCollection? get ipSets =>
      level == PveFirewallLevel.node || level == PveFirewallLevel.vnet
      ? null
      : PveCollection(
          title: 'IP sets',
          noun: 'IP set',
          about: 'Many addresses under one name, to use in the rules.',
          path: '$base/ipset',
          idKey: 'name',
          name: (row) => '${row['name']}',
          detail: (row) => [stringOrNull(row['comment'])],
          need: need,
          canEdit: false,
          readsItem: false,
          deleteOptions: const [
            PveConfirmSwitch('force', 'Delete the addresses in it too'),
          ],
          empty: 'No IP sets.',
          commands: [_rename('IP set', path: '$base/ipset', from: 'name')],
          form: const PveForm(
            sections: [
              PveSection('IP set', [
                PveText('name', 'Name', required: true, on: PveOn.create),
                PveText('comment', 'Comment'),
              ]),
            ],
          ),
          children: [
            PveCollection(
              title: 'Addresses',
              noun: 'address',
              plural: 'addresses',
              path: '$base/ipset/{name}',
              idKey: 'cidr',
              name: (row) => '${row['cidr']}',
              detail: (row) => [
                pveOn(row['nomatch']) ? 'Left out of the set' : null,
                stringOrNull(row['comment']),
              ],
              need: need,
              empty: 'No addresses in this set.',
              form: const PveForm(
                clear: PveClear.empty,
                sections: [
                  PveSection('Address', [
                    PveText(
                      'cidr',
                      'Address or network',
                      required: true,
                      on: PveOn.create,
                      kind: PveTextKind.address,
                      hint: '10.0.0.0/8',
                    ),
                    PveFlag(
                      'nomatch',
                      'Leave it out of the set',
                      help: 'For an address inside a network that is in it.',
                    ),
                    PveText('comment', 'Comment'),
                  ]),
                ],
              ),
            ),
          ],
        );

  /// Aliases take the new name as `rename`; groups and IP sets are created
  /// again under the new one, with the old as `rename`.
  PveCommand _rename(String noun, {required String path, String? from}) =>
      PveCommand(
        label: 'Rename $noun',
        verb: from == null ? 'PUT' : 'POST',
        path: path,
        body: from == null
            ? const {'cidr': '{cidr}', 'comment': '{comment}'}
            : {'rename': '{$from}'},
        need: need,
        done: 'Renamed',
        form: PveForm(
          sections: [
            PveSection('Name', [
              PveText(from ?? 'rename', 'New name', required: true),
              if (from != null) const PveText('comment', 'Comment'),
            ]),
          ],
        ),
      );
}

const pveClusterFirewall = PveFirewall(
  PveFirewallLevel.cluster,
  '/cluster/firewall',
  PveNeed(['/'], ['Sys.Modify']),
);
const pveNodeFirewall = PveFirewall(
  PveFirewallLevel.node,
  '/nodes/{node}/firewall',
  PveNeed(['/nodes/{node}'], ['Sys.Modify']),
);
const pveGuestFirewall = PveFirewall(
  PveFirewallLevel.guest,
  '/nodes/{node}/{kind}/{vmid}/firewall',
  PveNeed(['/vms/{vmid}'], ['VM.Config.Network']),
);
const pveVnetFirewall = PveFirewall(
  PveFirewallLevel.vnet,
  '/cluster/sdn/vnets/{vnet}/firewall',
  PveNeed(['/sdn/zones/{zone}/{vnet}', '/sdn/zones'], ['SDN.Allocate']),
);

const _directions = {
  'in': 'Incoming',
  'out': 'Outgoing',
  'forward': 'Forwarded',
  'group': 'Security group',
};

PveCollection _rules({
  required String base,
  required PveNeed need,
  required List<String> directions,
}) => PveCollection(
  title: 'Rules',
  noun: 'rule',
  about: 'The first rule that matches decides.',
  path: base,
  idKey: 'pos',
  name: (row) {
    final action = '${row['action']}';
    if (row['type'] == 'group') return 'Group $action';
    return [
      action,
      _directions[row['type']]?.toLowerCase(),
      stringOrNull(row['macro']),
    ].nonNulls.join(' ');
  },
  detail: (row) => [
    if (stringOrNull(row['source']) case final from?) 'From $from',
    if (stringOrNull(row['dest']) case final to?) 'To $to',
    [
      stringOrNull(row['proto']),
      stringOrNull(row['dport']),
    ].nonNulls.join(' ').nullIfEmpty,
    if (stringOrNull(row['iface']) case final iface?) 'On $iface',
    stringOrNull(row['comment']),
  ],
  tone: (row) => pveOn(row['enable']) ? null : StatusTone.neutral,
  stateWord: (row) => pveOn(row['enable']) ? null : 'Off',
  need: need,
  ordered: true,
  empty: 'No rules. The policy in the options decides alone.',
  form: PveForm(
    typeKey: 'type',
    always: const ['type', 'action'],
    types: [
      for (final direction in directions)
        PveType(direction, _directions[direction]!),
    ],
    sections: const [
      PveSection('Rule', [
        PveFlag('enable', 'On', initial: '1'),
        PveChoice(
          'action',
          'Action',
          required: true,
          types: ['in', 'out', 'forward'],
          initial: 'ACCEPT',
          options: [
            PveOption('ACCEPT', 'Accept'),
            PveOption('REJECT', 'Reject', 'Says no'),
            PveOption('DROP', 'Drop', 'Says nothing'),
          ],
        ),
        PveChoice(
          'action',
          'Security group',
          required: true,
          types: ['group'],
          source: PveSource(
            '/cluster/firewall/groups',
            value: 'group',
            detail: 'comment',
          ),
        ),
        PveText(
          'iface',
          'Interface',
          help: 'net0 on a guest, vmbr0 on a node. Nothing is all of them.',
          unsetWords: 'All of them',
        ),
        PveText('comment', 'Comment'),
      ]),
      PveSection('Traffic', [
        PveText(
          'source',
          'From',
          types: ['in', 'out', 'forward'],
          kind: PveTextKind.address,
          unsetWords: 'Anywhere',
          help: 'An address, a network, an alias, or +name for an IP set.',
        ),
        PveText(
          'dest',
          'To',
          types: ['in', 'out', 'forward'],
          kind: PveTextKind.address,
          unsetWords: 'Anywhere',
        ),
        PveChoice(
          'macro',
          'Service',
          types: ['in', 'out', 'forward'],
          unset: 'Any',
          help: 'Fills in the protocol and the ports of a known service.',
          source: PveSource(
            '/cluster/firewall/macros',
            value: 'macro',
            detail: 'descr',
          ),
        ),
        PveChoice(
          'proto',
          'Protocol',
          types: ['in', 'out', 'forward'],
          unset: 'Any',
          open: true,
          options: [
            PveOption('tcp', 'TCP'),
            PveOption('udp', 'UDP'),
            PveOption('icmp', 'ICMP'),
            PveOption('ipv6-icmp', 'ICMPv6'),
            PveOption('igmp', 'IGMP'),
            PveOption('esp', 'ESP'),
            PveOption('ah', 'AH'),
            PveOption('gre', 'GRE'),
            PveOption('sctp', 'SCTP'),
          ],
        ),
        PveText(
          'dport',
          'Destination port',
          types: ['in', 'out', 'forward'],
          unsetWords: 'Any',
          hint: '80,443 or 8000:8100',
        ),
        PveText(
          'sport',
          'Source port',
          types: ['in', 'out', 'forward'],
          unsetWords: 'Any',
          advanced: true,
        ),
        PveText(
          'icmp-type',
          'ICMP type',
          types: ['in', 'out', 'forward'],
          when: PveWhen('proto', ['icmp', 'ipv6-icmp']),
          hint: 'echo-request',
        ),
        PveChoice(
          'log',
          'Write in the log',
          types: ['in', 'out', 'forward'],
          fallback: 'nolog',
          options: pveLogLevels,
        ),
      ]),
    ],
  ),
);

extension on String {
  String? get nullIfEmpty => isEmpty ? null : this;
}

const _accept = [
  PveOption('ACCEPT', 'Accept'),
  PveOption('REJECT', 'Reject'),
  PveOption('DROP', 'Drop'),
];

const _forward = [PveOption('ACCEPT', 'Accept'), PveOption('DROP', 'Drop')];

const _lockout =
    'The firewall drops what no rule lets in. Without a rule for port 8006 '
    'from here, Cupola and the web page lose this server.';

const _clusterOptions = PveForm(
  warning:
      'Turning the firewall on can cut you off from Proxmox. Proxmox lets in '
      'the local network of the cluster on its own; from anywhere else, add a '
      'rule for port 8006 first.',
  sections: [
    PveSection('Datacenter', [
      PveFlag('enable', 'Firewall', consequence: _lockout),
      PveFlag('ebtables', 'Filter at the bridge too', fallback: true),
      PveChoice(
        'policy_in',
        'Incoming, when no rule matches',
        options: _accept,
        fallback: 'DROP',
        consequence: _lockout,
      ),
      PveChoice(
        'policy_out',
        'Outgoing, when no rule matches',
        options: _accept,
        fallback: 'ACCEPT',
      ),
      PveChoice(
        'policy_forward',
        'Forwarded, when no rule matches',
        options: _forward,
        fallback: 'ACCEPT',
      ),
    ]),
    PveSection('Log limit', [
      PveFlag('log_ratelimit', 'Limit the log', part: 'enable', fallback: true),
      PveText(
        'log_ratelimit',
        'Rate',
        part: 'rate',
        hint: '1/second',
        when: PveWhen('log_ratelimit.enable', [null, '1']),
      ),
      PveNumber(
        'log_ratelimit',
        'Burst',
        part: 'burst',
        min: 0,
        hint: '5',
        when: PveWhen('log_ratelimit.enable', [null, '1']),
      ),
    ]),
  ],
);

const _nodeOptions = PveForm(
  sections: [
    PveSection('Node', [
      PveFlag(
        'enable',
        'Firewall',
        fallback: true,
        help: 'Counts only while the datacenter\'s firewall is on.',
      ),
      PveFlag('nftables', 'Use nftables', help: 'The newer firewall service.'),
      PveFlag('nosmurfs', 'Drop smurf packets', fallback: true),
      PveFlag('tcpflags', 'Drop impossible TCP flags'),
      PveFlag('ndp', 'Neighbor discovery (IPv6)', fallback: true),
    ]),
    PveSection('Log', [
      PveChoice(
        'log_level_in',
        'Incoming',
        options: pveLogLevels,
        fallback: 'nolog',
      ),
      PveChoice(
        'log_level_out',
        'Outgoing',
        options: pveLogLevels,
        fallback: 'nolog',
      ),
      PveChoice(
        'log_level_forward',
        'Forwarded',
        options: pveLogLevels,
        fallback: 'nolog',
      ),
      PveChoice(
        'smurf_log_level',
        'Smurf packets',
        options: pveLogLevels,
        fallback: 'nolog',
      ),
      PveChoice(
        'tcp_flags_log_level',
        'Impossible TCP flags',
        options: pveLogLevels,
        fallback: 'nolog',
      ),
    ]),
    PveSection('Connection tracking', [
      PveNumber(
        'nf_conntrack_max',
        'Tracked connections at most',
        min: 32768,
        hint: '262144',
      ),
      PveNumber(
        'nf_conntrack_tcp_timeout_established',
        'Forget an idle connection after',
        min: 7875,
        unit: 'seconds',
        hint: '432000',
      ),
      PveNumber(
        'nf_conntrack_tcp_timeout_syn_recv',
        'Forget a half-open one after',
        min: 30,
        max: 60,
        unit: 'seconds',
        hint: '60',
      ),
      PveFlag('nf_conntrack_allow_invalid', 'Let invalid packets through'),
      PveText(
        'nf_conntrack_helpers',
        'Helpers',
        hint: 'ftp,sip',
        help: 'amanda, ftp, irc, netbios-ns, pptp, sane, sip, snmp or tftp.',
      ),
      PveFlag('log_nf_conntrack', 'Log connections'),
    ]),
    PveSection('SYN flood', [
      PveFlag('protection_synflood', 'Protect from SYN floods'),
      PveNumber(
        'protection_synflood_rate',
        'New connections a second, from one address',
        min: 0,
        max: 1000000,
        hint: '200',
      ),
      PveNumber(
        'protection_synflood_burst',
        'Burst',
        min: 0,
        max: 1000000,
        hint: '1000',
      ),
    ]),
  ],
);

const _guestOptions = PveForm(
  sections: [
    PveSection('Guest', [
      PveFlag(
        'enable',
        'Firewall',
        help:
            'Counts only while the datacenter\'s firewall is on, and for the '
            'network cards with Firewall on.',
      ),
      PveChoice(
        'policy_in',
        'Incoming, when no rule matches',
        options: _accept,
        fallback: 'DROP',
      ),
      PveChoice(
        'policy_out',
        'Outgoing, when no rule matches',
        options: _accept,
        fallback: 'ACCEPT',
      ),
      PveFlag('dhcp', 'Allow DHCP', fallback: true),
      PveFlag('ndp', 'Neighbor discovery (IPv6)', fallback: true),
      PveFlag('radv', 'Allow it to announce itself as a router (IPv6)'),
      PveFlag('macfilter', 'Only its own MAC address', fallback: true),
      PveFlag(
        'ipfilter',
        'Only its own IP addresses',
        help: 'The ones in the IP set ipfilter-net0, or of its settings.',
      ),
      PveChoice(
        'log_level_in',
        'Log incoming',
        options: pveLogLevels,
        fallback: 'nolog',
      ),
      PveChoice(
        'log_level_out',
        'Log outgoing',
        options: pveLogLevels,
        fallback: 'nolog',
      ),
    ]),
  ],
);

const _vnetOptions = PveForm(
  sections: [
    PveSection('Virtual network', [
      PveFlag('enable', 'Firewall'),
      PveChoice(
        'policy_forward',
        'Forwarded, when no rule matches',
        options: _forward,
        fallback: 'ACCEPT',
      ),
      PveChoice(
        'log_level_forward',
        'Log forwarded',
        options: pveLogLevels,
        fallback: 'nolog',
      ),
    ]),
  ],
);
