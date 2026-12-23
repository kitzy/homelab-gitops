# Tailscale Services: names in the tailnet that aren't tied to one machine, so an
# app keeps its address, https://<name>.<tailnet>.ts.net, when it moves.
#
# Which app is behind each one is set in etc/tailscale/services, under
# docker-01/host/files or docker-02/host/files. Who may reach them, and which
# machines may host them, is in policy.hujson.
resource "tailscale_service" "docker_01" {
  for_each = {
    qbittorrent = "qBittorrent"
    sonarr      = "Sonarr"
    radarr      = "Radarr"
    prowlarr    = "Prowlarr"
    bazarr      = "Bazarr"
    tautulli    = "Tautulli"
  }

  name    = "svc:${each.key}"
  comment = "${each.value} on docker-01"
  ports   = ["tcp:443"]
}

resource "tailscale_service" "docker_02" {
  for_each = {
    n8n       = "n8n"
    paperless = "Paperless"
  }

  name    = "svc:${each.key}"
  comment = "${each.value} on docker-02"
  ports   = ["tcp:443"]
}
