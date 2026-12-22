# docker-01

The VM on [pve1](../proxmox/) that runs the homelab's containers. The VM itself is defined in [`proxmox/terraform/docker-01.tf`](../proxmox/terraform/docker-01.tf).

| Path | What it manages | How it's applied |
|------|-----------------|------------------|
| [`host/`](host/) | Kernel, packages, NAS mount, disks | `host/apply.sh`, from a laptop |

```sh
docker-01/host/apply.sh           # show what would change
docker-01/host/apply.sh --apply   # change it
```

## Storage

| Path | What | Backed up |
|------|------|-----------|
| `/srv/appdata/<app>` | Each app's settings and database, on the main disk | Nightly, with the VM |
| `/mnt/plex-media` | Plex's `Media` folder (preview thumbnails), on the second disk | No, Plex can regenerate it |
| `/mnt/plex` | Media and downloads, on the NAS over NFS | By the NAS |
| `/srv/incomplete-downloads` | Unfinished torrents, on the main disk | Nightly, with the VM |

Docker starts only once both mounts are up. Otherwise the apps would see an empty library and could act on it.

App files are owned by UID 996 and GID 988, which match the media on the NAS.
