# Tailscale (managed with OpenTofu)

This directory is an **OpenTofu root module** that manages the Tailscale tailnet as
code — currently the tailnet **policy file** (ACLs, grants, tags, SSH), with DNS,
auth keys, and device authorization planned (see [Roadmap](#roadmap)).

**State is encrypted and stored in the Cloudflare R2 bucket `kitzy-tofu-state`**
(key `tailscale/terraform.tfstate`), and **GitHub Actions** runs `plan` on PRs and
`apply` on merge. Secrets come from the 1Password `GitHub` vault.

> **Scope:** this manages tailnet-wide configuration.

## Files

| File | Purpose |
|------|---------|
| [`terraform.tf`](terraform.tf) | R2 `s3` backend, state encryption, provider versions |
| [`providers.tf`](providers.tf) | Tailscale provider (OAuth via env vars) |
| [`acl.tf`](acl.tf) | `tailscale_acl` resource — applies `policy.hujson` |
| [`services.tf`](services.tf) | `tailscale_service` — names for docker-01's apps |
| [`dns.tf`](dns.tf) | `tailscale_dns_preferences` — MagicDNS (the only DNS setting currently in use) |
| [`tailnet-settings.tf`](tailnet-settings.tf) | `tailscale_tailnet_settings` — tailnet-wide admin settings; locks ACL editing to GitOps |
| [`contacts.tf`](contacts.tf) | `tailscale_contacts` — account/support/security contact emails |
| [`imports.tf`](imports.tf) | One-off `import` blocks that rebuilt state when it moved off HCP (Dec 2026); delete once applied |
| [`variables.tf`](variables.tf) | Input variables (e.g. `contact_email`, sourced from 1Password — not committed) |
| [`policy.hujson`](policy.hujson) | The tailnet policy (HuJSON). Source of truth, applied verbatim. |

The workflow lives at [`.github/workflows/tailscale-terraform.yaml`](../.github/workflows/tailscale-terraform.yaml).

## How it works

```
  Edit tailscale/*.tf or policy.hujson
            │
   ┌────────┴─────────┐
   │   Pull request   │ ──►  GitHub Actions: fmt + validate + `tofu plan`
   │                  │       (state read from R2; nothing applied)
   └────────┬─────────┘
            │ merge to main
            ▼
   GitHub Actions: `tofu apply`  ──►  Tailscale API  ──►  live tailnet
                         │
                         └─ encrypted state in R2 (kitzy-tofu-state / tailscale/)
```

The runner encrypts state (AES-GCM, key derived from a passphrase) before writing it, so
the bucket only holds ciphertext, and locks it with a `.tflock` object written through
R2's conditional writes. Because `policy.hujson` was seeded **verbatim** from
the live tailnet, the first apply just brings the resource under management and pushes an
identical policy — a no-op against the tailnet.

## One-time setup

### 1. State bucket (shared by every OpenTofu root)

Created once by hand and deliberately managed by no state file:

1. `wrangler r2 bucket create kitzy-tofu-state`
2. Cloudflare dashboard → R2 → **Manage API tokens**: an **Object Read & Write** token
   scoped to `kitzy-tofu-state` only.
3. A passphrase for state encryption: `openssl rand -base64 32`.

Keep the passphrase safe: without it the state can't be decrypted, and the only way back
is re-importing every resource.

### 2. Create a Tailscale OAuth client

[OAuth clients](https://login.tailscale.com/admin/settings/oauth) → **Generate OAuth client**
with **write** scope for:

- `acl` — the policy file (required now)
- `dns` — DNS settings (for the planned DNS management)
- `services` — Tailscale Services (`services.tf`)

(Broader scopes — `auth_keys`, `devices` — get added when we add those resources; they
require a tag on the client.)

### 3. Add secrets to 1Password (vault `GitHub`)

The workflow reads these via the existing `OP_SERVICE_ACCOUNT_TOKEN` GitHub secret — no
new GitHub secrets needed:

| 1Password reference | Value |
|---------------------|-------|
| `op://GitHub/Tofu State/access_key_id` | R2 token access key ID (step 1) |
| `op://GitHub/Tofu State/secret_access_key` | R2 token secret access key |
| `op://GitHub/Tofu State/passphrase` | State encryption passphrase — passed as `TF_VAR_state_passphrase` |
| `op://GitHub/Cloudflare/account_id` | Cloudflare account ID, used to build the R2 endpoint |
| `op://GitHub/Tailscale ACL/OAUTH_CLIENT_ID` | Tailscale OAuth Client ID |
| `op://GitHub/Tailscale ACL/OAUTH_SECRET` | Tailscale OAuth Client Secret |
| `op://GitHub/Tailscale ACL/contact_email` | Tailnet contact email — passed to OpenTofu as `TF_VAR_contact_email` (kept out of the repo) |

Create the items/fields to match those references (item `Tofu State` with fields
`access_key_id` / `secret_access_key` / `passphrase`, item `Tailscale ACL` with fields `OAUTH_CLIENT_ID` / `OAUTH_SECRET`).

### Running OpenTofu locally

CI is the normal path, but to plan from a laptop (OpenTofu ≥ 1.10 and the 1Password CLI):

```sh
cd tailscale
tofu init \
  -backend-config="endpoints={s3=\"https://$(op read 'op://GitHub/Cloudflare/account_id').r2.cloudflarestorage.com\"}" \
  -backend-config="access_key=$(op read 'op://GitHub/Tofu State/access_key_id')" \
  -backend-config="secret_key=$(op read 'op://GitHub/Tofu State/secret_access_key')"
export TF_VAR_state_passphrase=$(op read 'op://GitHub/Tofu State/passphrase')
tofu plan
```

## Editing the policy or config

1. Edit [`policy.hujson`](policy.hujson) (or the `.tf` files) on a branch.
2. Open a PR — the **plan** job posts the `tofu plan` output as a PR comment
   (updated in place on each push). Review it.
3. Merge to `main` — the **apply** job pushes it live.

### Tags currently in use

| Tag | Owner | Used by |
|-----|-------|---------|
| `tag:server` | `autogroup:admin` | pve1, homelab-01, nova |
| `tag:docker` | `autogroup:admin` | docker-01. The only tag that may host the `svc:` apps |
| `tag:mgmt` | `autogroup:admin` | glkvm (out-of-band KVM) |
| `tag:router` | `autogroup:admin` | Subnet routers and exit nodes |
| `tag:homeassistant` | `autogroup:admin` | Home Assistant (HAOS): 443 via Tailscale Serve, 22 for the SSH add-on |
| `tag:ci` | `autogroup:admin` | Ephemeral GitHub Actions runners that deploy Home Assistant's config; SSH to `tag:homeassistant` only |
| `tag:ci-proxmox` | `autogroup:admin` | Ephemeral GitHub Actions runners that manage VMs; the Proxmox API (8006) on pve1 only |

The K3s tags (`tag:k8s`, `tag:k8s-operator`) were removed with the cluster in November 2026. `tag:ci` was removed with them and came back for the Home Assistant deploy.

### Services exposed with Tailscale Serve

homelab-01's media apps are reachable from your devices only, through Tailscale
Serve. The grant in [`policy.hujson`](policy.hujson) opens these ports on
homelab-01 alone (the `homelab-01` host alias), not on every `tag:server` box.

| App | URL | Serve mode |
|-----|-----|------------|
| qBittorrent | `https://homelab-01.<tailnet>.ts.net:8080` | `--https` |
| Sonarr | `https://homelab-01.<tailnet>.ts.net:8989` | `--https` |
| Bazarr | `https://homelab-01.<tailnet>.ts.net:6767` | `--https` |
| Radarr | `http://homelab-01:7878` | `--http` |
| Prowlarr | `http://homelab-01:9696` | `--http` |

Radarr and Prowlarr use `--http` because their form login redirects to an
`http://` URL, ignoring `X-Forwarded-Proto`, and an HTTPS Serve port rejects
that with a 400. Traffic is still encrypted by WireGuard.

**The Serve config is not in this repo.** It is per-node state in tailscaled on
homelab-01, so a rebuilt host loses it. The apps publish their ports on
`127.0.0.1` only (`kitzy/docker-arr-stack` and `kitzy/docker-torrent-stack`), and
Serve proxies to them. To recreate it on homelab-01:

```bash
for p in 8080 8989 6767; do sudo tailscale serve --bg --https=$p http://127.0.0.1:$p; done
for p in 7878 9696; do sudo tailscale serve --bg --http=$p http://127.0.0.1:$p; done
tailscale serve status
```

Adding an app means three changes: a `127.0.0.1` port in its stack repo, its
port in the homelab-01 grant, and a `tailscale serve` line above.

### Tailscale Services on docker-01

A Tailscale Service has its own name and address in the tailnet, separate from the machine that hosts it. If the app moves, its URL stays the same.

| App | URL |
|-----|-----|
| qBittorrent | `https://qbittorrent.<tailnet>.ts.net` |
| Sonarr | `https://sonarr.<tailnet>.ts.net` |
| Radarr | `https://radarr.<tailnet>.ts.net` |
| Prowlarr | `https://prowlarr.<tailnet>.ts.net` |
| Bazarr | `https://bazarr.<tailnet>.ts.net` |
| Tautulli | `https://tautulli.<tailnet>.ts.net` |

Three files describe each one:

| File | What it says |
|------|--------------|
| [`services.tf`](services.tf) | The service exists, on port 443 |
| [`policy.hujson`](policy.hujson) | Your devices may reach it, and only `tag:docker` may host it, with no approval by hand |
| [`../docker-01/host/files/etc/tailscale/services`](../docker-01/host/files/etc/tailscale/services) | The app's port on docker-01. Applied by `docker-01/host/apply.sh` |

docker-01 has its own tag rather than `tag:server`, because any machine with the approved tag can take over a service's name. pve1, homelab-01 and nova have no reason to. It also leaves out `tag:server`'s Proxmox port (8006).

Sonarr, Radarr and Prowlarr send their login to `http://` unless they trust the proxy in front of them. `compose/arr` sets that with `<APP>__SERVER__TRUSTEDNETWORKS`.

## Roadmap

Each surface is captured from the live tailnet first (same "verbatim, then manage"
discipline as the ACL), then added as its own resource/PR:

- [x] **Tailnet settings** (`tailscale_tailnet_settings`) — incl. locking ACL editing to GitOps
- [x] **Contacts** (`tailscale_contacts`)
- [x] **DNS — MagicDNS** (`tailscale_dns_preferences`) — managed in `dns.tf`
- [ ] **DNS — nameservers / search paths / split-DNS** — currently empty on the tailnet;
      add `tailscale_dns_nameservers` / `tailscale_dns_search_paths` /
      `tailscale_dns_split_nameservers` when a resolver or internal domains are configured
- [ ] **Device authorization / posture** as needed

## Safety notes

- `policy.hujson` matches the live tailnet, so the first apply is a no-op (verified
  byte-for-byte against the live policy via the API before enabling automation).
- `overwrite_existing_content = true` (in `acl.tf`) lets Terraform manage the policy
  without a prior `terraform import`; it is safe here precisely because the committed
  policy is identical to what's live.
- The OAuth client is least-privilege (only the scopes listed above).
- `apply` runs on merge — treat `main` as production and review the PR plan every time.
- **ACL editing is locked to GitOps** (`acls_externally_managed_on = true` in
  `tailnet-settings.tf`): the admin-console policy editor is read-only, so all ACL
  changes must go through this repo. If CI is ever broken and you need an emergency
  console hotfix, set that flag back to `false` first (via a PR, or temporarily in the
  console once unlocked).

## References

- [Tailscale Terraform provider](https://registry.terraform.io/providers/tailscale/tailscale/latest/docs)
- [`tailscale_acl` resource](https://registry.terraform.io/providers/tailscale/tailscale/latest/docs/resources/acl)
- [Tailnet policy file syntax](https://tailscale.com/kb/1337/policy-syntax)
- [`dns/`](../dns/) — the DNS root in this repo, which follows the same pattern
