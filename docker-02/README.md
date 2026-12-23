# docker-02

A second Docker VM on [pve1](../proxmox/), for apps that hold private data or control other machines: n8n and Paperless, and later Fleet. The VM itself is defined in [`proxmox/terraform/docker-02.tf`](../proxmox/terraform/docker-02.tf).

It works like [docker-01](../docker-01/README.md), which explains Doco-CD, updates and adding an app. These are the differences:

| | docker-01 | docker-02 |
|---|-----------|-----------|
| Stacks are listed in | `.doco-cd.yml` | [`.doco-cd.docker-02.yml`](../.doco-cd.docker-02.yml) |
| 1Password vault it can read | `Homelab` | `docker-02` |
| Tailscale tag | `tag:docker` | `tag:docker-02` |
| Needs the NAS to start | Yes | No |

The two are kept apart because docker-01 runs torrents and has apps open to the internet. A break-in there shouldn't reach docker-02's secrets or take over its apps' names. So don't put docker-02's secrets in the `Homelab` vault, and publish ports on `127.0.0.1` only.

App data lives in `/srv/appdata/<app>`, on the VM's only disk, and is backed up nightly with the VM. Databases should also get their own dumps.

## Apps

| Stack | Apps | Reached at |
|-------|------|------------|
| [`n8n`](../compose/n8n/) | n8n, and a separate container that runs the code in its workflows | `https://n8n.<tailnet>.ts.net`, and `https://hooks.kitzy.net` for webhooks and forms |
| [`paperless`](../compose/paperless/) | Paperless-ngx, its database and queue, and the converters for office documents and emails | `https://paperless.<tailnet>.ts.net` |
| [`paperless-backup`](../compose/paperless-backup/) | Paperless's nightly off-site backup | Nothing |
| [`edge`](../compose/edge/) | cloudflared | Nothing: it only connects out |
| [`doco-cd`](host/files/opt/doco-cd/) | Doco-CD | Nothing |

n8n's editor is on the tailnet only. `hooks.kitzy.net` is open to the internet, but the tunnel passes only paths under `/webhook/`, `/form/` and their `-test` and `-waiting` versions, and answers 404 to the rest. Anyone who knows a webhook's address can call it, so set **Authentication** on each Webhook node, or check the sender's signature.

To add documents to Paperless, use its web page, a phone app with the same address, or an email account set up under **Mail**. Anything put in `/srv/appdata/paperless/consume` on the VM is imported too, and then deleted.

## Off-site backup

Every night at 01:00, `paperless-backup` dumps the database and sends it, with all the documents, to the R2 bucket `kitzy-docker-02-backups`. restic encrypts everything first. It keeps 7 daily, 4 weekly and 12 monthly copies, and checks the repository on Sundays. Healthchecks.io emails if a night fails or is missed. This is on top of the VM's own nightly backup to the NAS.

n8n is only in the VM's backup, not in this one.

```sh
docker logs --tail 50 paperless-backup              # the last run
docker exec paperless-backup sh /backup.sh now      # back up now
docker exec paperless-backup restic snapshots       # what there is
```

To restore, on the VM as root, with Paperless on the version it had at the time or a newer one:

```sh
docker stop paperless
docker exec paperless-backup restic restore latest --host docker-02 --target /work/restore
mkdir /srv/appdata/paperless-old && mv /srv/appdata/paperless/media /srv/appdata/paperless/data /srv/appdata/paperless-old/
cp -a /srv/appdata/paperless-backup/restore/paperless/. /srv/appdata/paperless/
docker exec paperless-backup pg_restore --clean --if-exists --exit-on-error --dbname paperless /work/restore/work/paperless.dump
docker start paperless
docker exec paperless python3 manage.py document_sanity_checker
```

Then delete `/srv/appdata/paperless-backup/restore`, and `paperless-old` once you're happy. On a rebuilt VM, start the stacks first, so that there is an empty Paperless to restore into.

## Secrets

All in the `docker-02` vault:

| Item | Field | Used by |
|------|-------|---------|
| `n8n` | `encryption_key` | n8n, to encrypt the logins it stores. **Never change it**, or n8n can't read them |
| | `runners_auth_token` | n8n and its runner |
| | `url` | The editor's address. Not a secret, but this repo is public and it holds the tailnet's name |
| `Paperless` | `secret_key`, `db_password` | Paperless and its database. The database keeps the password it was created with, so changing it here isn't enough |
| | `url` | Paperless's address, for the same reason as n8n's |
| `Backups docker-02` | `restic_password` | The off-site backup. **Without it the backups can't be read** |
| | `repository`, `access_key_id`, `secret_access_key` | The R2 bucket, and a key for that bucket only |
| | `healthchecks_url` | The Healthchecks.io ping address |
| `Cloudflare Tunnel docker-02` | `token` | cloudflared. Cloudflare's dashboard shows it under Networking → Tunnels |
| `Doco-CD docker-02` | `token` | The service account's own token, kept here for rebuilding. Copied to the VM by hand |

## First install, or rebuilding

1. Run `proxmox/host/apply.sh --apply`, then create the VM ([`proxmox/`](../proxmox/)). Its first boot takes a few minutes and may include a restart.
2. Run `docker-02/host/apply.sh --apply`. Until Tailscale is up, put `DOCKER02_SSH=kitzy@10.113.20.14` in front.
3. Join the tailnet. It needs you to sign in:

   ```sh
   ssh -t kitzy@10.113.20.14 sudo tailscale up --hostname=docker-02 --advertise-tags=tag:docker-02
   ```

4. In 1Password, create a vault called `docker-02` and a service account that can only **read** that vault. Save its token in the same vault, as `Doco-CD docker-02`, in a field called `token`.
5. Put the token on the VM, from a laptop:

   ```sh
   op read --no-newline 'op://docker-02/Doco-CD docker-02/token' | ssh kitzy@10.113.20.14 'sudo install -m 600 /dev/stdin /opt/doco-cd/op_token'
   ```

6. Restore `/srv/appdata` from a backup if this is a rebuild. Do it before the next step, or the apps start empty.
7. Run `docker-02/host/apply.sh --apply` again. It starts Doco-CD.
