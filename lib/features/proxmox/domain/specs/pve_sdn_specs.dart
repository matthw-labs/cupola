/// Software-defined networking: zones, virtual networks and what carries them.
///
/// Nothing here reaches the nodes until `Apply`: Proxmox keeps the changes
/// pending, and every list says so.
library;

import 'package:cupola/core/status/media_status.dart' show StatusTone;
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/utils/string_utils.dart';
import 'package:cupola/features/proxmox/domain/pve_access.dart';
import 'package:cupola/features/proxmox/domain/pve_collection.dart';
import 'package:cupola/features/proxmox/domain/pve_form.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_sources.dart';

/// What a save here ends with.
const pveSdnAfter = 'Saved. Apply the network changes to use it.';

/// The rows of an SDN list as they will be: Proxmox puts what is pending
/// beside what runs.
const pveSdnPending = {'pending': '1'};

PveRow _withPending(PveRow row) {
  final pending = mapOrNull(row['pending']);
  return pending == null ? row : {...row, ...pending};
}

StatusTone? _pendingTone(PveRow row) =>
    row['state'] == null ? null : StatusTone.info;

String? _pendingWord(PveRow row) => switch (row['state']) {
  'new' => 'New, not applied',
  'changed' => 'Changed, not applied',
  'deleted' => 'Deleted, not applied',
  _ => null,
};

const _nodesField = PveChoice(
  'nodes',
  'Nodes',
  source: pveNodes,
  multiple: true,
  unset: 'All of them',
);

const pveSdnIpams = PveSource('/cluster/sdn/ipams', value: 'ipam');
const _sdnDns = PveSource('/cluster/sdn/dns', value: 'dns');
const _controllers = PveSource(
  '/cluster/sdn/controllers',
  value: 'controller',
  detail: 'type',
);
const _fabrics = PveSource(
  '/cluster/sdn/fabrics/fabric',
  value: 'id',
  detail: 'protocol',
);

