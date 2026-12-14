# Troubleshooting

Real problems met while building this lab, grouped by stage. Each entry lists what was seen, what caused it and how it was fixed.

## General approach

1. Read the exact error text before changing anything.
2. Change one thing at a time, then re-test.
3. Use the firewall log to tell a blocked packet from a dead service: a timeout with a block entry in the live log points to a rule, not to the service.
4. Before risky firewall changes, export the configuration and take a VM snapshot.

## Stage 1: Router and segments

Guide: [stage-1-router-and-segments.md](stage-1-router-and-segments.md)

| Symptom | Cause | Fix |
|---|---|---|
| A server can `ping 8.8.8.8` but cannot resolve `google.com` | Unbound could not use the upstream resolver, so name queries went unanswered while routing and NAT worked | Enable **Use System Nameservers** in the Unbound DNS settings and apply |

## Stage 2: Windows domain

Guide: [stage-2-windows-domain.md](stage-2-windows-domain.md)

| Symptom | Cause | Fix |
|---|---|---|
| Reservation `192.168.10.50` is rejected or never handed out | The original plan used the scope `.100 - .200`, so the reservation lay outside it | Widen the scope to `.50 - .200` and exclude `.51 - .99`. Create the reservation before activating the scope |
| `ipconfig` shows `Connection-specific DNS Suffix: office.local` but `Primary Dns Suffix` is empty | The adapter suffix comes from DHCP option 015 and does not mean the computer is in the domain. The primary suffix is set by the domain join | Join the domain, then check again |
| Network view in File Explorer is empty, while `\\srv-dc01\Staff` opens | Network discovery uses broadcasts, which do not cross the router, and `srv-dc01` is in another segment | Open shares by UNC path, or map them with Group Policy |
| Domain user cannot sign in: "your domain isn't available" | A first sign-in with a domain account needs a domain controller, because no credentials are cached yet. The DC or the router in front of it was not running | Start `rtr-fw01`, then `srv-dc01`, wait for the services, then sign in |
| Workstation comes up with a 169.254.x.x address after a boot while the DC was off | The workstation could not reach the DHCP server (the DC), so Windows gave itself an automatic private address (APIPA) | Boot in order: router, domain controller, workstations, then run ipconfig /renew |

## Stage 3: Application server

Guide: [stage-3-app-server.md](stage-3-app-server.md)

| Symptom | Cause | Fix |
|---|---|---|
| `NO_PUBKEY` during `apt update` after adding the Docker repository | The `/etc/apt/keyrings` folder lacked the execute permission for other users, so apt could not read the key | `sudo chmod 755 /etc/apt/keyrings` |
| `additional properties 'service' not allowed` | The top-level key was typed `service:` instead of `services:` | Correct the key, validate with `docker compose config -q` |
| `db` stays `unhealthy` while its log says `ready for connections` | Typo in the healthcheck option (`--indodb_initialized` instead of `--innodb_initialized`), so the check could never pass. A longer `start_period` was also added for the slow first initialization | Fix the spelling and re-run `docker compose up -d` |
| `nginx -t`: `invalid URL prefix` | Malformed `proxy_pass` line | Rewrite the line, re-test |
| `nginx -t`: `cannot load certificate key` | Typos in the key path | Correct the path to `/etc/ssl/private/app.office.local.key` |
| DNS and `apt update` time out after the new OPNsense rules | The DNS rule had its Source set to `STAFF network` instead of `SERVER net`, so no server traffic matched it and the default deny dropped it. The live log showed "Default deny / state violation" | Set Source to `SERVER net`, save and apply |
| `ping 8.8.8.8` fails from the server after the rules are tightened | ICMP is not in the allow list | Expected behavior. Use DNS and HTTP checks instead |

## Stage 4: Backup and restore

Guide: [stage-4-backup-and-restore.md](stage-4-backup-and-restore.md)

| Symptom | Cause | Fix |
|---|---|---|
| `could not resolve address for srv-dc01` when mounting the share | The server uses Unbound for DNS, which does not know domain host names | Mount by IP address `192.168.20.10` |
| `touch: Permission denied` on the mounted share as a normal user | The CIFS mount presents files as owned by root | Run with `sudo`. The script runs as root through systemd |
| Mount of Staff and IT succeeds for `svc-backup` | Share permissions are open by design, NTFS enforces access | Test with `ls` and `touch`, not with `mount` alone |
| `no configuration file provided` from `docker compose` | Command run outside the project folder | `cd ~/office-app` or use `-f <path>/compose.yaml` |
