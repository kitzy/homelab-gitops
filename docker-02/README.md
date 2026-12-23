# docker-02

A second Docker VM on [pve1](../proxmox/), for apps that hold private data or control other machines: n8n, Paperless and Fleet. None of them is set up yet. The VM itself is defined in [`proxmox/terraform/docker-02.tf`](../proxmox/terraform/docker-02.tf).

It works like [docker-01](../docker-01/README.md), which explains Doco-CD, updates and adding an app. These are the differences:

| | docker-01 | docker-02 |
|---|-----------|-----------|
| Stacks are listed in | `.doco-cd.yml` | [`.doco-cd.docker-02.yml`](../.doco-cd.docker-02.yml) |
| 1Password vault it can read | `Homelab` | `docker-02` |
| Tailscale tag | `tag:docker` | `tag:docker-02` |
| Needs the NAS to start | Yes | No |

The two are kept apart because docker-01 runs torrents and has apps open to the internet. A break-in there shouldn't reach docker-02's secrets or take over its apps' names. So don't put docker-02's secrets in the `Homelab` vault, and publish ports on `127.0.0.1` only.

App data lives in `/srv/appdata/<app>`, on the VM's only disk, and is backed up nightly with the VM. Databases should also get their own dumps.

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