final pveSdnZones = PveCollection(
  title: 'Zones',
  noun: 'zone',
  about: 'How virtual networks travel between the nodes.',
  path: '/cluster/sdn/zones',
  idKey: 'zone',
  query: pveSdnPending,
  adapt: _withPending,
  name: (row) => '${row['zone']}',
  detail: (row) => [
    _zoneTypes[row['type']] ?? '${row['type']}',
    stringOrNull(row['nodes'])?.replaceAll(',', ', '),
  ],
  tone: _pendingTone,
  stateWord: _pendingWord,
  need: const PveNeed(['/sdn/zones/{zone}', '/sdn/zones'], ['SDN.Allocate']),
  after: pveSdnAfter,
  empty: 'No zones.',
  deleteWarning: 'Delete its virtual networks first.',
  form: const PveForm(
    types: [
      PveType('simple', 'Simple', 'A bridge on each node, on its own'),
      PveType('vlan', 'VLAN', 'Over the VLANs of a bridge'),
      PveType('qinq', 'QinQ', 'VLANs inside a VLAN'),
      PveType('vxlan', 'VXLAN', 'A tunnel between the nodes'),
      PveType('evpn', 'EVPN', 'VXLAN with routing by BGP'),
      PveType('faucet', 'Faucet', 'An older OpenFlow controller'),
    ],
    sections: [
      PveSection('Zone', [
        PveText(
          'zone',
          'Name',
          required: true,
          on: PveOn.create,
          pattern: r'^[a-z][a-z0-9]{0,7}$',
          patternWords: 'Up to 8 small letters and digits, a letter first',
        ),
        _nodesField,
        PveNumber('mtu', 'MTU', min: 68, max: 65535, hint: 'Automatic'),
        PveText(
          'bridge',
          'Bridge',
          required: true,
          types: ['vlan', 'qinq'],
          hint: 'vmbr0',
        ),
        PveNumber(
          'tag',
          'Service VLAN',
          required: true,
          min: 2,
          max: 4094,
          types: ['qinq'],
        ),
        PveChoice(
          'vlan-protocol',
          'Service VLAN protocol',
          types: ['qinq'],
          fallback: '802.1q',
          options: [
            PveOption('802.1q', '802.1Q'),
            PveOption('802.1ad', '802.1ad'),
          ],
        ),
        PveText(
          'peers',
          'Peer addresses',
          types: ['vxlan'],
          hint: '10.0.0.1,10.0.0.2',
          help: 'One for each node, or a fabric below.',
        ),
        PveNumber(
          'vxlan-port',
          'VXLAN port',
          min: 1,
          max: 65535,
          types: ['vxlan'],
          hint: '4789',
        ),
        PveChoice(
          'fabric',
          'Fabric',
          source: _fabrics,
          types: ['vxlan'],
          unset: 'None',
        ),
        PveFlag(
          'bridge-disable-mac-learning',
          'Do not learn MAC addresses',
          types: ['simple', 'vlan', 'qinq', 'vxlan'],
          advanced: true,
        ),
        PveChoice(
          'controller',
          'Controller',
          required: true,
          source: _controllers,
          types: ['evpn', 'faucet'],
        ),
        PveText(
          'secondary-controllers',
          'Other controllers',
          list: true,
          types: ['evpn'],
          advanced: true,
        ),
        PveNumber(
          'vrf-vxlan',
          'VRF VXLAN tag',
          required: true,
          min: 1,
          max: 16777215,
          types: ['evpn'],
        ),
        PveText(
          'mac',
          'Gateway MAC address',
          types: ['evpn'],
          hint: 'Automatic',
        ),
        PveChoice(
          'exitnodes',
          'Exit nodes',
          source: pveNodes,
          multiple: true,
          types: ['evpn'],
          unset: 'None',
          help: 'Where the traffic leaves for the outside.',
        ),
        PveChoice(
          'exitnodes-primary',
          'First exit node',
          source: pveNodes,
          types: ['evpn'],
          unset: 'Any of them',
        ),
        PveFlag(
          'exitnodes-local-routing',
          'The exit nodes reach the guests',
          types: ['evpn'],
        ),
        PveFlag('advertise-subnets', 'Announce the subnets', types: ['evpn']),
        PveFlag(
          'disable-arp-nd-suppression',
          'Pass ARP and ND through',
          types: ['evpn'],
        ),
        PveText(
          'rt-import',
          'Route targets to import',
          types: ['evpn'],
          hint: '65000:1000',
        ),
        PveText(
          'route',
          'Static routes',
          list: true,
          types: ['evpn'],
          advanced: true,
        ),
        PveNumber(
          'ct-zone',
          'Connection tracking zone',
          min: 16384,
          max: 17407,
          types: ['simple', 'evpn'],
          advanced: true,
        ),
        PveFlag(
          'dedicated-vrf',
          'A VRF of its own',
          types: ['simple'],
          advanced: true,
        ),
        PveNumber('dp-id', 'Datapath ID', types: ['faucet'], advanced: true),
      ]),
      PveSection('Addresses and names', [
        PveChoice(
          'ipam',
          'Address manager',
          source: pveSdnIpams,
          unset: 'None',
        ),
        PveChoice(
          'dhcp',
          'DHCP',
          unset: 'Off',
          options: [PveOption('dnsmasq', 'dnsmasq')],
          types: ['simple'],
        ),
        PveChoice('dns', 'DNS server', source: _sdnDns, unset: 'None'),
        PveChoice(
          'reversedns',
          'Reverse DNS server',
          source: _sdnDns,
          unset: 'None',
        ),
        PveText('dnszone', 'DNS zone', hint: 'lab.example.com'),
      ]),
    ],
  ),
);

const _zoneTypes = {
  'simple': 'Simple',
  'vlan': 'VLAN',
  'qinq': 'QinQ',
  'vxlan': 'VXLAN',
  'evpn': 'EVPN',
  'faucet': 'Faucet',
};

