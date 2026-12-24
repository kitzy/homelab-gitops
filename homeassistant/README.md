# homeassistant

Home Assistant's YAML configuration. Home Assistant runs as HAOS on a Raspberry
Pi, reachable on the tailnet as `homeassistant` (`tag:homeassistant`, see
[`tailscale/`](../tailscale/)).

## Layout

| Path | What it is |
|------|------------|
| [`config/`](config/) | Mirrors `/config` on the Pi: `configuration.yaml`, `automations.yaml`, `scripts.yaml`, `scenes.yaml`, `blueprints/`, `dashboards/`, `themes/`, `packages/` |
| [`ci/secrets.yaml`](ci/secrets.yaml) | Placeholder secrets for the CI config check |
| [`ci/deploy.sh`](ci/deploy.sh) | Copies `config/` to the Pi over SSH, checks it there, and reloads or restarts Home Assistant |
| [`ci/known_hosts`](ci/known_hosts) | The SSH add-on's pinned host key, for the CI deploy |
| [`.gitignore`](.gitignore) | Keeps secrets, `.storage/`, the database and logs out of git |

The first commit captured the live config as it was on 28 November 2026 (Home
Assistant 2026.11.3), a fresh install with nothing custom yet. Only formatting
changed: a trailing newline on `automations.yaml` and no leading blank line in
`configuration.yaml`, to pass the repo's yamllint.

## What lives here and what doesn't

**In the repo:** YAML that Home Assistant reads from `/config`. That's
automations, scripts, scenes, blueprints, and any integrations or packages you
configure in YAML. Automations and scripts made in the UI editor are written to
`automations.yaml` and `scripts.yaml`, so you can keep using the UI and commit
the result.

**Not in the repo** (this repo is public):

- **`secrets.yaml`.** It stays on the Pi only. Refer to secret values with
  `!secret <key>`, and add the same key with a dummy value to
  [`ci/secrets.yaml`](ci/secrets.yaml) so the CI check passes. When there are
  real secrets, keep a copy in 1Password.
- **`.storage/`.** Integrations, devices, areas, users, UI dashboards, and
  settings that have moved from YAML to the UI. On this version that includes
  the `http` reverse-proxy settings Tailscale Serve needs (`use_x_forwarded_for`,
  `trusted_proxies: 127.0.0.1/32`). Manage these in the UI; HAOS backups cover
  them.
- The database, logs, and caches.

## UI or git?

Home Assistant mostly decides: what its UI writes to `.storage/` is managed in
the UI, and what it reads from YAML files belongs in git. In short, connect
things in the UI and describe what they do in git.

| Managed in the UI | Managed in git (`config/`) |
|-------------------|----------------------------|
| Integrations added under **Settings → Devices & services**, and their credentials (most integrations, for example Electricity Maps) | Automations, scripts and scenes (build them in the UI editor if you like, then pull them in) |
| Devices, entities and areas: names, icons, rooms | Blueprints |
| Users, people, zones, and core settings such as network, location and units | Integrations whose docs configure them in `configuration.yaml`: YAML template sensors, `command_line`, `rest`, `shell_command`, `utility_meter`, and so on |
| Dashboards in the default storage mode | Helpers declared in YAML (`input_boolean:`, `input_number:`, ...) |
| | YAML-mode dashboards in `config/dashboards/`, registered under `lovelace: dashboards:` in `configuration.yaml` (read-only in the UI) |
| Helpers created in the UI | Packages: related YAML grouped by feature, one file each in `config/packages/` |
| Add-ons and their options | |

To check a specific integration, open its page on home-assistant.io. If it only
says it can be added through the UI and shows no `configuration.yaml` example,
it's UI only. If it shows a YAML example, it can live here. When an integration
supports both, prefer YAML for settings you want reviewed and versioned, and the
UI for anything holding credentials or device pairing.

## House maintenance

