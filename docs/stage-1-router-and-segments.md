# Stage 1: Router and Segments

## Goal

Build a router and firewall that splits the office into two network segments, STAFF for workstations and SERVER for servers, gives both segments internet access, and becomes the single point where traffic between them is controlled.

## Design decisions

| Decision | Choice | Reason |
|---|---|---|
| Router | OPNsense in a virtual machine (`rtr-fw01`) | Free, no account needed, and includes routing, NAT, firewall, DNS and DHCP relay. A virtual router can carry real traffic between VirtualBox machines |
| Segmentation | Two VirtualBox internal networks, one per segment | Each behaves as a separate Layer 3 subnet. This is segmentation by subnet, not tagged VLANs (see Limitations) |
| Addressing | STAFF `192.168.10.0/24`, SERVER `192.168.20.0/24` | Two clear, non-overlapping subnets with the router at `.1` in each |
| Internet access | WAN adapter in NAT mode with outbound NAT | Lets every machine download updates through the router |
| DNS | Unbound on the router | Resolves internet names for the segments and is the forwarder target for the domain controller (Stage 2) |
| Interface naming | Interfaces named `STAFF` and `SERVER` | Rules and logs read in plain words |
| Firewall stance | Rules per interface, tightened in Stage 3 | A temporary allow rule for the SERVER segment keeps early stages unblocked, then it is disabled and replaced by specific rules |

## Implementation

### 1. Virtual machine and network adapters

| Adapter | Mode | Address |
|---|---|---|
| WAN | NAT | `10.0.2.15` (assigned by VirtualBox) |
| STAFF | Internal network | `192.168.10.1/24` |
| SERVER | Internal network | `192.168.20.1/24` |

### 2. Interfaces

- Install OPNsense and assign the three adapters to WAN, STAFF and SERVER.
- Set a static address on STAFF and SERVER. The router address is the default gateway for each segment.
- Reach the web interface from the STAFF network at `https://192.168.10.1`.

### 3. Routing and NAT

- Traffic between STAFF and SERVER is routed by the firewall.
- Outbound NAT on the WAN interface gives both segments internet access.

### 4. DNS

- Unbound listens on the segments.
- The option **Use System Nameservers** is enabled so that Unbound can resolve names through the upstream resolver (see Troubleshooting).

### 5. Firewall rules

- STAFF keeps the default allow rule.
- SERVER starts with a temporary rule that allows traffic from the SERVER network to any destination. This rule is disabled and replaced in Stage 3.

## Verification

| Check | Result | Evidence |
|---|---|---|
| Router console | Interfaces up with the expected addresses | `T00-router-console.png` |

Later stages also depend on the router: the DHCP relay (`T01`) and the domain join (`T02`) need traffic to cross it, and package downloads from `srv-app01` (`T09`) need NAT and DNS.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| A server can `ping 8.8.8.8` but cannot resolve `google.com` | Unbound could not use the upstream resolver, so name queries went unanswered while routing and NAT worked | Enable **Use System Nameservers** in the Unbound DNS settings and apply |

## Limitations

- Segmentation is by subnet. Tagged VLANs (802.1Q) are not used.
- One router and firewall with no high availability.
- The virtual WAN is NAT behind VirtualBox, so inbound access from the internet is not part of this lab.