final pveSdnSubnets = PveCollection(
  title: 'Subnets',
  noun: 'subnet',
  path: '/cluster/sdn/vnets/{vnet}/subnets',
  idKey: 'subnet',
  query: pveSdnPending,
  adapt: _withPending,
  name: (row) => '${row['cidr'] ?? row['subnet']}',
  detail: (row) => [
    if (stringOrNull(row['gateway']) case final gateway?) 'Gateway $gateway',
    pveOn(row['snat']) ? 'SNAT' : null,
  ],
  tone: _pendingTone,
  stateWord: _pendingWord,
  need: const PveNeed(['/sdn/zones'], ['SDN.Allocate']),
  after: pveSdnAfter,
  empty: 'No subnets.',
  form: const PveForm(
    types: [PveType('subnet', 'Subnet')],
    sections: [
      PveSection('Subnet', [
        PveText(
          'subnet',
          'Network',
          required: true,
          on: PveOn.create,
          kind: PveTextKind.address,
          hint: '10.10.0.0/24',
        ),
        PveText('gateway', 'Gateway', kind: PveTextKind.address),
        PveFlag(
          'snat',
          'Reach the outside through the node',
          help: 'The guests go out with the address of the node.',
        ),
        PveText('dnszoneprefix', 'DNS zone prefix'),
      ]),
      PveSection('DHCP', [
        PveText(
          'dhcp-range',
          'Address ranges',
          list: true,
          hint: 'start-address=10.10.0.50,end-address=10.10.0.99',
          help: 'One to a line.',
        ),
        PveText(
          'dhcp-dns-server',
          'DNS server it gives out',
          kind: PveTextKind.address,
        ),
      ]),
    ],
  ),
);

final pveSdnVnets = PveCollection(
  title: 'Virtual networks',
  noun: 'virtual network',
  about: 'What the network card of a guest attaches to.',
  path: '/cluster/sdn/vnets',
  idKey: 'vnet',
  query: pveSdnPending,
  adapt: _withPending,
  name: (row) => '${row['vnet']}',
  detail: (row) => [
    'Zone ${row['zone']}',
    if (stringOrNull(row['tag']) case final tag?) 'Tag $tag',
    stringOrNull(row['alias']),
  ],
  tone: _pendingTone,
  stateWord: _pendingWord,
  need: const PveNeed(['/sdn/zones/{zone}', '/sdn/zones'], ['SDN.Allocate']),
  after: pveSdnAfter,
  empty: 'No virtual networks.',
  deleteWarning: 'Delete its subnets first.',
  children: [pveSdnSubnets],
  form: const PveForm(
    always: ['zone'],
    sections: [
      PveSection('Virtual network', [
        PveText(
          'vnet',
          'Name',
          required: true,
          on: PveOn.create,
          pattern: r'^[a-z][a-z0-9]{0,7}$',
          patternWords: 'Up to 8 small letters and digits, a letter first',
        ),
        PveText('alias', 'Description'),
        PveChoice(
          'zone',
          'Zone',
          required: true,
          source: PveSource(
            '/cluster/sdn/zones',
            value: 'zone',
            detail: 'type',
          ),
        ),
        PveNumber(
          'tag',
          'Tag',
          min: 1,
          max: 16777215,
          help: 'The VLAN or VXLAN of it. A simple zone has none.',
        ),
        PveFlag('vlanaware', 'Let guests use VLANs in it'),
        PveFlag('isolate-ports', 'Keep its guests apart'),
      ]),
    ],
  ),
);

