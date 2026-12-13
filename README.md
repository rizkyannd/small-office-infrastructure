# Small Office Infrastructure

A small-office network built end to end in a virtual lab: a firewall with two network segments, a Windows domain with file shares and Group Policy, a hardened Linux application server running containers behind HTTPS, and automated backups with a tested restore.

Every claim in this repository is backed by a screenshot in [`evidence/`](evidence/).

## Goals

- Segment the network into STAFF and SERVER zones and control traffic between them.
- Provide centralized identity, DHCP, DNS and file sharing with Active Directory.
- Enforce least privilege with NTFS permissions, UFW and firewall rules.
- Run an application stack in containers without exposing the database.
- Back up the database automatically and prove it can be restored.

## Architecture

| VM | Role | Address |
|---|---|---|
| `rtr-fw01` | OPNsense router and firewall | WAN (NAT) 10.0.2.15, STAFF 192.168.10.1/24, SERVER 192.168.20.1/24 |
| `srv-dc01` | Windows Server 2022: AD DS, DNS, DHCP, file shares | 192.168.20.10 |
| `srv-app01` | Ubuntu Server: Docker, Nginx, backup jobs | 192.168.20.20 |
| `pc-admin01` | Windows 11 admin workstation | DHCP reservation 192.168.10.50 |

Domain: `office.local` (NetBIOS `OFFICE`).

```
                     Internet
                         |
                  [ rtr-fw01 ]  OPNsense
                   /          \
       STAFF 192.168.10.0/24   SERVER 192.168.20.0/24
              |                   |             |
        [ pc-admin01 ]      [ srv-dc01 ]   [ srv-app01 ]
                            AD DS / DNS     Nginx (443)
                            DHCP / Shares     |
                                            Adminer (127.0.0.1:8080)
                                              |
                                            MariaDB (internal only)
```

## What was built

| Stage | Summary | Guide | Evidence |
|---|---|---|---|
| 1. Router and segments | OPNsense with routing, NAT and DNS across two segments | [Stage_1](docs/stage-1-router-and-segments.md) | T00 |
| 2. Windows domain | AD DS, DHCP with relay across segments, OU and group design, NTFS-restricted shares, drive mapping by GPO | [Stage_2](docs/stage-2-active-directory.md) | T01-T04 |
| 3. Application server | SSH key-only login, UFW default deny, Docker Compose stack, Nginx reverse proxy with HTTPS, tightened firewall rules | [Stage_3](docs/stage-3-app-server.md) | T05-T13 |
| 4. Backup and restore | Nightly database dump to an SMB share by a least-privilege service account, systemd timer, restore test | [Stage_4](docs/stage-4-backup-and-restore.md) | T14-T16 |
## Key design decisions

- **DHCP relay instead of a second DHCP server.** Broadcasts do not cross routers, so OPNsense relays STAFF requests to the domain controller.
- **Share permissions open, NTFS restrictive.** Access is controlled in one place (NTFS), with group-based rules for Staff, IT and Backup.
- **Database not published to the host.** MariaDB has no `ports:` mapping and is reachable only by the application container.
- **Application bound to `127.0.0.1`.** Docker publishes ports through its own firewall rules that bypass UFW, so only Nginx on the host can reach the app.
- **SSH by key, restricted by source.** Password login is disabled and port 22 is allowed only from the admin workstation.
- **Backups written to a temporary file first.** The dump is validated before it receives its final name, so a failed run never leaves a corrupt backup behind.
- **Dedicated backup account.** `svc-backup` can write to Backup and is denied on Staff and IT.

## Verification

All checks are documented with screenshots. Highlights:

- Firewall block of SERVER to STAFF traffic is visible in the log: `T13b`
- Database restored from backup after deliberate deletion: `T14b`
- `sinta` can read but not write backups: `T15`
- `svc-backup` is denied on Staff and IT shares: `T16`

The full list is in [`evidence/`](evidence/).

## Repository layout

```
README.md
docs/            stage-by-stage guides and troubleshooting
evidence/        verification screenshots (T00-T16)
scripts/         backup script
configs/         Docker Compose and Nginx configuration
```

Secrets (`.env`, credentials, private keys, firewall configuration exports) are intentionally not included.

## Author

**Rizky Ananda**
Informatics student building a system administration foundation, with Cloud Engineer as the long-term goal.

- LinkedIn: [[Rizky Ananda]](https://www.linkedin.com/in/rizky-ananda-b1bb07342/)
