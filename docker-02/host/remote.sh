# Runs on docker-02 as root, sent there by apply.sh. Args: staging directory, check|apply.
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
# Tailscale's own repo. Docker's was added by cloud-init.
KEY=/usr/share/keyrings/tailscale-archive-keyring.gpg
if [ ! -s "$KEY" ]; then
  run "add Tailscale's package key" curl -fsSL -o "$KEY" https://pkgs.tailscale.com/stable/debian/trixie.noarmor.gpg
fi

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

if [ "$MODE" = apply ] && [ ${#changed[@]} -gt 0 ]; then
  systemctl daemon-reload
  apt-get update -qq
fi

# --- Packages ----------------------------------------------------------------
installed() { [[ "$(dpkg-query -W -f '${Status}' "$1" 2>/dev/null)" == *"ok installed" ]]; }
missing=()
for p in rsync tailscale; do
  installed "$p" || missing+=("$p")
done
if [ ${#missing[@]} -gt 0 ]; then
  run "install ${missing[*]}" apt-get install -y -qq "${missing[@]}"
fi

# --- Tailscale Services --------------------------------------------------------
# Serve each app in /etc/tailscale/services over HTTPS, and stop serving any that
# was removed from it. Uses the CLI rather than `tailscale serve set-config`,
# whose file can't put HTTPS in front of a plain HTTP app.
if ! tailscale status >/dev/null 2>&1; then
  echo "note: Tailscale isn't logged in, so its services weren't checked (see docker-02/README.md)"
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

# --- App data ------------------------------------------------------------------
[ -d /srv/appdata ] || run "create /srv/appdata" install -d -m 755 /srv/appdata
# app_dir PATH UID: a folder whose app can't create it with the right owner.
app_dir() {
  [ "$(stat -c %u:%g "/srv/appdata/$1" 2>/dev/null)" = "$2:$2" ] ||
    run "create /srv/appdata/$1 for UID $2" install -d -o "$2" -g "$2" -m 700 "/srv/appdata/$1"
}
app_dir n8n 1000
app_dir paperless 1000
app_dir paperless/data 1000
app_dir paperless/media 1000
app_dir paperless/consume 1000
app_dir paperless/db 999
app_dir paperless/broker 999
app_dir paperless-backup 1000
app_dir fleet 0
app_dir fleet/db 999
app_dir fleet/vulndb 100
app_dir fleet-backup 999

# --- Docker network --------------------------------------------------------------
# Shared by cloudflared (compose/edge) and the apps it serves.
docker network inspect tunnel >/dev/null 2>&1 ||
  run "create the tunnel network" docker network create tunnel

# --- Doco-CD -------------------------------------------------------------------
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
    echo "note: Doco-CD isn't running, because $TOKEN doesn't exist yet (see docker-02/README.md)"
  fi
fi

if [ ${#changed[@]} -eq 0 ]; then
  echo "docker-02 matches the repo."
elif [ "$MODE" = check ]; then
  echo "${#changed[@]} change(s) pending. Run again with --apply to make them."
else
  echo "Applied ${#changed[@]} change(s)."
fi