final pveSdnControllers = PveCollection(
  title: 'Controllers',
  noun: 'controller',
  about: 'The routing behind EVPN zones, over FRRouting.',
  path: '/cluster/sdn/controllers',
  idKey: 'controller',
  query: pveSdnPending,
  adapt: _withPending,
  name: (row) => '${row['controller']}',
  detail: (row) => [
    '${row['type']}'.toUpperCase(),
    if (stringOrNull(row['asn']) case final asn?) 'ASN $asn',
    stringOrNull(row['node']),
  ],
  tone: _pendingTone,
  stateWord: _pendingWord,
  need: const PveNeed(['/sdn/controllers'], ['SDN.Allocate']),
  after: pveSdnAfter,
  empty: 'No controllers. Only EVPN zones need one.',
  form: const PveForm(
    types: [
      PveType('evpn', 'EVPN', 'What an EVPN zone uses'),
      PveType('bgp', 'BGP', 'Announces the routes of one node'),
      PveType('isis', 'IS-IS', 'Announces them over IS-IS'),
      PveType('faucet', 'Faucet', 'An older OpenFlow controller'),
    ],
    sections: [
      PveSection('Controller', [
        PveText('controller', 'Name', required: true, on: PveOn.create),
        PveNumber(
          'asn',
          'AS number',
          min: 0,
          max: 4294967295,
          types: ['evpn', 'bgp'],
        ),
        PveText('peers', 'Peers', types: ['evpn', 'bgp'], hint: '10.0.0.1'),
        PveChoice(
          'fabric',
          'Fabric',
          source: _fabrics,
          types: ['evpn'],
          unset: 'None',
        ),
        PveChoice(
          'node',
          'Node',
          source: pveNodes,
          types: ['bgp', 'isis'],
          required: true,
        ),
        PveChoice(
          'nodes',
          'Nodes',
          source: pveNodes,
          multiple: true,
          types: ['evpn'],
          unset: 'All of them',
        ),
        PveChoice(
          'bgp-mode',
          'BGP mode',
          types: ['bgp', 'evpn'],
          unset: 'Automatic',
          options: [
            PveOption('auto', 'Automatic'),
            PveOption('external', 'External'),
            PveOption('internal', 'Internal'),
          ],
        ),
        PveFlag('ebgp', 'External BGP', types: ['bgp']),
        PveNumber(
          'ebgp-multihop',
          'Hops to the peers',
          min: 1,
          max: 255,
          types: ['bgp', 'evpn'],
        ),
        PveText('loopback', 'Loopback interface', types: ['bgp', 'isis']),
        PveFlag(
          'bgp-multipath-as-path-relax',
          'Several paths of the same length',
          types: ['bgp'],
        ),
        PveText(
          'peer-group-name',
          'Peer group',
          types: ['bgp', 'evpn'],
          advanced: true,
        ),
        PveText(
          'route-map-in',
          'Route map in',
          types: ['bgp', 'evpn'],
          advanced: true,
        ),
        PveText(
          'route-map-out',
          'Route map out',
          types: ['bgp', 'evpn'],
          advanced: true,
        ),
        PveText('isis-domain', 'IS-IS domain', types: ['isis'], required: true),
        PveText(
          'isis-ifaces',
          'IS-IS interfaces',
          types: ['isis'],
          required: true,
        ),
        PveText(
          'isis-net',
          'IS-IS network title',
          types: ['isis'],
          required: true,
          hint: '47.0023.0000.0000.0000.0000.0000.0000.1900.0004.00',
        ),
      ]),
    ],
  ),
);

/// The addresses an address manager gave out. Creating and changing one goes
/// through the virtual network it is on.
final pveSdnAddresses = PveCollection(
  title: 'Addresses',
  noun: 'address',
  plural: 'addresses',
  path: '/cluster/sdn/ipams/{ipam}/status',
  idKey: 'ip',
  alsoBy: const ['zone', 'vnet'],
  item: '/cluster/sdn/vnets/{vnet}/ips',
  create: '/cluster/sdn/vnets/{vnet}/ips',
  readsItem: false,
  name: (row) => stringOrNull(row['ip']) ?? 'No address',
  detail: (row) => [
    if (pveOn(row['gateway']))
      'Gateway'
    else
      stringOrNull(row['hostname']) ??
          (row['vmid'] == null ? null : 'Guest ${row['vmid']}'),
    stringOrNull(row['mac']),
    stringOrNull(row['vnet']),
  ],
  need: const PveNeed(
    ['/sdn/zones/{zone}/{vnet}', '/sdn/zones'],
    ['SDN.Allocate'],
  ),
  empty: 'No addresses given out.',
  deleteBody: const {'zone': '{zone}', 'ip': '{ip}', 'mac': '{mac}'},
  deleteWarning: 'It can be given to another guest.',
  form: const PveForm(
    always: ['zone', 'mac', 'ip', 'vmid'],
    sections: [
      PveSection('Address', [
        PveChoice(
          'vnet',
          'Virtual network',
          required: true,
          on: PveOn.create,
          source: PveSource(
            '/cluster/sdn/vnets',
            value: 'vnet',
            detail: 'zone',
          ),
        ),
        PveChoice(
          'zone',
          'Zone',
          required: true,
          on: PveOn.create,
          source: PveSource(
            '/cluster/sdn/zones',
            value: 'zone',
            detail: 'type',
          ),
        ),
        PveText('ip', 'IP address', required: true, kind: PveTextKind.address),
        PveText('mac', 'MAC address', hint: 'BC:24:11:00:00:01'),
      ]),
    ],
  ),
);

