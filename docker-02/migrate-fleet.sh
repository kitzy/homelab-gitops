#!/usr/bin/env bash
# Load Fleet's newest DigitalOcean backup (the restic repository in the R2 bucket
# kitzy-homelab-backups) into the database on docker-02, replacing what is there.
# Run from a laptop signed in to 1Password. Reads from DigitalOcean's backups only;
# nothing there changes. See "Moving Fleet here" in docker-02/README.md.
#
# Environment:
#   DOCKER02_SSH   SSH destination (default kitzy@docker-02)
set -euo pipefail

REMOTE=${DOCKER02_SSH:-kitzy@docker-02}
rssh() { ssh -o BatchMode=yes -o ConnectTimeout=10 "$REMOTE" "$@"; }

running=$(rssh "sudo docker ps -q --filter name='^fleet\$'")
if [ -n "$running" ]; then
  echo "Fleet is already running on docker-02. This would replace its live database." >&2
  exit 1
fi

echo "Restoring the newest backup"
account=$(op read 'op://GitHub/Cloudflare R2 Terraform/account_id')
password=$(op read 'op://GitHub/homelab-do app secrets/RESTIC_PASSWORD')
key_id=$(op read 'op://GitHub/R2 backups homelab-do/AWS_ACCESS_KEY_ID')
key=$(op read 'op://GitHub/R2 backups homelab-do/AWS_SECRET_ACCESS_KEY')
trap 'rssh "sudo rm -rf /srv/appdata/fleet-migrate"' EXIT
# The secrets go over stdin, so they are never on a command line or on disk.
printf '%s\n' \
  "RESTIC_REPOSITORY=s3:https://$account.r2.cloudflarestorage.com/kitzy-homelab-backups" \
  "RESTIC_PASSWORD=$password" \
  "AWS_ACCESS_KEY_ID=$key_id" \
  "AWS_SECRET_ACCESS_KEY=$key" \
  "AWS_DEFAULT_REGION=auto" |
  rssh 'sudo install -d -m 700 /srv/appdata/fleet-migrate &&
    sudo docker run --rm --env-file /dev/stdin -v /srv/appdata/fleet-migrate:/restore \
      --entrypoint sh restic/restic:0.20.0 -c "
        restic snapshots --no-lock --host homelab-do --latest 1 &&
        restic restore latest --no-lock --host homelab-do --target /restore"'

echo "Loading it into fleet-db"
rssh sudo bash -s <<'REMOTE_SCRIPT'
set -euo pipefail
dump=/srv/appdata/fleet-migrate/dumps/fleet.sql
tail -n 1 "$dump" | grep '^-- Dump completed' || { echo "The dump is incomplete" >&2; exit 1; }
docker exec fleet-db sh -c 'MYSQL_PWD=$MYSQL_ROOT_PASSWORD mysql -u root -e "DROP DATABASE IF EXISTS fleet; CREATE DATABASE fleet"' </dev/null
# The view was made by a user that doesn't exist here, so drop its name.
sed -E 's#/\*!50013 DEFINER=`[^`]+`@`[^`]+` (SQL SECURITY [A-Z]+) \*/#/*!50013 \1 */#' "$dump" |
  docker exec -i fleet-db sh -c 'MYSQL_PWD=$MYSQL_PASSWORD mysql -u fleet fleet'
want=$(grep -c '^-- Table structure for table' "$dump")
docker exec -e WANT="$want" fleet-db sh -c 'MYSQL_PWD=$MYSQL_PASSWORD mysql -u fleet --table -e "
  SELECT (SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = \"fleet\" AND table_type = \"BASE TABLE\") AS tables_loaded,
    $WANT AS tables_in_dump, (SELECT COUNT(*) FROM users) AS users, (SELECT COUNT(*) FROM hosts) AS hosts,
    (SELECT MAX(seen_time) FROM host_seen_times) AS last_check_in_utc" fleet' </dev/null
REMOTE_SCRIPT
echo "Done."
