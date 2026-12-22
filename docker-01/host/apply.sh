#!/usr/bin/env bash
# Set up docker-01 itself (docker-01/host/files plus remote.sh) over SSH. Run from
# a laptop; the containers are deployed separately, by Doco-CD.
#
#   docker-01/host/apply.sh           show what would change (default)
#   docker-01/host/apply.sh --apply   make the changes
#
# Safe to re-run. Files removed from the repo are not removed from the VM.
#
# Environment:
#   DOCKER01_SSH   SSH destination (default kitzy@docker-01)
set -euo pipefail

MODE=check
case "${1:-}" in
  "") ;;
  --apply) MODE=apply ;;
  *) echo "usage: $0 [--apply]" >&2; exit 2 ;;
esac

cd "$(dirname "$0")"
REMOTE=${DOCKER01_SSH:-kitzy@docker-01}
rssh() { ssh -o BatchMode=yes -o ConnectTimeout=10 "$REMOTE" "$@"; }

STAGE=$(rssh sudo mktemp -d /root/host-apply.XXXXXX)
trap 'rssh "sudo rm -rf \"$STAGE\""' EXIT
COPYFILE_DISABLE=1 tar -C files --exclude .DS_Store -cf - . | rssh "sudo tar -C '$STAGE' --no-same-owner -xf -"
rssh "sudo bash -s -- '$STAGE' '$MODE'" < remote.sh
