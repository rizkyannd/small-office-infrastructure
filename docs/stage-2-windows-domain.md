# Stage 2: Windows Domain

## Goal

Provide centralized identity, DNS, DHCP and file sharing for the STAFF network from a domain controller that sits in the SERVER network, so that a workstation on another segment can get an address, join the domain, receive Group Policy and reach only the shares its groups are allowed to use.

## Design decisions

| Decision | Choice | Reason |
|---|---|---|
| Domain name | `office.local` (NetBIOS `OFFICE`) | Short and clear for a lab. See Limitations for the `.local` caveat |
| Domain controller network | One network adapter, on the SERVER segment | A DC with two adapters registers both addresses in DNS, and clients can receive the wrong one. |
| DNS | Zone `office.local` on the DC, forwarder to the router (`192.168.20.1`) | Clients ask one server for both internal names and internet names. The router resolves everything else |
| DHCP location | On the DC, with a relay on OPNsense | Broadcasts do not cross routers. The relay forwards STAFF requests to the DC as unicast, so no second DHCP server is needed |
| DHCP scope | `192.168.10.50 – 192.168.10.200`, exclusion `192.168.10.51 – 192.168.10.99` | A reservation must lie inside the scope. The exclusion keeps the dynamic pool at `.100 – .200` and leaves `.50` for the admin workstation |
| Scope options | 003 router `192.168.10.1`, 006 DNS `192.168.20.10`, 015 domain `office.local` | Clients receive gateway, DNS server and DNS suffix with their address |
| Admin workstation address | Reservation `192.168.10.50` | A fixed address that the server firewall can allow for SSH in the next stage |
| OU structure | `Office` with child OUs `Staff`, `IT`, `Computers`, `Groups` | Group Policy links to OUs, not to the default `Users` and `Computers` containers |
| Permission model | Users go into global security groups, and groups receive the permissions | Adding a new employee means adding one group membership, with no change on the folders |
| Share permissions | `Everyone` Full Control on every share | When share and NTFS permissions are combined, the stricter one wins. Keeping the share open leaves NTFS as the single place to manage access |
| NTFS permissions | Inheritance removed, access granted only to the groups that need it | Least privilege. Rules use the `Administrators` group, not the single `Administrator` account |
| Drive mapping | Group Policy Preference, user configuration, linked to the `Staff` OU | The drive follows the user to any workstation, and nothing is set by hand on the client |

## Implementation

### 1. Domain controller

- Windows Server 2022 (Desktop Experience), VM `srv-dc01`, one adapter on the SERVER network.
- Static address `192.168.20.10/24`, gateway `192.168.20.1`.
- Time zone and name:

```powershell
Set-TimeZone -Id "SE Asia Standard Time"
Rename-Computer -NewName "srv-dc01" -Restart
```

- Install the AD DS role and promote the server to the first domain controller of a new forest, `office.local`.

### 2. DNS

- Zone `office.local` is created by the promotion.
- Forwarder: `192.168.20.1` (Unbound on OPNsense).
- A record `app` pointing to `192.168.20.20`, for `app.office.local` in the next stage.
- Check that `srv-dc01` has a single A record, `192.168.20.10`.

### 3. DHCP

- Install the DHCP role and authorize the server.
- Scope `STAFF`: network `192.168.10.0/24`, range `192.168.10.50 – 192.168.10.200`, exclusion `192.168.10.51 – 192.168.10.99`.
- Options: 003 `192.168.10.1`, 006 `192.168.20.10`, 015 `office.local`.
- Reservation `PC-Admin` for `192.168.10.50`, using the workstation's MAC address.
- Activate the scope after the reservation exists.

### 4. DHCP relay on OPNsense

`Services > DHCPRelay > Configuration`:

- Destination: name `DC`, server `192.168.20.10`.
- Relay: interface `STAFF`, destination `DC`, enabled.
- Save and apply.

The relay adds the STAFF gateway address (`192.168.10.1`) to the request. The DC uses that address to choose the `192.168.10.0/24` scope.

### 5. Workstation joins the domain

- Network adapter set to automatic address and automatic DNS.
- `ipconfig /release` and `ipconfig /renew`, then `ipconfig /all` to confirm the reserved address.
- Rename the computer to `pc-admin01` and join `office.local` with the domain administrator account, then restart.
- On the DC, move the computer object into `Office > Computers`.

### 6. Organizational units, groups and users

