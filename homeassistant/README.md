# homeassistant

Home Assistant's YAML configuration. Home Assistant runs as HAOS on a Raspberry
Pi, reachable on the tailnet as `homeassistant` (`tag:homeassistant`, see
[`tailscale/`](../tailscale/)).

## Layout

| Path | What it is |
|------|------------|
| [`config/`](config/) | Mirrors `/config` on the Pi: `configuration.yaml`, `automations.yaml`, `scripts.yaml`, `scenes.yaml`, `blueprints/` |
| [`ci/secrets.yaml`](ci/secrets.yaml) | Placeholder secrets for the CI config check |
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

## How changes ship

| Step | What happens |
|------|--------------|
| PR touching `homeassistant/**` | [`homeassistant-validate.yaml`](../.github/workflows/homeassistant-validate.yaml) runs Home Assistant's `check_config` on `config/` with the placeholder secrets. [`pr-validation.yaml`](../.github/workflows/pr-validation.yaml) runs yamllint as for every YAML file. |
| Merge to `main` | The check runs again. **Nothing is deployed yet.** Copy changes to the Pi by hand (below) until deployment is automated. |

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

Push the repo's config to the Pi, check it there, and reload:

```bash
tar cf - -C homeassistant/config . | ssh root@homeassistant 'tar xf - -C /homeassistant && ha core check && ha core restart'
```

`ha core check` stops the restart if the config is invalid. Many changes
(automations, scripts, scenes) only need a reload from **Developer tools →
YAML**, not a restart.
