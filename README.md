# homelab-gitops

Monorepo for managing the entire homelab as code.

## Overview

This repository is the single source of truth for the homelab. Each top-level directory owns one domain of the homelab and is managed declaratively and version-controlled:

| Directory | Domain | Status |
|-----------|--------|--------|
| [`do/`](do/) | Fleet and its backups on DigitalOcean App Platform with managed MySQL, plus Cloudflare R2, via Terraform on HCP | Active |
| [`google/`](google/) | Google Cloud project `kitzy-homelab` (Fleet's directory-sync service account, keyless CI) via Terraform on HCP, plus the Google Workspace settings that have no API | Active |
| [`tailscale/`](tailscale/) | Tailnet config (ACLs, DNS, keys) via Terraform on HCP | Active |
| [`dns/`](dns/) | Public DNS (Route53 + Cloudflare zones) via Terraform on HCP | Active |
| [`cloudflare/`](cloudflare/) | Cloudflare Workers and their Access applications (a Splitwise connector for Claude), via OpenTofu | Active |
| [`proxmox/`](proxmox/) | pve1, the Proxmox host: its VMs via OpenTofu, and its host settings via a script | Active |
| [`docker-01/`](docker-01/) | The Docker VM on pve1: its host setup, and how its apps are run | Active |
| [`docker-02/`](docker-02/) | A second Docker VM, for apps that hold private data or control other machines | In progress |
| [`compose/`](compose/) | The apps on docker-01 (Plex, Sonarr, qBittorrent and others) and docker-02 (n8n and Paperless, and soon Fleet), deployed by Doco-CD from [`.doco-cd.yml`](.doco-cd.yml) and [`.doco-cd.docker-02.yml`](.doco-cd.docker-02.yml) | Active |
| [`homeassistant/`](homeassistant/) | Home Assistant's YAML config (HAOS on a Raspberry Pi), checked in CI and deployed over the tailnet | Active |

History, all November 2026 and all still in the git history: the K3s cluster and Flux (`kubernetes/`) gave way to a Vultr VM running Docker Compose with Doco-CD (`compose/`, `vps/`), which gave way on 18 November to DigitalOcean App Platform (`do/`). Authentik (`authentik/`) was retired on 19 November: Fleet's SSO and IdP data come straight from Google Workspace (`google/`).

## How changes ship

| Change | What happens |
|--------|--------------|
| `do/terraform/**` or `do/backup/**` | Plan on the PR, apply on merge, which redeploys the affected App Platform apps; changes to `do/backup/` also force a rebuild of the backup worker ([`do-terraform.yaml`](.github/workflows/do-terraform.yaml)). |
| `google/terraform/**` | Plan on the PR, apply on merge ([`google-terraform.yaml`](.github/workflows/google-terraform.yaml)). CI signs in to Google keylessly through workload identity federation. |
| `tailscale/**` | Plan on the PR, apply on merge ([`tailscale-terraform.yaml`](.github/workflows/tailscale-terraform.yaml)). |
| `dns/**` | Validate and plan on the PR, apply on merge ([`dns-validate.yaml`](.github/workflows/dns-validate.yaml), [`dns-sync.yaml`](.github/workflows/dns-sync.yaml)). |
| `cloudflare/**` | Build, test, and plan on the PR, apply on merge ([`cloudflare-terraform.yaml`](.github/workflows/cloudflare-terraform.yaml)). |
| `proxmox/terraform/**` | Plan on the PR, apply on merge ([`proxmox-terraform.yaml`](.github/workflows/proxmox-terraform.yaml)). `proxmox/host/**` is applied by hand from a laptop. |
| `compose/**` and `.doco-cd.yml` | Compose files checked on the PR ([`docker-01-validate.yaml`](.github/workflows/docker-01-validate.yaml)); Doco-CD on docker-01 deploys within 3 minutes of the merge. `docker-01/host/**` is applied by hand from a laptop, except Doco-CD's own Compose file, which Doco-CD deploys. |
| `homeassistant/**` | Home Assistant's config check on the PR; on merge, the check again and then a deploy to the Pi over SSH through the tailnet ([`homeassistant-validate.yaml`](.github/workflows/homeassistant-validate.yaml)). |

Terraform state lives in HCP Terraform (organization `kitzy_net`, local execution mode). CI secrets come from the 1Password `GitHub` vault.

Image versions in `do/terraform/app.tf` and `do/backup/Dockerfile` are pinned. Renovate opens PRs for updates (see [`renovate.json`](renovate.json)). Fleet updates include release candidates. Major versions of the Terraform providers get PRs too; minor ones are picked up automatically, as no lock files are committed. docker-01's images are pinned too, and all but their major updates merge themselves after 3 days.

## Where to look

- **The apps, databases, updates, backups, and disaster recovery:** [`do/README.md`](do/README.md)
- **Fleet's SSO and directory sync through Google Workspace:** [`google/README.md`](google/README.md). Fleet's own configuration (policies, software, SSO settings) lives in [kitzy/fleet-gitops](https://github.com/kitzy/fleet-gitops).
- **Tailnet policy and setup:** [`tailscale/README.md`](tailscale/README.md)
- **DNS zones:** [`dns/README.md`](dns/README.md)
- **Cloudflare Workers, and setting up the Splitwise connector:** [`cloudflare/README.md`](cloudflare/README.md)
- **The Proxmox host, its VMs, and rebuilding it:** [`proxmox/README.md`](proxmox/README.md)
- **docker-01's apps, updates, secrets, and rebuilding:** [`docker-01/README.md`](docker-01/README.md)
- **docker-02, and what it keeps separate:** [`docker-02/README.md`](docker-02/README.md)
- **Home Assistant config and how to sync it with the Pi:** [`homeassistant/README.md`](homeassistant/README.md)

## Related documentation

- **Migration Project**: [Proxmox Infrastructure Migration Project](https://www.notion.so/27ef8d994cff8155b9c7e0776dd7c272)
- **Current Services**: [Docker Services (Current)](https://www.notion.so/ac72a6815fe745b4954b3b44bc80c9b4)
- **Service Dependencies**: [Service Dependencies](https://www.notion.so/4cead182b2ad45989fcc43303633afcf)