final pveSdnIpamList = PveCollection(
  title: 'Address managers',
  noun: 'address manager',
  about: 'Who keeps count of the addresses given out.',
  path: '/cluster/sdn/ipams',
  idKey: 'ipam',
  name: (row) => '${row['ipam']}',
  detail: (row) => [
    switch ('${row['type']}') {
      'pve' => 'Built in',
      'netbox' => 'NetBox',
      'phpipam' => 'phpIPAM',
      final other => other,
    },
    stringOrNull(row['url']),
  ],
  need: const PveNeed(['/sdn/ipams'], ['SDN.Allocate']),
  children: [pveSdnAddresses],
  form: const PveForm(
    types: [
      PveType('pve', 'Built in', 'Kept by Proxmox'),
      PveType('netbox', 'NetBox'),
      PveType('phpipam', 'phpIPAM'),
    ],
    sections: [
      PveSection('Address manager', [
        PveText('ipam', 'Name', required: true, on: PveOn.create),
        PveText(
          'url',
          'Address',
          required: true,
          types: ['netbox', 'phpipam'],
          kind: PveTextKind.address,
        ),
        PveText(
          'token',
          'Token',
          required: true,
          types: ['netbox', 'phpipam'],
          kind: PveTextKind.secret,
        ),
        PveNumber('section', 'Section', required: true, types: ['phpipam']),
        PveText(
          'fingerprint',
          'Certificate fingerprint',
          types: ['netbox', 'phpipam'],
        ),
      ]),
    ],
  ),
);

final pveSdnDnsList = PveCollection(
  title: 'DNS servers',
  noun: 'DNS server',
  about: 'Where Proxmox writes the names of the guests.',
  path: '/cluster/sdn/dns',
  idKey: 'dns',
  name: (row) => '${row['dns']}',
  detail: (row) => [
    row['type'] == 'powerdns' ? 'PowerDNS' : stringOrNull(row['type']),
    stringOrNull(row['url']),
  ],
  need: const PveNeed(['/sdn/dns'], ['SDN.Allocate']),
  empty: 'No DNS servers.',
  form: const PveForm(
    types: [PveType('powerdns', 'PowerDNS')],
    sections: [
      PveSection('DNS server', [
        PveText('dns', 'Name', required: true, on: PveOn.create),
        PveText('url', 'Address', required: true, kind: PveTextKind.address),
        PveText('key', 'API key', required: true, kind: PveTextKind.secret),
        PveNumber('ttl', 'TTL', unit: 'seconds'),
        PveNumber('reversemaskv6', 'IPv6 reverse mask', advanced: true),
        PveText('fingerprint', 'Certificate fingerprint'),
      ]),
    ],
  ),
);

