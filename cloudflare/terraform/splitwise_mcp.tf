# splitwise-mcp: a Splitwise connector for Claude. It reads, and records payments.
# Code: ../workers/splitwise-mcp. Setup: ../README.md.

locals {
  access_team_domain = "https://kitzy.cloudflareaccess.com"

  # On workers.dev, not kitzy.net: a custom domain makes a DNS record that isn't
  # in dns/dns_zones/, which dns-cleanup.yaml would try to delete every night.
  splitwise_mcp_name = "splitwise-mcp"
  splitwise_mcp_host = "${local.splitwise_mcp_name}.kitzy.workers.dev"

  # Built by CI before plan and apply (npm run build). Not committed.
  splitwise_mcp_bundle = "${path.module}/../workers/splitwise-mcp/dist/index.js"
}

# By hostname, not by Worker ID: the Worker needs this application's audience
# tag, so pointing back at the Worker here would be a dependency cycle.
resource "cloudflare_zero_trust_access_application" "splitwise_mcp" {
  account_id           = var.cloudflare_account_id
  name                 = local.splitwise_mcp_name
  type                 = "self_hosted"
  session_duration     = "24h"
  app_launcher_visible = false

  destinations = [{
    type = "public"
    uri  = local.splitwise_mcp_host
  }]

  # Access is the OAuth server that Claude signs in through.
  oauth_configuration = {
    enabled = true
    dynamic_client_registration = {
      enabled                = true
      allow_any_on_localhost = false
      allow_any_on_loopback  = false
      # Claude's callback, and the one Anthropic says it may move to.
      allowed_uris = [
        "https://claude.ai/api/mcp/auth_callback",
        "https://claude.com/api/mcp/auth_callback",
      ]
    }
    grant = {
      access_token_lifetime = "15m"
      # How often Claude has to sign in again.
      session_duration = "720h"
    }
  }

  policies = [{
    name       = "Owner only"
    decision   = "allow"
    precedence = 1
    include    = [{ email = { email = var.splitwise_allowed_email } }]
  }]
}

resource "cloudflare_workers_script" "splitwise_mcp" {
  account_id          = var.cloudflare_account_id
  script_name         = local.splitwise_mcp_name
  main_module         = "index.js"
  content_file        = local.splitwise_mcp_bundle
  content_sha256      = filesha256(local.splitwise_mcp_bundle)
  compatibility_date  = "2026-12-01"
  compatibility_flags = ["nodejs_compat"]

  # The Worker checks Access's signed token itself, using the first three. If
  # any is empty, or Access is ever switched off, it refuses every request.
  bindings = [
    { type = "plain_text", name = "TEAM_DOMAIN", text = local.access_team_domain },
    { type = "plain_text", name = "POLICY_AUD", text = cloudflare_zero_trust_access_application.splitwise_mcp.aud },
    { type = "secret_text", name = "ALLOWED_EMAIL", text = var.splitwise_allowed_email },
    { type = "secret_text", name = "SPLITWISE_API_KEY", text = var.splitwise_api_key },
  ]
}

resource "cloudflare_workers_script_subdomain" "splitwise_mcp" {
  account_id       = var.cloudflare_account_id
  script_name      = cloudflare_workers_script.splitwise_mcp.script_name
  enabled          = true
  previews_enabled = false # preview hostnames would sit outside the Access application
}

output "splitwise_mcp_url" {
  description = "Add this as a custom connector in Claude."
  value       = "https://${local.splitwise_mcp_host}/mcp"
}
