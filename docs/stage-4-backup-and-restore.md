# Stage 4: Backup and Restore

## Goal

Back up the application database every night to a file share on the domain controller, using an account that can do nothing else, and prove the backup can be restored.

## Design decisions

| Decision | Choice | Reason |
|---|---|---|
| Backup target | SMB share `\\srv-dc01\Backup` | Keeps backups off the application server and reuses the NTFS permission model from Stage 2 |
| Identity | Dedicated account `svc-backup` in `GRP-Backup` | Write access to Backup only. It is denied on Staff and IT (T16) |
| Credentials | Root-only file `/etc/backup/smb-credentials` (mode 600) | No password in the script, in `/etc/fstab` or in the repository |
| Database password | Read inside the container at run time | The script never contains it |
| Output handling | Write to `.partial`, validate with `gzip -t`, then rename | A failed run cannot leave a corrupt file with a valid name |
| Mount handling | The script mounts the share and unmounts it on exit, including on failure | No lingering mount between runs |
| Retention | 7 days, removed by `find -mtime +7 -delete` | Bounds share usage |
| Scheduling | systemd timer with `Persistent=true` | A run missed while the lab VM was off executes at the next boot |

Script: [`scripts/backup-app01.sh`](../scripts/backup-app01.sh)

## Implementation

1. Install the SMB client: `sudo apt install -y cifs-utils`.
2. Store the service account credentials in `/etc/backup/smb-credentials` (`username`, `password`, `domain=OFFICE`), owned by root with mode `600`.
3. Install the script at `/usr/local/bin/backup-app01.sh` with mode `750`.
4. Create `backup-app01.service` (`Type=oneshot`, runs after `network-online.target` and `docker.service`) and `backup-app01.timer` (`OnCalendar=*-*-* 02:00:00`, `Persistent=true`).
5. Enable the timer: `sudo systemctl enable --now backup-app01.timer`.

The server clock runs in UTC, so 02:00 UTC is 09:00 in Jakarta time.

## Verification

| Check | Result | Evidence |
|---|---|---|
| Timer scheduled, backup runs and completes | `NEXT` and `LAST` populated, backup file written. The run after a reboot shows the timer fired on its own | `T14a-backup-timer-run.png` |
| Restore after deliberate deletion | Test database dropped, restored from the latest backup, data returned | `T14b-restore-test.png` |
| `sinta` (IT) can read Backup but not write | Directory listing succeeds, file creation returns access denied | `T15-sinta-backup-readonly.png` |
| `svc-backup` cannot read or write Staff and IT | Mount succeeds (share permission is open), reads and writes are denied by NTFS | `T16-svc-backup-denied.png` |

### Restore procedure

```bash
LATEST=$(sudo ls -t /mnt/backup/app01/officeapp-*.sql.gz | head -1)
sudo zcat "$LATEST" | docker compose exec -T db sh -c 'MYSQL_PWD="$MARIADB_ROOT_PASSWORD" mariadb -uroot'
```

The restore test created a database and a table with one row, took a backup, dropped the database, restored from the newest file and queried the row back.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `could not resolve address for srv-dc01` | The server uses Unbound for DNS, which does not know domain host names | Mount by IP address `192.168.20.10` |
| `touch: Permission denied` on the mounted share as a normal user | The CIFS mount presents files as owned by root | Run with `sudo`. The script runs as root through systemd |
| Mount of Staff and IT succeeds for `svc-backup` | Share permissions are open by design, NTFS enforces access | Test with `ls` and `touch`, not with `mount` alone |
| `no configuration file provided` from `docker compose` | Command run outside the project folder | `cd ~/office-app` or use `-f <path>/compose.yaml` |

## Limitations

- Single backup target on the same virtual network. There is no off-site copy.
- Restore was tested on a small database. Restore time was not measured.
- The database dump is not encrypted at rest on the share. Access is limited by NTFS permissions.
