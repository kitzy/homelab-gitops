#!/usr/bin/env bash
# Deploy homeassistant/config (as committed at HEAD) to the Pi over SSH.
#
# Run by the deploy job in .github/workflows/homeassistant-validate.yaml. Also
# works from a laptop on the tailnet with SSH access to the add-on.
#
# Environment:
#   BASE        Commit the Pi is expected to match before this deploy. The files
#               it tracked are compared with the Pi first; if any differ (for
#               example an automation edited in the UI and not pulled into the
#               repo), the deploy stops instead of overwriting them. Empty skips
#               the check.
#   FORCE       1 deploys even when nothing under homeassistant/config changed
#               between BASE and HEAD.
#   RESTART     auto (default): restart Home Assistant when configuration.yaml
#               changed, otherwise reload YAML. always | never.
#   HA_TOKEN    Long-lived access token, used to call homeassistant.reload_all.
#               Required unless Home Assistant is restarted instead.
#   HA_SSH      SSH destination (default root@homeassistant).
#   HA_API_URL  Home Assistant as seen from inside the add-on (default
#               http://homeassistant, which serves on port 80 on this install).
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"

CONFIG_DIR=homeassistant/config
REMOTE_DIR=/homeassistant
REMOTE=${HA_SSH:-root@homeassistant}
API_URL=${HA_API_URL:-http://homeassistant}
BASE=${BASE:-}
FORCE=${FORCE:-0}
RESTART=${RESTART:-auto}

rssh() { ssh -o BatchMode=yes "$REMOTE" "$@"; }
log() { printf '==> %s\n' "$*"; }

tracked() { git ls-tree -r --name-only "$1" -- "$CONFIG_DIR" | sed "s#^$CONFIG_DIR/##"; }

head_files=$(tracked HEAD)
base_files=""
if [[ -n "$BASE" ]]; then
  base_files=$(tracked "$BASE")
  if [[ "$FORCE" != 1 ]] && git diff --quiet "$BASE" HEAD -- "$CONFIG_DIR"; then
    log "Nothing under $CONFIG_DIR changed since ${BASE:0:7}; nothing to deploy."
    exit 0
  fi
fi

# 1. Drift check: the Pi must still match BASE, or we'd overwrite unpulled edits.
if [[ -n "$BASE" ]]; then
  log "Checking the Pi still matches ${BASE:0:7}"
  expected=$(while IFS= read -r f; do
    printf '%s  %s\n' "$(git show "$BASE:$CONFIG_DIR/$f" | sha256sum | cut -d' ' -f1)" "$f"
  done <<<"$base_files" | sort)
  actual=$(rssh "cd $REMOTE_DIR && while IFS= read -r f; do
      if [ -f \"\$f\" ]; then sha256sum \"\$f\"; else echo \"missing  \$f\"; fi
    done" <<<"$base_files" | sort)
  if ! drift=$(diff <(echo "$expected") <(echo "$actual")); then
    echo "The Pi's config differs from ${BASE:0:7}. Files changed on the Pi:" >&2
    echo "$drift" | sed -n 's/^> [^ ]*  /  /p' | sort -u >&2
    echo "Pull them into the repo first (see homeassistant/README.md), or run the" >&2
    echo "workflow by hand with the drift check off to overwrite them." >&2
    exit 1
  fi
fi

# 2. Back up what's there now, so a failed check can be rolled back.
log "Backing up the current config on the Pi"
all_files=$(printf '%s\n%s\n' "$head_files" "$base_files" | sed '/^$/d' | sort -u)
rssh "cd $REMOTE_DIR && rm -f /tmp/ha-deploy-backup.tar && while IFS= read -r f; do
    [ -f \"\$f\" ] && echo \"\$f\"
  done | tar cf /tmp/ha-deploy-backup.tar -T -" <<<"$all_files"

# 3. Copy HEAD's config, and remove files deleted since BASE.
log "Copying $CONFIG_DIR at $(git rev-parse --short HEAD)"
git archive --format=tar "HEAD:$CONFIG_DIR" | rssh "tar xf - -C $REMOTE_DIR"
if [[ -n "$BASE" ]]; then
  removed=$(comm -23 <(echo "$base_files" | sort) <(echo "$head_files" | sort) | sed '/^$/d')
  if [[ -n "$removed" ]]; then
    log "Removing: $(echo "$removed" | tr '\n' ' ')"
    rssh "cd $REMOTE_DIR && while IFS= read -r f; do rm -f \"\$f\"; done" <<<"$removed"
  fi
fi

# 4. Check the config on the Pi; roll back if it fails.
log "Running ha core check"
if ! rssh 'ha core check'; then
  echo "Config check failed on the Pi; restoring the previous config." >&2
  rssh "tar xf /tmp/ha-deploy-backup.tar -C $REMOTE_DIR"
  exit 1
fi

# 5. Apply: restart for configuration.yaml changes, otherwise reload YAML.
if [[ "$RESTART" == auto ]]; then
  if [[ -z "$BASE" ]] || ! git diff --quiet "$BASE" HEAD -- "$CONFIG_DIR/configuration.yaml"; then
    RESTART=always
  else
    RESTART=never
  fi
fi
if [[ "$RESTART" == always ]]; then
  log "Restarting Home Assistant"
  rssh 'ha core restart'
else
  : "${HA_TOKEN:?HA_TOKEN is needed to reload without a restart}"
  log "Reloading YAML (homeassistant.reload_all, frontend.reload_themes)"
  # reload_all covers each integration's "reload" service; themes have their
  # own, frontend.reload_themes, so call it too for changes under themes/.
  printf '%s\n' "$HA_TOKEN" | rssh "read -r t && for s in homeassistant/reload_all frontend/reload_themes; do
    curl -fsS -m 60 -o /dev/null -X POST -H \"Authorization: Bearer \$t\" $API_URL/api/services/\$s || exit 1
  done"
fi
log "Deployed $(git rev-parse --short HEAD)"