[`config/packages/maintenance.yaml`](config/packages/maintenance.yaml) tracks
recurring jobs such as softener salt, septic pumping and furnace service. Its
header explains the schedules and how to add a task.

- **Maintenance dashboard:** tap a task to mark it done today, or tap its icon
  to type another date (`YYYY-MM-DD`). Clear the date to undo.
- **Wall dashboard:** a one-line banner when anything is due or overdue.
- **Saturday at 9 AM:** a notification listing what's overdue, due, or has never
  been recorded. Nothing is sent when there's nothing to list.

The task list is in git; the last-done dates are only on the Pi, so they're
covered by HAOS backups.

## How changes ship

| Step | What happens |
|------|--------------|
| PR touching `homeassistant/**` | [`homeassistant-validate.yaml`](../.github/workflows/homeassistant-validate.yaml) runs Home Assistant's `check_config` on `config/` with the placeholder secrets. It also fails on warnings and logged errors, such as an invalid automation, which `check_config` alone lets through. [`pr-validation.yaml`](../.github/workflows/pr-validation.yaml) runs yamllint as for every YAML file. |
| Merge to `main` | The check runs again, then the deploy job joins the tailnet as an ephemeral `tag:ci` node and runs [`ci/deploy.sh`](ci/deploy.sh) against the Pi. |

What a deploy does, in order:

1. **Skips** if nothing under `config/` changed.
2. **Drift check.** The Pi's copies of the files must still match the commit
   before the merge. If you edited something in the UI and didn't pull it into
   the repo, the deploy stops and lists the files instead of overwriting them.
3. **Backs up** the current files to `/tmp/ha-deploy-backup.tar` on the Pi.
4. **Copies** `config/` as committed, and deletes files removed from the repo.
5. **`ha core check`.** If it fails, the backup is restored and the job fails.
6. **Applies.** Restarts Home Assistant if `configuration.yaml` changed,
   otherwise calls `homeassistant.reload_all`, which reloads automations,
   scripts, scenes and other YAML without a restart.

To redeploy by hand, run the workflow from the Actions tab. It deploys even
without changes, and lets you force a restart or turn off the drift check to
overwrite changes made on the Pi.

### What the deploy needs

| What | Where |
|------|-------|
| Tailscale OAuth client allowed to mint `tag:ci` auth keys (scope: Auth Keys, write) | 1Password `GitHub` vault, item `Tailscale CI`, fields `OAUTH_CLIENT_ID` and `OAUTH_SECRET` |
| SSH key for CI, its public half in the SSH add-on's `authorized_keys` | 1Password `GitHub` vault, SSH Key item `Home Assistant deploy` |
| Home Assistant long-lived access token (admin user) for `reload_all` | Same item, custom field `ha_token` |
| `tag:ci → tag:homeassistant:22` | [`tailscale/policy.hujson`](../tailscale/policy.hujson) |

If the SSH add-on is reinstalled its host key changes: update
[`ci/known_hosts`](ci/known_hosts) with `ssh-keyscan -t ed25519 homeassistant`.

The CI check runs the Home Assistant version pinned in the workflow. Renovate
opens a PR when a new release is out; the Pi itself is updated from the Home
Assistant UI, so keep the two in step.

## Working with the Pi

SSH goes to the Terminal & SSH add-on, which listens on port 22. It needs your
public key in the add-on's `authorized_keys`, and the Tailscale add-on needs
`userspace_networking` turned off so tailnet connections reach the add-on.

Pull the live config into the repo, for example after editing in the UI:

```bash
ssh root@homeassistant 'cd /homeassistant && tar cf - configuration.yaml automations.yaml scripts.yaml scenes.yaml blueprints' | tar xf - -C homeassistant/config
```

To deploy from your own machine instead of CI, run the same script. It uses
your SSH access and checks drift against the commit you name:

```bash
BASE=origin/main RESTART=always homeassistant/ci/deploy.sh
```