| Object | Location | Notes |
|---|---|---|
| `GRP-Staff` | `Office > Groups` | Global security group |
| `GRP-IT` | `Office > Groups` | Global security group |
| `GRP-Backup` | `Office > Groups` | Global security group |
| `andi` | `Office > Staff` | Member of `GRP-Staff` |
| `sinta` | `Office > IT` | Member of `GRP-IT` |
| `svc-backup` | `Office > IT` | Service account for the backup job, member of `GRP-Backup`, password never expires |

### 7. Shares and NTFS permissions

```powershell
New-Item -ItemType Directory -Path C:\Shares\Staff, C:\Shares\IT, C:\Shares\Backup

New-SmbShare -Name Staff  -Path C:\Shares\Staff  -FullAccess "Everyone"
New-SmbShare -Name IT     -Path C:\Shares\IT     -FullAccess "Everyone"
New-SmbShare -Name Backup -Path C:\Shares\Backup -FullAccess "Everyone"
```

Each folder gets the same pattern: remove inherited permissions, then grant only what is needed.

```powershell
icacls C:\Shares\Staff /inheritance:r
icacls C:\Shares\Staff /grant "Administrators:(OI)(CI)F" "SYSTEM:(OI)(CI)F" "OFFICE\GRP-Staff:(OI)(CI)M" "OFFICE\GRP-IT:(OI)(CI)M"
```

| Folder | Group | Right |
|---|---|---|
| `Staff` | `GRP-Staff`, `GRP-IT` | Modify |
| `IT` | `GRP-IT` | Modify |
| `Backup` | `GRP-Backup` | Modify |
| `Backup` | `GRP-IT` | Read |
| All three | `Administrators`, `SYSTEM` | Full control |

`(OI)(CI)` makes a rule apply to files and subfolders. `M` is Modify, `R` is Read, `F` is Full control.

### 8. Group Policy

- GPO `GPO-Staff-Drive`, created and linked to the `Staff` OU.
- `User Configuration > Preferences > Windows Settings > Drive Maps`: action Create, location `\\srv-dc01\Staff`, reconnect, drive letter `S:`.

## Verification

| Check | Result | Evidence |
|---|---|---|
| Lease on the DC | `192.168.10.50` listed as an active reservation in scope `STAFF` | `T01a-dhcp-lease-dc.png` |
| Workstation lease through the relay | Address `192.168.10.50`, gateway `192.168.10.1`, DHCP server `192.168.20.10`, DNS `192.168.20.10`, suffix `office.local` | `T01b-dhcp-relay-client.png` |
| Domain join | `whoami`, `%USERDOMAIN%` is `OFFICE`, primary DNS suffix is `office.local` | `T02-client-join-domain.png` |
| NTFS allows the right group | `andi` opens `\\srv-dc01\Staff` and creates a file | `T03a-ntfs-andi-allowed.png` |
| NTFS blocks other groups | `andi` is denied on `\\srv-dc01\IT` | `T03b-ntfs-andi-denied.png` |
| Drive mapping by GPO | After sign-in, `andi` sees `Staff (S:)` under network locations | `T04-gpo-drive-map.png` |

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| Reservation `192.168.10.50` is rejected or never handed out | The original plan used the scope `.100 – .200`, so the reservation lay outside it | Widen the scope to `.50 – .200` and exclude `.51 – .99`. Create the reservation before activating the scope |
| `ipconfig` shows `Connection-specific DNS Suffix: office.local` but `Primary Dns Suffix` is empty | The adapter suffix comes from DHCP option 015 and does not mean the computer is in the domain. The primary suffix is set by the domain join | Join the domain, then check again |
| Network view in File Explorer is empty, while `\\srv-dc01\Staff` opens | Network discovery uses broadcasts, which do not cross the router, and `srv-dc01` is in another segment | Open shares by UNC path, or map them with Group Policy |
| Domain user cannot sign in: "your domain isn't available" | A first sign-in with a domain account needs a domain controller, because no credentials are cached yet. The DC or the router in front of it was not running | Start `rtr-fw01`, then `srv-dc01`, wait for the services, then sign in |
| Workstation comes up with a 169.254.x.x address after a boot while the DC was off | The workstation could not reach the DHCP server (the DC), so Windows gave itself an automatic private address (APIPA) | Boot in order: router, domain controller, workstations, then run ipconfig /renew |

## Limitations

- The `.local` suffix is reserved for multicast DNS (RFC 6762). It works in this lab, but a production domain would use a subdomain of a registered name, for example `ad.example.com`.
- One domain controller and one DHCP server, with no redundancy or DHCP failover.
- One relay and one Group Policy Object. Larger environments would split policies by purpose and test them before linking.
- Access to shares is not audited. File access logging would be the next step for a real office.
- Windows Server and Windows 11 run as evaluation editions, which expire.
