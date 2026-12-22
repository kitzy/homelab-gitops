#!/usr/bin/env bash
# Apply pve1's host settings (proxmox/host/files) over SSH. Run from a laptop with
# root SSH access to pve1; CI has none, on purpose.
#
#   proxmox/host/apply.sh           show what would change (default)
#   proxmox/host/apply.sh --apply   make the changes
#
# Safe to re-run. Files removed from the repo are not removed from the host.
#
# Environment:
#   PVE_SSH   SSH destination (default root@pve1)
set -euo pipefail

MODE=check
case "${1:-}" in
  "") ;;
  --apply) MODE=apply ;;
  *) echo "usage: $0 [--apply]" >&2; exit 2 ;;
esac

cd "$(dirname "$0")"
REMOTE=${PVE_SSH:-root@pve1}
rssh() { ssh -o BatchMode=yes -o ConnectTimeout=10 "$REMOTE" "$@"; }

STAGE=$(rssh mktemp -d /root/host-apply.XXXXXX)
trap 'rssh "rm -rf \"$STAGE\""' EXIT
COPYFILE_DISABLE=1 tar -C files --exclude .DS_Store -cf - . | rssh "tar -C '$STAGE' --no-same-owner -xf -"
rssh "bash -s -- '$STAGE' '$MODE'" < remote.sh
