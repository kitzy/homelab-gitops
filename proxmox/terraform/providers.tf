# API only, over the tailnet. There is deliberately no ssh block: the few
# features that need root SSH to the host (such as uploading snippets) live in
# proxmox/host instead. Settings come from the environment, via 1Password in CI:
#   PROXMOX_VE_ENDPOINT    https://pve1.<tailnet>.ts.net:8006/
#   PROXMOX_VE_API_TOKEN   tofu@pve!github=...
provider "proxmox" {}