final pveSdnFabricNodes = PveCollection(
  title: 'Nodes',
  noun: 'node',
  path: '/cluster/sdn/fabrics/node/{fabric_id}',
  idKey: 'node_id',
  name: (row) => '${row['node_id']}',
  detail: (row) => [
    stringOrNull(row['ip']),
    stringOrNull(row['ip6']),
    stringOrNull(row['endpoint']),
  ],
  need: const PveNeed(['/sdn/fabrics'], ['SDN.Allocate']),
  after: pveSdnAfter,
  empty: 'No nodes in this fabric.',
  form: const PveForm(
    clear: PveClear.namedInList,
    always: ['protocol'],
    typeKey: 'protocol',
    types: _fabricTypes,
    sections: [
      PveSection('Node', [
        PveChoice(
          'node_id',
          'Node',
          required: true,
          on: PveOn.create,
          source: pveNodes,
          open: true,
        ),
        PveText('ip', 'IPv4 address', kind: PveTextKind.address),
        PveText('ip6', 'IPv6 address', kind: PveTextKind.address),
        PveText(
          'interfaces',
          'Interfaces',
          list: true,
          hint: 'name=ens19,ip=10.0.0.1/31',
          help: 'One to a line.',
        ),
        PveChoice(
          'role',
          'Role',
          types: ['wireguard'],
          options: [
            PveOption('internal', 'A node of this cluster'),
            PveOption('external', 'Somewhere else'),
          ],
        ),
        PveText(
          'endpoint',
          'Endpoint',
          types: ['wireguard'],
          kind: PveTextKind.address,
        ),
        PveText('public_key', 'Public key', types: ['wireguard']),
        PveText(
          'allowed_ips',
          'Allowed networks',
          list: true,
          types: ['wireguard'],
        ),
        PveText(
          'peers',
          'Peers',
          list: true,
          types: ['wireguard'],
          hint: 'type=internal,node=pve2,iface=wg0',
          help: 'One to a line.',
        ),
      ]),
    ],
  ),
);

const _fabricTypes = [
  PveType('openfabric', 'OpenFabric'),
  PveType('ospf', 'OSPF'),
  PveType('bgp', 'BGP'),
  PveType('wireguard', 'WireGuard'),
];

final pveSdnFabrics = PveCollection(
  title: 'Fabrics',
  noun: 'fabric',
  about: 'Links between the nodes that find their own way.',
  path: '/cluster/sdn/fabrics/fabric',
  idKey: 'id',
  query: pveSdnPending,
  adapt: _withPending,
  name: (row) => '${row['id']}',
  detail: (row) => [
    _fabricTypes
        .where((type) => type.value == row['protocol'])
        .firstOrNull
        ?.label,
    stringOrNull(row['ip_prefix']),
    stringOrNull(row['ip6_prefix']),
  ],
  tone: _pendingTone,
  stateWord: _pendingWord,
  need: const PveNeed(['/sdn/fabrics'], ['SDN.Allocate']),
  after: pveSdnAfter,
  empty: 'No fabrics.',
  scopeOf: (row) => {'fabric_id': '${row['id']}'},
  children: [pveSdnFabricNodes],
  form: const PveForm(
    clear: PveClear.namedInList,
    always: ['protocol'],
    typeKey: 'protocol',
    types: _fabricTypes,
    sections: [
      PveSection('Fabric', [
        PveText('id', 'Name', required: true, on: PveOn.create),
        PveText(
          'ip_prefix',
          'IPv4 network',
          kind: PveTextKind.address,
          hint: '10.0.0.0/24',
        ),
        PveText('ip6_prefix', 'IPv6 network', kind: PveTextKind.address),
        PveText('area', 'Area', required: true, types: ['ospf'], hint: '0'),
        PveNumber(
          'hello_interval',
          'Hello every',
          min: 1,
          max: 600,
          unit: 'seconds',
          decimal: true,
          types: ['openfabric'],
        ),
        PveNumber(
          'csnp_interval',
          'Database sync every',
          min: 1,
          max: 600,
          unit: 'seconds',
          decimal: true,
          types: ['openfabric'],
        ),
        PveNumber(
          'persistent_keepalive',
          'Keep the tunnel open every',
          min: 0,
          max: 65535,
          unit: 'seconds',
          types: ['wireguard'],
        ),
        PveText(
          'route_filter',
          'Route filter',
          types: ['openfabric', 'ospf'],
          advanced: true,
        ),
        PveText(
          'redistribute',
          'Redistribute',
          list: true,
          types: ['ospf', 'bgp'],
          advanced: true,
          hint: 'source=static',
          help: 'One to a line.',
        ),
        PveText('zone', 'Zone', types: ['bgp', 'ospf'], advanced: true),
      ]),
    ],
  ),
);

