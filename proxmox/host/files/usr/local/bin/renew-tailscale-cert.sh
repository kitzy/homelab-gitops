#!/bin/bash
# Fetch the Tailscale-issued certificate for this node and install it in Proxmox.
# Run weekly by renew-tailscale-cert.timer. pveproxy restarts only on a new cert.
set -euo pipefail
umask 077
NAME=$(tailscale status --json --peers=false | perl -MJSON -0ne 'print decode_json($_)->{Self}{DNSName}')
NAME=${NAME%.}
[ -n "$NAME" ] || { echo "no tailnet name; is tailscale up?" >&2; exit 1; }
DIR=$(mktemp -d)
trap 'rm -rf "$DIR"' EXIT
# Ask for a fresh certificate once under 30 days remain.
tailscale cert --min-validity 720h --cert-file "$DIR/cert.pem" --key-file "$DIR/key.pem" "$NAME"
if cmp -s "$DIR/cert.pem" /etc/pve/local/pveproxy-ssl.pem; then
  echo "certificate for $NAME unchanged"
else
  pvenode cert set "$DIR/cert.pem" "$DIR/key.pem" --force 1 --restart 1 >/dev/null
  echo "installed new certificate for $NAME"
fi
openssl x509 -noout -enddate -in /etc/pve/local/pveproxy-ssl.pem
