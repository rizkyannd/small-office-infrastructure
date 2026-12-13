#!/bin/bash
# Nightly MariaDB backup for srv-app01.
# Dumps all databases from the db container, compresses the dump, validates it,
# writes it to the SMB share on srv-dc01 and removes backups older than KEEP_DAYS.
set -euo pipefail

SHARE="//192.168.20.10/Backup"
MOUNTPOINT="/mnt/backup"
CREDS="/etc/backup/smb-credentials"   # root-only file, never committed
COMPOSE="/home/kaks/office-app/compose.yaml"
DEST="$MOUNTPOINT/app01"
KEEP_DAYS=7
STAMP="$(date +%Y%m%d-%H%M%S)"
OUT="$DEST/officeapp-$STAMP.sql.gz"

MOUNTED_BY_SCRIPT=0
cleanup() {
    rm -f "$OUT.partial"
    if [ "$MOUNTED_BY_SCRIPT" -eq 1 ]; then
        umount "$MOUNTPOINT"
    fi
}
trap cleanup EXIT

if ! mountpoint -q "$MOUNTPOINT"; then
    mount -t cifs "$SHARE" "$MOUNTPOINT" -o credentials="$CREDS",vers=3.0
    MOUNTED_BY_SCRIPT=1
fi

mkdir -p "$DEST"

# The root password is read inside the container, so it never appears in this script.
docker compose -f "$COMPOSE" exec -T db sh -c \
  'MYSQL_PWD="$MARIADB_ROOT_PASSWORD" exec mariadb-dump -uroot --all-databases --single-transaction' \
  | gzip > "$OUT.partial"

# Only a validated file receives its final name.
gzip -t "$OUT.partial"
mv "$OUT.partial" "$OUT"

find "$DEST" -name 'officeapp-*.sql.gz' -mtime +"$KEEP_DAYS" -delete

echo "Backup completed:"
ls -lh "$OUT"
