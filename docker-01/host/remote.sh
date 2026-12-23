# Runs on docker-01 as root, sent there by apply.sh. Args: staging directory, check|apply.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
STAGE=$1
MODE=$2
changed=()

# run DESCRIPTION COMMAND...: print the change, and make it only when applying.
# This script arrives on stdin, so commands mustn't read from it.
run() {
  local what=$1
  shift
  echo "change: $what"
  changed+=("$what")
  if [ "$MODE" = apply ]; then "$@" </dev/null >/dev/null; fi
}

# --- Package sources -----------------------------------------------------------
# Tailscale's own repo, and Debian's firmware for the graphics chip.
KEY=/usr/share/keyrings/tailscale-archive-keyring.gpg
if [ ! -s "$KEY" ]; then
  run "add Tailscale's package key" curl -fsSL -o "$KEY" https://pkgs.tailscale.com/stable/debian/trixie.noarmor.gpg
fi
if grep -q '^Components: main$' /etc/apt/sources.list.d/debian.sources; then
  run "enable Debian's non-free-firmware" \
    sed -i 's/^Components: main$/Components: main non-free-firmware/' /etc/apt/sources.list.d/debian.sources
fi

# --- Files -------------------------------------------------------------------
# %5C in a name stands for a backslash: systemd needs one for a mount point with a
# dash in it, but Doco-CD refuses to clone a repo with one in a file name.
while IFS= read -r f; do
  dst=/${f//%5C/\\}
  mode=644
  if [ -x "$STAGE/$f" ]; then mode=755; fi
  if [ -f "$dst" ] && cmp -s "$STAGE/$f" "$dst" && [ "$(stat -c %a "$dst")" = "$mode" ]; then
    continue
  fi
  diff -u "$dst" "$STAGE/$f" 2>/dev/null | tail -n +3 || true
  run "$dst" install -D -o root -g root -m "$mode" "$STAGE/$f" "$dst"
done < <(cd "$STAGE" && find . -type f -printf '%P\n' | sort)

if [ "$MODE" = apply ] && [ ${#changed[@]} -gt 0 ]; then
  systemctl daemon-reload
  apt-get update -qq
fi

# --- Packages ----------------------------------------------------------------
# linux-image-amd64: Debian's cloud kernel has no graphics driver.
installed() { [[ "$(dpkg-query -W -f '${Status}' "$1" 2>/dev/null)" == *"ok installed" ]]; }
missing=()
for p in linux-image-amd64 firmware-intel-graphics nfs-common rsync tailscale; do
  installed "$p" || missing+=("$p")
done
if [ ${#missing[@]} -gt 0 ]; then
  run "install ${missing[*]}" apt-get install -y -qq "${missing[@]}"
fi
# Removed only once the full kernel is there, so something is always bootable.
if installed linux-image-amd64; then
  mapfile -t cloud < <(dpkg-query -W -f '${Package} ${Status}\n' 'linux-image-*cloud-amd64' 2>/dev/null | awk '/ok installed/{print $1}')
  if [ ${#cloud[@]} -gt 0 ]; then
    run "remove the cloud kernel (reboot afterwards)" apt-get purge -y -qq "${cloud[@]}"
  fi
fi

# --- Tailscale Services --------------------------------------------------------
# Serve each app in /etc/tailscale/services over HTTPS, and stop serving any that
# was removed from it. Uses the CLI rather than `tailscale serve set-config`,
# whose file can't put HTTPS in front of a plain HTTP app.
if ! tailscale status >/dev/null 2>&1; then
  echo "note: Tailscale isn't logged in, so its services weren't checked (see docker-01/README.md)"
else
  mapfile -t want < <(awk '!/^#/ && NF == 2 {print $1, $2}' "$STAGE/etc/tailscale/services" | sort)
  mapfile -t have < <(tailscale serve status --json | python3 -c '
import json, sys
for svc, conf in ((json.load(sys.stdin) or {}).get("Services") or {}).items():
    https = ((conf.get("TCP") or {}).get("443") or {}).get("HTTPS")
    targets = [h.get("Proxy", "") for w in (conf.get("Web") or {}).values() for h in w["Handlers"].values()]
    ok = https and len(targets) == 1 and targets[0].startswith("http://127.0.0.1:")
    print(svc.removeprefix("svc:"), targets[0].rsplit(":", 1)[1] if ok else "other")' | sort)
  for s in "${have[@]}"; do
    [[ " ${want[*]%% *} " == *" ${s%% *} "* ]] ||
      run "stop serving svc:${s%% *}" tailscale serve clear "svc:${s%% *}" </dev/null
  done
  for s in "${want[@]}"; do
    [[ " ${have[*]/%/,} " == *" $s, "* ]] ||
      run "serve svc:${s% *} from port ${s#* }" \
        tailscale serve --service="svc:${s% *}" --https=443 "http://127.0.0.1:${s#* }" </dev/null
  done
fi

# --- Disks and mounts ----------------------------------------------------------
# disk NAME LABEL: format an extra disk, only if it is completely blank.
disk() {
  local dev=/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_drive-$1
  if [ -e "/dev/disk/by-label/$2" ]; then return; fi
  if [ ! -e "$dev" ]; then
    echo "note: the $2 disk ($1) isn't attached yet"
  elif [ -n "$(blkid -p "$dev" || true)" ]; then
    echo "error: $dev has data on it but no $2 label" >&2
    exit 1
  else
    run "format the $2 disk" mkfs.ext4 -q -m 0 -L "$2" "$dev"
    if [ "$MODE" = apply ]; then udevadm settle; fi
  fi
}
disk scsi1 plex-media
disk scsi2 incomplete
for u in mnt-plex.mount 'mnt-plex\x2dmedia.mount' 'srv-incomplete\x2ddownloads.mount'; do
  systemctl is-enabled -q "$u" 2>/dev/null || run "enable $u" systemctl enable "$u"
done
[ -d /srv/appdata ] || run "create /srv/appdata" install -d -m 755 /srv/appdata
# Folders that aren't copied from homelab-01. Docker would create them as root,
# and the apps run as 996:988.
for d in /srv/incomplete-downloads /srv/appdata/plex-transcode /srv/appdata/qbit-manage; do
  [ "$(stat -c %u:%g "$d" 2>/dev/null)" = 996:988 ] ||
    run "create $d, owned by the apps" install -d -m 755 -o 996 -g 988 "$d"
done

# --- Doco-CD -------------------------------------------------------------------
# Networks shared between stacks. media's range is fixed because Sonarr, Radarr
# and Prowlarr trust its gateway as their HTTPS proxy (compose/arr).
docker network inspect media >/dev/null 2>&1 ||
  run "create the media network" docker network create --subnet 172.30.0.0/24 --gateway 172.30.0.1 media
docker network inspect tunnel >/dev/null 2>&1 ||
  run "create the tunnel network" docker network create tunnel
# Started only if it isn't there: after that, Doco-CD updates itself from main,
# and starting it from here could put an older version back.
TOKEN=/opt/doco-cd/op_token
if [ -e "$TOKEN" ] && [ "$(stat -c %a "$TOKEN")" != 600 ]; then
  run "make $TOKEN readable by root only" chmod 600 "$TOKEN"
fi
if [ -z "$(docker ps -aq --filter label=com.docker.compose.project=doco-cd)" ]; then
  if [ -s "$TOKEN" ]; then
    run "start Doco-CD" docker compose -f /opt/doco-cd/compose.yaml up -d
  else
    echo "note: Doco-CD isn't running, because $TOKEN doesn't exist yet (see docker-01/README.md)"
  fi
fi

if [ ${#changed[@]} -eq 0 ]; then
  echo "docker-01 matches the repo."
elif [ "$MODE" = check ]; then
  echo "${#changed[@]} change(s) pending. Run again with --apply to make them."
else
  echo "Applied ${#changed[@]} change(s)."
  if [ ! -e "/lib/modules/$(uname -r)" ] || [[ $(uname -r) == *cloud* ]]; then echo "Reboot docker-01 to use the new kernel."; fi
fi
