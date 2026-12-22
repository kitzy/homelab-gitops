# Runs on pve1 as root, sent there by apply.sh. Args: staging directory, check|apply.
set -euo pipefail
STAGE=$1
MODE=$2
changed=()

# run DESCRIPTION COMMAND...: print the change, and make it only when applying.
run() {
  local what=$1
  shift
  echo "change: $what"
  changed+=("$what")
  if [ "$MODE" = apply ]; then "$@" >/dev/null; fi
}

# --- Files -------------------------------------------------------------------
while IFS= read -r f; do
  dst=/$f
  mode=644
  if [ -x "$STAGE/$f" ]; then mode=755; fi
  if [ -f "$dst" ] && cmp -s "$STAGE/$f" "$dst" && [ "$(stat -c %a "$dst")" = "$mode" ]; then
    continue
  fi
  diff -u "$dst" "$STAGE/$f" 2>/dev/null | tail -n +3 || true
  run "$dst" install -D -o root -g root -m "$mode" "$STAGE/$f" "$dst"
done < <(cd "$STAGE" && find . -type f -printf '%P\n' | sort)

touched() { grep -q "^$1" <<<"$(printf '%s\n' "${changed[@]:-}")"; }

# --- Services ----------------------------------------------------------------
if touched /etc/ssh/ && [ "$MODE" = apply ]; then
  # Never reload a config sshd rejects: that could lock everyone out.
  sshd -t
  systemctl reload ssh
fi
if touched /etc/systemd/ && [ "$MODE" = apply ]; then systemctl daemon-reload; fi
if touched /etc/apt/ && [ "$MODE" = apply ]; then apt-get update -qq; fi
if touched /etc/network/; then
  # Not loaded here: a mistake would cut off this SSH session.
  echo "note: load the network config with 'ifreload -a' on pve1. See proxmox/README.md."
fi
if ! systemctl is-enabled -q renew-tailscale-cert.timer 2>/dev/null; then
  run "enable renew-tailscale-cert.timer" systemctl enable --now renew-tailscale-cert.timer
fi

# --- Storage: allow cloud-init snippets on "local" -----------------------------
content=$(sed -n '/^dir: local$/,/^$/s/^\s*content //p' /etc/pve/storage.cfg)
if [[ ",$content," != *,snippets,* ]]; then
  run "allow snippets on storage local" pvesm set local --content "$content,snippets"
fi

# --- API user for CI ---------------------------------------------------------
# GitHub Actions manages VMs as tofu@pve with an API token. The role can't touch
# the host's settings, users or permissions, or open a console or shell.
# The token itself is created by hand (see proxmox/README.md).
ROLE=TofuVM
PRIVS="Datastore.AllocateSpace Datastore.AllocateTemplate Datastore.Audit SDN.Use Sys.AccessNetwork Sys.Audit VM.Allocate VM.Audit VM.Config.CDROM VM.Config.CPU VM.Config.Cloudinit VM.Config.Disk VM.Config.HWType VM.Config.Memory VM.Config.Network VM.Config.Options VM.GuestAgent.Audit VM.PowerMgmt"
sorted() { tr ', ' '\n' | grep . | sort | paste -sd, -; }
have=$(pvesh get /access/roles --output-format json \
  | perl -MJSON -0ne 'for (@{decode_json($_)}) { print $_->{privs} if $_->{roleid} eq "'"$ROLE"'" }' | sorted || true)
if [ -z "$have" ]; then
  run "create role $ROLE" pveum role add "$ROLE" --privs "$PRIVS"
elif [ "$have" != "$(echo "$PRIVS" | sorted)" ]; then
  run "update role $ROLE" pveum role modify "$ROLE" --privs "$PRIVS"
fi
if ! grep -q '^user:tofu@pve:' /etc/pve/user.cfg; then
  run "create user tofu@pve" pveum user add tofu@pve --comment "GitHub Actions, homelab-gitops proxmox/terraform"
fi
for path in /vms /nodes/pve1 /storage/local /storage/local-zfs /sdn/zones/localnetwork; do
  if ! grep -q "^acl:1:$path:tofu@pve:$ROLE:" /etc/pve/user.cfg; then
    run "grant $ROLE on $path to tofu@pve" pveum acl modify "$path" --users tofu@pve --roles "$ROLE"
  fi
done

if [ ${#changed[@]} -eq 0 ]; then
  echo "pve1 matches the repo."
elif [ "$MODE" = check ]; then
  echo "${#changed[@]} change(s) pending. Run again with --apply to make them."
else
  echo "Applied ${#changed[@]} change(s)."
fi
