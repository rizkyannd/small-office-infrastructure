# Stage 3: Application Server

## Goal

Run an internal web application on `srv-app01` so that it is reachable only over HTTPS from the STAFF network, with the database unreachable from anywhere except the application, and with firewall rules that allow only what the server needs.

## Design decisions

| Decision | Choice | Reason |
|---|---|---|
| SSH access | Ed25519 key, password login disabled | Removes password guessing as an attack path |
| SSH source | Port 22 allowed only from the admin workstation `192.168.10.50` | Least privilege. Verified by a blocked attempt from `srv-dc01` |
| Host firewall | UFW, default deny incoming | Everything not listed is closed |
| Containers | Docker Engine and Compose plugin from the official repository | Current versions and a supported update path |
| Database exposure | `db` service has no `ports:` | Reachable only on the Compose network, by the application container |
| Application exposure | Published on `127.0.0.1:8080` only | Docker-published ports bypass UFW, so only Nginx on the host may reach the app |
| Reverse proxy | Nginx on the host, TLS on 443, port 80 redirects to HTTPS | Standard UFW management and a single public entry point |
| Certificate | Self-signed for `app.office.local` | Free and sufficient for a lab. Browsers show a warning (see Limitations) |
| Startup order | Healthcheck on MariaDB, application waits for `service_healthy` | Prevents the application starting before the database is ready |
| Secrets | Passwords in `.env` (mode 600, listed in `.gitignore`) | Keeps secrets out of `compose.yaml` and the repository |
| Outbound control | OPNsense rules replace the temporary "SERVER net to any" rule | Server may only use DNS, NTP and web. SERVER to STAFF is blocked |

Configuration: [`configs/compose.yaml`](../configs/compose.yaml), [`configs/nginx-app.office.local.conf`](../configs/nginx-app.office.local.conf)

## Implementation

### 1. SSH hardening

- Key-based login from the admin workstation.
- `PasswordAuthentication no` in `/etc/ssh/sshd_config.d/01-hardening.conf`.

### 2. Host firewall (UFW)

```
default deny incoming
allow 22/tcp  from 192.168.10.50
allow 80,443/tcp from 192.168.10.0/24
```

### 3. Docker and the application stack

- Install Docker Engine and the Compose plugin from the official repository.
- Add the administrator account to the `docker` group. Membership is equivalent to root on the host, because a member can start a container that mounts the whole filesystem, so it is limited to the administrator.
- Create the project folder, `.env` with generated passwords, and `compose.yaml`.
- Start with `docker compose up -d`.

### 4. Nginx reverse proxy with HTTPS

- Install Nginx, create a self-signed certificate with a Subject Alternative Name for `app.office.local` (modern browsers ignore the Common Name).
- Enable the site, test with `nginx -t`, apply with `systemctl reload nginx`.

### 5. Firewall rules on OPNsense (SERVER interface)

Rules are evaluated top to bottom and stop at the first match. The temporary rule remains below them, disabled.

| # | Action | Protocol | Source | Destination | Port | Description |
|---|---|---|---|---|---|---|
| 1 | Pass | UDP | 192.168.20.10 | This Firewall | 67 | DHCP relay reply from DC |
| 2 | Pass | TCP/UDP | SERVER net | SERVER address | 53 | DNS to Unbound |
| 3 | Pass | UDP | SERVER net | any | 123 | NTP time sync |
| 4 | Pass | TCP | SERVER net | any | 80, 443 (alias `WEB_PORTS`) | Outbound web (updates, Docker pulls) |
| 5 | Block | any | SERVER net | STAFF net | any | Block SERVER to STAFF |
| 6 | (disabled) | any | SERVER net | any | any | Temporary lab rule |

Before the change, the router configuration was exported and a VM snapshot was taken, so the change could be reverted quickly.

## Verification

| Check | Result | Evidence |
|---|---|---|
| SSH from the admin workstation | Connects | `T05-ssh-from-client.png` |
| SSH with key | Logs in without a password | `T06-ssh-key-login.png` |
| SSH with password | Rejected | `T07-ssh-password-disabled.png` |
| UFW active, default deny | Status active, only the allowed rules | `T08a-ufw-active.png` |
| SSH from `srv-dc01` | Blocked, while ping still works | `T08b-ssh-blocked-from-dc.png` |
| Docker installed | Engine, Compose, service active, `hello-world` runs | `T09-docker-installed.png` |
| Stack running | `db` healthy, `app` up, port 8080 bound to `127.0.0.1`, no listener on 3306 | `T10-compose-running.png` |
| HTTPS from the admin workstation | Application login page served at `https://app.office.local` | `T11-https-app-office-local.png` |
| Web rules on UFW | 80 and 443 only from `192.168.10.0/24`, redirect returns `301` | `T12-ufw-web-rules.png` |
| OPNsense rule set | Rules 1 to 5 above the disabled temporary rule | `T13a-opnsense-server-rules.png` |
| SERVER to STAFF blocked | Block entry labeled "Block SERVER to STAFF" in the live log | `T13b-opnsense-block-log.png` |

After the rules were tightened, DNS resolution and `apt update` from the server worked, and the DHCP lease on the admin workstation renewed normally.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `NO_PUBKEY` during `apt update` after adding the Docker repository | The `/etc/apt/keyrings` folder lacked the execute permission for other users, so apt could not read the key | `sudo chmod 755 /etc/apt/keyrings` |
| `additional properties 'service' not allowed` | The top-level key was typed `service:` instead of `services:` | Correct the key, validate with `docker compose config -q` |
| `db` stays `unhealthy` while its log says `ready for connections` | Typo in the healthcheck option (`--indodb_initialized` instead of `--innodb_initialized`), so the check could never pass. A longer `start_period` was also added for the slow first initialization | Fix the spelling and re-run `docker compose up -d` |
| `nginx -t`: `invalid URL prefix` | Malformed `proxy_pass` line | Rewrite the line, re-test |
| `nginx -t`: `cannot load certificate key` | Typos in the key path (`pricvate`, `ffice`) | Correct the path to `/etc/ssl/private/app.office.local.key` |
| DNS and `apt update` time out after the new OPNsense rules | The DNS rule had its Source set to `STAFF network` instead of `SERVER net`, so no server traffic matched it and the default deny dropped it. The live log showed "Default deny / state violation" | Set Source to `SERVER net`, save and apply |
| `ping 8.8.8.8` fails from the server | ICMP is not in the allow list | Expected behavior. Use DNS and HTTP checks instead |

## Limitations

- The certificate is self-signed, so browsers show a warning. A production setup would use an internal certificate authority.
- Adminer stands in for a business application. The focus of the stage is the infrastructure around it.
- Single application server, no high availability.
- `docker` group membership grants root-equivalent access and must stay limited to administrators.