final pveSdnPrefixLists = PveCollection(
  title: 'Prefix lists',
  noun: 'prefix list',
  about: 'Networks named together, for the route maps.',
  path: '/cluster/sdn/prefix-lists',
  idKey: 'id',
  query: pveSdnPending,
  adapt: _withPending,
  name: (row) => '${row['id']}',
  tone: _pendingTone,
  stateWord: _pendingWord,
  need: const PveNeed(['/sdn/prefix-lists'], ['SDN.Allocate']),
  after: pveSdnAfter,
  canEdit: false,
  readsItem: false,
  empty: 'No prefix lists.',
  form: const PveForm(
    sections: [
      PveSection('Prefix list', [
        PveText('id', 'Name', required: true, on: PveOn.create),
        PveText(
          'entries',
          'Entries',
          list: true,
          hint: 'action=permit,prefix=10.0.0.0/8,le=24',
          help: 'One to a line.',
        ),
      ]),
    ],
  ),
  children: [
    PveCollection(
      title: 'Entries',
      noun: 'entry',
      plural: 'entries',
      path: '/cluster/sdn/prefix-lists/{id}/entries',
      idKey: 'seq',
      // Its position can be changed, and the path says the one it had.
      item: '/cluster/sdn/prefix-lists/{id}/entries/{url_seq}',
      scopeOf: (row) => {'url_seq': '${row['seq']}'},
      name: (row) => '${row['prefix']}',
      detail: (row) => [
        row['action'] == 'permit' ? 'Permit' : 'Deny',
        if (stringOrNull(row['ge']) case final ge?) 'From /$ge',
        if (stringOrNull(row['le']) case final le?) 'To /$le',
      ],
      need: const PveNeed(['/sdn/prefix-lists'], ['SDN.Allocate']),
      after: pveSdnAfter,
      form: const PveForm(
        clear: PveClear.namedInList,
        sections: [
          PveSection('Entry', [
            PveChoice(
              'action',
              'Action',
              required: true,
              initial: 'permit',
              options: [
                PveOption('permit', 'Permit'),
                PveOption('deny', 'Deny'),
              ],
            ),
            PveText(
              'prefix',
              'Network',
              required: true,
              kind: PveTextKind.address,
            ),
            PveNumber('ge', 'Prefix from', min: 0, max: 128),
            PveNumber('le', 'Prefix to', min: 0, max: 128),
            PveNumber('seq', 'Position', min: 1, max: 4294967295),
          ]),
        ],
      ),
    ),
  ],
);

final pveSdnRouteMaps = PveCollection(
  title: 'Route maps',
  noun: 'route map entry',
  plural: 'route map entries',
  about: 'Which routes a controller takes and gives, and how it changes them.',
  path: '/cluster/sdn/route-maps/entries',
  idKey: 'order',
  alsoBy: const ['route-map-id'],
  item: '/cluster/sdn/route-maps/entries/{route-map-id}/entry/{order}',
  query: pveSdnPending,
  adapt: _withPending,
  name: (row) => '${row['route-map-id']} ${row['order']}',
  detail: (row) => [row['action'] == 'permit' ? 'Permit' : 'Deny'],
  tone: _pendingTone,
  stateWord: _pendingWord,
  need: const PveNeed(['/sdn/route-maps'], ['SDN.Allocate']),
  after: pveSdnAfter,
  empty: 'No route maps.',
  form: const PveForm(
    clear: PveClear.namedInList,
    sections: [
      PveSection('Entry', [
        PveText('route-map-id', 'Route map', required: true, on: PveOn.create),
        PveNumber(
          'order',
          'Position',
          required: true,
          on: PveOn.create,
          min: 0,
          max: 65535,
        ),
        PveChoice(
          'action',
          'Action',
          required: true,
          initial: 'permit',
          options: [PveOption('permit', 'Permit'), PveOption('deny', 'Deny')],
        ),
        PveText(
          'match',
          'Match',
          list: true,
          hint: 'key=vni,value=100',
          help: 'One to a line.',
        ),
        PveText(
          'set',
          'Set',
          list: true,
          hint: 'key=metric,value=20',
          help: 'One to a line.',
        ),
        PveText('call', 'Go through another map first', advanced: true),
        PveText(
          'exit-action',
          'Afterwards',
          advanced: true,
          hint: 'key=on-match-next',
        ),
      ]),
    ],
  ),
);

