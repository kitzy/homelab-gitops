# Tailscale Services: names in the tailnet that aren't tied to one machine, so an
# app keeps its address, https://<name>.<tailnet>.ts.net, when it moves.
#
# docker-01 serves them all. Which app is behind each one is set in
# docker-01/host/files/etc/tailscale/services. Who may reach them, and which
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
