# Creates each tunnel in cloudflare_tunnels.yml that has no tunnel_id. Its routes
# come from the TUNNEL records in dns_zones/ (see main.tf).
#
# Requires API token with "Account > Cloudflare Tunnel: Edit" permission.
resource "cloudflare_zero_trust_tunnel_cloudflared" "this" {
  for_each = { for name, t in local.global_tunnels : name => t if !can(t.tunnel_id) }

  account_id = var.CLOUDFLARE_ACCOUNT_ID
  name       = each.key
  config_src = "cloudflare"

  # A replacement would have a new token, and cut off everything behind it.
  lifecycle {
    prevent_destroy = true
  }
}