const _sdnApply = PveNeed(['/sdn'], ['SDN.Allocate']);

/// What puts the saved changes to work, or throws them away.
const pveSdnCommands = [
  PveCommand(
    label: 'Apply changes',
    verb: 'PUT',
    path: '/cluster/sdn',
    need: _sdnApply,
    care: PveCare.ask,
    warning:
        'Every node takes the new networks at once. Guests on the ones that '
        'change can lose their connection.',
    follow: PveFollow.wait,
    doing: 'Applying',
    done: 'Network changes applied',
  ),
  PveCommand(
    label: 'Undo changes',
    path: '/cluster/sdn/rollback',
    need: _sdnApply,
    care: PveCare.ask,
    warning: 'What was saved and not applied yet is lost.',
    done: 'Changes undone',
  ),
  PveCommand(
    label: 'Lock the configuration',
    path: '/cluster/sdn/lock',
    need: _sdnApply,
    care: PveCare.ask,
    warning:
        'Nobody can change it, Cupola included, until it is unlocked. For a '
        'script that is about to.',
    options: [PveConfirmSwitch('allow-pending', 'Even with changes waiting')],
    done: 'Configuration locked',
  ),
  PveCommand(
    label: 'Unlock the configuration',
    verb: 'DELETE',
    path: '/cluster/sdn/lock',
    body: {'force': true},
    need: _sdnApply,
    care: PveCare.ask,
    warning: 'Whoever locked it may be halfway through a change.',
    done: 'Configuration unlocked',
  ),
];

/// What applying would change on one node.
final pveSdnDryRun = PveReport(
  title: 'What applying would change',
  path: '/cluster/sdn/dry-run',
  query: const {'node': '{node}'},
  about: 'The files of this node, before and after.',
  lines: (body) {
    final row = mapOrNull(body) ?? const {};
    return [
      for (final diff in [row['interfaces-diff'], row['frr-diff']])
        ...'${diff ?? ''}'.trimRight().split('\n'),
    ];
  },
  empty: 'Applying would change nothing here.',
);

/// The zones as one node sees them.
final pveNodeZones = PveCollection(
  title: 'Networks here',
  noun: 'zone',
  path: '/nodes/{node}/sdn/zones',
  idKey: 'zone',
  canCreate: false,
  canEdit: false,
  canDelete: false,
  name: (row) => '${row['zone']}',
  stateWord: (row) => stringOrNull(row['status']),
  tone: (row) => row['status'] == 'available'
      ? StatusTone.success
      : row['status'] == 'pending'
      ? StatusTone.info
      : StatusTone.warning,
  empty: 'No zones on this node.',
  children: [
    PveCollection(
      title: 'Virtual networks',
      noun: 'virtual network',
      path: '/nodes/{node}/sdn/zones/{zone}/content',
      idKey: 'vnet',
      canCreate: false,
      canEdit: false,
      canDelete: false,
      name: (row) => '${row['vnet']}',
      detail: (row) => [stringOrNull(row['statusmsg'])],
      stateWord: (row) => stringOrNull(row['status']),
      empty: 'No virtual networks.',
    ),
    PveCollection(
      title: 'Bridges',
      noun: 'bridge',
      path: '/nodes/{node}/sdn/zones/{zone}/bridges',
      idKey: 'name',
      canCreate: false,
      canEdit: false,
      canDelete: false,
      name: (row) => '${row['name']}',
      detail: (row) => [
        if (row['ports'] case final List<dynamic> ports)
          countLabel(ports.length, 'port'),
      ],
      empty: 'No bridges.',
    ),
  ],
);
