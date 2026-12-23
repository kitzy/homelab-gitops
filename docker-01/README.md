# docker-01

The VM on [pve1](../proxmox/) that runs the homelab's containers. The VM itself is defined in [`proxmox/terraform/docker-01.tf`](../proxmox/terraform/docker-01.tf).

| Path | What it manages | How it's applied |
|------|-----------------|------------------|
| [`host/`](host/) | Kernel, packages, NAS mount, disks, Docker networks, Doco-CD's first start | `host/apply.sh`, from a laptop |
| [`../.doco-cd.yml`](../.doco-cd.yml) | Which stacks run, and their secrets | On merge, by Doco-CD |
| [`../compose/`](../compose/) | The apps, one folder per stack | On merge, by Doco-CD |

```sh
docker-01/host/apply.sh           # show what would change
docker-01/host/apply.sh --apply   # change it
```

## Tailscale

The VM joins the tailnet as `tag:docker`. This is done once, by hand, because it needs you to sign in:

```sh
ssh -t kitzy@docker-01 sudo tailscale up --advertise-tags=tag:docker
```

Then run `host/apply.sh --apply`. It serves each app listed in [`host/files/etc/tailscale/services`](host/files/etc/tailscale/services) as a [Tailscale Service](../tailscale/README.md#tailscale-services-on-docker-01), at `https://<name>.<tailnet>.ts.net`. A line removed from that file stops being served.

## Storage

| Path | What | Backed up |
|------|------|-----------|
| `/srv/appdata/<app>` | Each app's settings and database, on the main disk | Nightly, with the VM |
| `/mnt/plex-media` | Plex's `Media` folder (preview thumbnails), on the second disk | No, Plex can regenerate it |
| `/mnt/plex` | Media and downloads, on the NAS over NFS | By the NAS |
| `/srv/incomplete-downloads` | Unfinished torrents, on the third disk | No, they can be downloaded again |

Docker starts only once all three mounts are up. Otherwise the apps could see an empty library and act on it, or torrents could fill the main disk.

App files are owned by UID 996 and GID 988, which match the media on the NAS.

## Apps

[Doco-CD](https://doco.cd) runs on the VM, checks `main` every 3 minutes and deploys what changed. There is nothing to run after a merge.

| Stack | Apps | Reached at |
|-------|------|------------|
| [`plex`](../compose/plex/) | Plex | TCP 32400, the only port open on the LAN |
| [`tautulli`](../compose/tautulli/) | Tautulli | `127.0.0.1`, for Tailscale Serve |
| [`arr`](../compose/arr/) | Sonarr, Radarr, Prowlarr, Bazarr | `127.0.0.1`, for Tailscale Serve |
| | Seerr | The Cloudflare tunnel |
| | Unpackerr, FlareSolverr, qbit-manage, decluttarr | Other apps only |
| [`torrent`](../compose/torrent/) | qBittorrent inside gluetun's VPN, cross-seed | qBittorrent: `127.0.0.1`, for Tailscale Serve |
| [`edge`](../compose/edge/) | cloudflared | Nothing: it only connects out |
| [`doco-cd`](host/files/opt/doco-cd/) | Doco-CD | Nothing |

Two networks join the stacks. On `media`, apps reach each other by name, such as `http://sonarr:8989`. qBittorrent is `http://gluetun:8080`, because it has no network but the VPN's. `tunnel` holds only cloudflared and Seerr.

### Turning a stack on or off

Each stack has one line in [`.doco-cd.yml`](../.doco-cd.yml):

```yaml
profiles: []          # off
profiles: [enabled]   # on
```

Turning a stack off means Doco-CD stops deploying it, but **containers that are already running keep running**. After merging, remove them on the VM (their data stays in `/srv/appdata`):

```sh
docker compose -p torrent down
```

Never run a second copy of a stack on another machine at the same time. Two copies of qBittorrent would fight over the same files, and two VPN sessions would share one key.

### Day to day

```sh
docker ps                                   # what is running, and is it healthy
docker logs -f --tail 100 sonarr            # one app's log
docker logs --tail 50 doco-cd-doco-cd-1     # what Doco-CD did (the number goes up after it updates itself)
docker restart sonarr
```

An app that turns unhealthy is restarted, except Plex, which may only be busy migrating its database. A change made by hand on the VM lasts until the next deploy, so change this repo instead.

### Adding an app

1. Add it to a stack in `compose/`, or add a folder and an entry in `.doco-cd.yml`. Copy a neighbour: pinned tag, `profiles: [enabled]`, `restart`, `mem_limit`, healthcheck, `TZ`.
2. Use absolute host paths. If the app doesn't create its folder with the right owner, add it to the list in [`host/remote.sh`](host/remote.sh) and run `apply.sh`.
3. Join the `media` network, and publish no port unless Tailscale Serve needs it, then on `127.0.0.1` only. CI fails on anything else.
4. If the image is on ghcr.io or has more than 1,000 tags on Docker Hub, add a `# renovate:` line above it like the others and add the image to the `docker-compose` exclusion in [`renovate.json`](../renovate.json).

### Updates

[Renovate](../renovate.json) opens a PR for each new version.

| Update | What happens |
|--------|--------------|
| Patch, minor, or a rebuild of the same version | Merges itself overnight (1 to 7 am) once it is 3 days old. Doco-CD then deploys it |
| Major | Waits on the Dependency Dashboard issue. Tick it to get a PR, read the release notes, and merge |

To undo an update, revert its PR. Some apps can't read a database that a newer version has upgraded, so you may also need that app's folder from the VM's backup.

Doco-CD updates itself the same way. The new version has to become healthy before the old one stops.

### Secrets

Doco-CD reads secrets from 1Password when it deploys. Only the references are in this repo. All of them are in the `Homelab` vault:

| Item | Field | Used by |
|------|-------|---------|
| `Sonarr API` | `api_key` | Unpackerr, decluttarr |
| `Radarr` | `api_key` | Unpackerr, decluttarr |
| `qBittorrent` | `username`, `password` | qbit-manage, decluttarr |
| `ProtonVPN docker-01` | `wireguard_private_key` | gluetun |
| `Gluetun` | `api_key` | gluetun, and qBittorrent's port-sync mod |
| `Cloudflare Tunnel docker-01` | `token` | cloudflared |
| `Doco-CD docker-01` | `token` | The service account's own token, kept here for rebuilding. Copied to the VM by hand |

If one is missing, only the stack that needs it fails to deploy, even while it is off. Item and field names can't contain parentheses.

Doco-CD notices a changed value within about 20 minutes and recreates the apps that use it.

### First install, or rebuilding

1. Create the VM ([`proxmox/`](../proxmox/)) and run `docker-01/host/apply.sh --apply`. Reboot if it says so.
2. In 1Password, create a service account that can only **read** the `Homelab` vault, if there isn't one yet. Save its token as `Doco-CD docker-01`.
3. Put the token on the VM, from a laptop:

   ```sh
   op read --no-newline 'op://Homelab/Doco-CD docker-01/token' | ssh kitzy@docker-01 'sudo install -m 600 /dev/stdin /opt/doco-cd/op_token'
   ```

4. Restore `/srv/appdata` from a backup if this is a rebuild. Do it before the next step, or the apps start empty.
5. Run `docker-01/host/apply.sh --apply` again. It starts Doco-CD, which starts every stack that is on.

If the graphics chip isn't used for transcoding, compare `getent group render` on the VM with `RENDER_GID` in `.doco-cd.yml`.
