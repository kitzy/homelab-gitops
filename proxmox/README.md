# Proxmox

`pve1` is a Minisforum MS-01 (i5-12600H, 96 GB RAM, two mirrored 4 TB NVMe drives) running a standalone Proxmox VE 9 on the Servers VLAN at `10.113.20.12`. It replaced the old two-node cluster in December 2026.

| Path | What it manages | How it's applied |
|------|-----------------|------------------|
| [`terraform/`](terraform/) | VMs and the images they start from | GitHub Actions: plan on the PR, apply on merge |
| [`host/`](host/) | pve1 itself: network, package repos, SSH, web certificate, snippets, CI's API user | `host/apply.sh`, from a laptop with root SSH |

The split is deliberate. This repo is public, so CI holds an API token that can manage VMs but can't change the host, its users or its permissions, and CI has no SSH access. Its tailnet tag, `tag:ci-proxmox`, reaches port 8006 on pve1 and nothing else.

Not managed here: the installer's choices (disks, hostname), Proxmox updates, and the tailnet and Fleet enrollment, which need secrets.

## VMs

| VM | ID | Address | Purpose |
|----|----|---------|---------|
| `docker-01` | 113 | `10.113.20.13` | Docker Compose host |

`docker-01` installs its own Debian and Docker updates every day and reboots at 04:00 when one needs it. Its first-boot setup is [`docker-01-user-data.yaml`](host/files/var/lib/vz/snippets/docker-01-user-data.yaml), which cloud-init reads once. Changing it does nothing to a running VM.

The VM has `prevent_destroy`, so a plan that would delete or replace it fails.

## Network

`pve1` and its VMs share one bridge, `vmbr0`, on an active-backup bond. Everything, including traffic to the NAS, uses the 10Gb SFP+ port (`nic3`). If that link drops, a 2.5Gb port takes over, and traffic moves back when it returns.

| Port | Role |
|------|------|
| `nic3` | 10Gb SFP+, primary |
| `nic0` | 2.5Gb, backup |
| `nic1` | 2.5Gb, backup, no cable. The only port that supports Intel vPro (AMT) |
| `nic2` | 10Gb SFP+, unused |

All switch ports need the Servers VLAN untagged.

`apply.sh` installs `/etc/network/interfaces` but doesn't load it, since a mistake would cut off the SSH session making the change. Load it with `ifreload -a` on pve1, with a console or a timed undo ready.

## Changing host settings

Edit [`host/files/`](host/files/), which mirrors paths on pve1, or [`host/remote.sh`](host/remote.sh). Then:

```sh
proxmox/host/apply.sh           # show what would change
proxmox/host/apply.sh --apply   # change it
```

Apply a new or edited snippet before merging the VM that uses it.

## First-time CI setup

1. Merge and apply the `tag:ci-proxmox` policy, and run `host/apply.sh --apply`, which creates `tofu@pve`.
2. In the Tailscale admin console, create an OAuth client with the **auth keys** write scope and the tag `tag:ci-proxmox`. Save it in the 1Password `GitHub` vault as `Tailscale CI Proxmox` (`OAUTH_CLIENT_ID`, `OAUTH_SECRET`).
3. On pve1, run `pveum user token add tofu@pve github --privsep 0`. The token inherits the user's limited role. Save it as `Proxmox CI`: `api_token` is `tofu@pve!github=<value>`, and `endpoint` is `https://pve1.<tailnet>.ts.net:8006/`.

## Rebuilding pve1

1. Install Proxmox VE with a ZFS RAID1 mirror, hostname `pve1.kitzy.net`, address `10.113.20.12/24`.
2. Add an SSH key (`ssh-copy-id root@10.113.20.12`).
3. Install Tailscale from its package repo, then `tailscale up --hostname=pve1 --advertise-tags=tag:server --accept-dns=false`. If its Tailscale IP changed, update the `pve1` host in [`tailscale/policy.hujson`](../tailscale/policy.hujson).
4. Run `PVE_SSH=root@10.113.20.12 proxmox/host/apply.sh --apply`, then `apt full-upgrade` and reboot, which also loads the network config.
5. Enroll it in Fleet with a `fleetctl package --type=deb` build.
6. Make a new API token (above), then restore the VMs from backup. (Backups are not set up yet.)
