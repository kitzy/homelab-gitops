terraform {
  # OpenTofu, not Terraform: the encryption block and use_lockfile below are
  # OpenTofu features (state locking via S3 conditional writes needs 1.10+).
  # CI pins the exact version in .github/workflows/dns-validate.yaml and
  # dns-sync.yaml.
  required_version = ">= 1.10"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "~> 5.29"
    }
  }

  # State lives in the Cloudflare R2 bucket kitzy-tofu-state, which was created
  # by hand and is managed by no state file. GitHub Actions is the only runner.
  # The R2 endpoint and access keys are not committed: CI passes them with
  # -backend-config from 1Password (op://GitHub/Tofu State). See
  # tailscale/README.md.
  #
  # This root also has AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY in its
  # environment, for Route 53. The backend must never use them: CI always
  # passes access_key and secret_key with -backend-config, which take
  # precedence over the AWS_* variables.
  backend "s3" {
    bucket = "kitzy-tofu-state"
    key    = "dns/terraform.tfstate"
    region = "auto"

    # Lock with a .tflock object written using If-None-Match, which R2 honours.
    use_lockfile = true

    # R2 is S3-compatible, not AWS: skip the AWS-only lookups and checks.
    use_path_style              = true
    skip_credentials_validation = true
    skip_region_validation      = true
    skip_requesting_account_id  = true
    skip_metadata_api_check     = true
    skip_s3_checksum            = true
  }

  # State is encrypted before it leaves the runner, so the bucket only ever
  # holds ciphertext. The passphrase comes from TF_VAR_state_passphrase
  # (op://GitHub/Tofu State/passphrase). Lose it and the state is unreadable:
  # the only way back is re-importing every resource.
  encryption {
    key_provider "pbkdf2" "state" {
      passphrase = var.state_passphrase
    }

    method "aes_gcm" "state" {
      keys = key_provider.pbkdf2.state
    }

    state {
      method   = method.aes_gcm.state
      enforced = true
    }

    plan {
      method   = method.aes_gcm.state
      enforced = true
    }
  }
}

provider "aws" {
  region = var.AWS_REGION
}

provider "cloudflare" {
  api_token = var.CLOUDFLARE_API_TOKEN
}

locals {
  zone_files = fileset("${path.module}/../dns_zones", "*.yml")
  zones = {
    for file in local.zone_files :
    yamldecode(file("${path.module}/../dns_zones/${file}")).zone_name =>
    yamldecode(file("${path.module}/../dns_zones/${file}"))
  }

  # Load global tunnel definitions
  tunnels_file = "${path.module}/../cloudflare_tunnels.yml"
  global_tunnels = try(
    yamldecode(file(local.tunnels_file)).tunnels,
    {}
  )

  # Helper function to get providers for a zone (supports both single and multi-provider formats)
  zone_providers = {
    for zname, z in local.zones :
    zname => (
      # Multi-provider format
      can(z.providers) ? z.providers :
      # Single provider format (with route53 default)
      [try(z.provider, "route53")]
    )
  }

  # Separate zones by provider (zones can appear in multiple provider maps).
  # Zones marked "registrar_only" are excluded from hosted zone/record
  # management here (their DNS is managed elsewhere); only their apex NS
  # records still drive the registrar nameserver update below.
  route53_zones = {
    for zname, z in local.zones :
    zname => z if contains(local.zone_providers[zname], "route53") && !try(z.registrar_only, false)
  }

  cloudflare_zones = {
    for zname, z in local.zones :
    zname => z if contains(local.zone_providers[zname], "cloudflare") && !try(z.registrar_only, false)
  }

  # Extract nameservers from NS records for registered domain management
  # If NS records are present for the apex, assume domain is registered via AWS
  # This works for all zones (Route53 or Cloudflare) to update registrar nameservers
  domain_nameservers = {
    for zname, z in local.zones : zname => distinct(flatten([
      for r in z.records :
      r.values if upper(r.type) == "NS" && r.name == zname
      ])) if length(flatten([
      for r in z.records :
      r.values if upper(r.type) == "NS" && r.name == zname
    ])) > 0
  }

  # Route53 records
  route53_records = flatten([
    for zname, z in local.route53_zones : [
      for r in z.records : {
        zone_name = zname
        name      = r.name
        type      = r.type
        ttl       = r.ttl
        values = upper(r.type) == "MX" && can(r.mx_records) ? [
          for mx in r.mx_records : "${mx.priority} ${mx.value}"
        ] : try(r.values, [])
        set_identifier = try(r.set_identifier, null)
        routing_policy = try(r.routing_policy, null)
      } if upper(r.type) != "NS" && upper(r.type) != "SOA" && upper(r.type) != "TUNNEL" # Exclude NS, SOA, and TUNNEL
    ]
  ])

  # Cloudflare records (only simple routing supported)
  cloudflare_records = flatten([
    for zname, z in local.cloudflare_zones : [
      for r in z.records : {
        zone_name = zname
        name      = r.name
        type      = r.type
        ttl       = r.ttl
        values = upper(r.type) == "MX" && can(r.mx_records) ? [
          for mx in r.mx_records : "${mx.priority} ${mx.value}"
        ] : try(r.values, [])
        proxied = try(r.proxied, false)                                                 # Default to DNS only (false) if not specified
      } if upper(r.type) != "NS" && upper(r.type) != "SOA" && upper(r.type) != "TUNNEL" # Exclude NS, SOA, and TUNNEL
    ]
  ])

  # Extract tunnel definitions - merge global tunnels with zone-specific tunnels
  # Zone-specific tunnels take precedence over global ones (if same name)
  tunnel_definitions = flatten([
    for zname, z in local.cloudflare_zones : [
      for tunnel_name, tunnel_config in merge(local.global_tunnels, try(z.tunnels, {})) : {
        zone_name   = zname
        tunnel_name = tunnel_name
        tunnel_id   = can(tunnel_config.tunnel_id) ? tunnel_config.tunnel_id : cloudflare_zero_trust_tunnel_cloudflared.this[tunnel_name].id
        ca_pool     = try(tunnel_config.ca_pool, null)
      }
    ]
  ])

  # Map tunnel names to their IDs for lookup (scoped by zone)
  tunnel_id_map = {
    for t in local.tunnel_definitions :
    "${t.zone_name}:${t.tunnel_name}" => t.tunnel_id
  }

  # Map tunnel names to their ca_pool for lookup (scoped by zone)
  tunnel_ca_pool_map = {
    for t in local.tunnel_definitions :
    "${t.zone_name}:${t.tunnel_name}" => t.ca_pool
  }

  # Extract tunnel records (TUNNEL type)
  tunnel_records = flatten([
    for zname, z in local.cloudflare_zones : [
      for r in z.records : {
        zone_name   = zname
        hostname    = r.name == zname ? zname : "${r.name}.${zname}"
        tunnel_name = r.tunnel.name
        # A tunnel defined in the zone file is a different one from a global namesake.
        config_key = can(z.tunnels[r.tunnel.name]) ? "${zname}:${r.tunnel.name}" : r.tunnel.name
        tunnel_id  = local.tunnel_id_map["${zname}:${r.tunnel.name}"]
        ca_pool    = local.tunnel_ca_pool_map["${zname}:${r.tunnel.name}"]
        service    = r.tunnel.service
        path       = try(r.tunnel.path, null)
      } if upper(r.type) == "TUNNEL"
    ]
  ])

  # Group tunnel records by tunnel to create single config per tunnel. Keyed by
  # name, because a tunnel created in the same apply has no ID yet.
  tunnel_config_map = {
    for key in distinct([for t in local.tunnel_records : t.config_key]) :
    key => {
      tunnel_id = [for t in local.tunnel_records : t.tunnel_id if t.config_key == key][0]
      ca_pool   = try([for t in local.tunnel_records : t.ca_pool if t.config_key == key][0], null)
      ingress_rules = [
        for t in local.tunnel_records :
        {
          hostname = t.hostname
          service  = t.service
          path     = t.path
          ca_pool  = t.ca_pool
        } if t.config_key == key
      ]
    }
  }

  # Create a map for CNAME records (one per hostname)
  tunnel_cname_map = {
    for t in local.tunnel_records :
    "${t.zone_name}_${t.hostname}" => t
  }
  route53_record_map = {
    for r in local.route53_records : "${r.zone_name}_${r.name}_${r.type}${r.set_identifier != null ? "_${r.set_identifier}" : ""}" => r
  }

  # Flatten Cloudflare records to handle multiple values
  cloudflare_record_map = {
    for r in flatten([
      for record in local.cloudflare_records : [
        for value_idx, value in record.values : {
          zone_name = record.zone_name
          name      = record.name
          type      = record.type
          ttl       = record.proxied ? 1 : record.ttl # Cloudflare requires TTL=1 for proxied records
          # A TXT string holds 255 characters at most. A longer value is split into several.
          content  = upper(record.type) == "MX" ? split(" ", value)[1] : (upper(record.type) == "TXT" ? "\"${join("\" \"", regexall(".{1,255}", value))}\"" : value)
          priority = upper(record.type) == "MX" ? tonumber(split(" ", value)[0]) : null
          proxied  = record.proxied
          key      = "${record.zone_name}_${record.name}_${record.type}_${value_idx}"
        }
      ]
    ]) : r.key => r
  }
}

# AWS Route53 Zones
resource "aws_route53_zone" "this" {
  for_each      = local.route53_zones
  name          = each.value.zone_name
  comment       = "Managed by Terraform"
  force_destroy = true
}

# AWS Route53 Domain Registrations - Update nameservers at registrar level
resource "aws_route53domains_registered_domain" "this" {
  for_each = local.domain_nameservers

  domain_name = each.key

  dynamic "name_server" {
    for_each = each.value
    content {
      name = name_server.value
    }
  }

  # Prevent automatic renewal changes and other registrar settings from being managed
  lifecycle {
    ignore_changes = [
      admin_contact,
      registrant_contact,
      tech_contact,
      billing_contact,
      auto_renew,
      transfer_lock,
      admin_privacy,
      registrant_privacy,
      tech_privacy,
      billing_privacy,
    ]
  }
}

resource "aws_route53_record" "this" {
  for_each = local.route53_record_map

  zone_id        = aws_route53_zone.this[each.value.zone_name].zone_id
  name           = each.value.name == each.value.zone_name ? each.value.name : "${each.value.name}.${each.value.zone_name}"
  type           = each.value.type
  ttl            = each.value.ttl
  records        = each.value.values
  set_identifier = each.value.set_identifier

  dynamic "weighted_routing_policy" {
    for_each = each.value.routing_policy != null && try(each.value.routing_policy.type, "") == "weighted" ? [each.value.routing_policy] : []
    content {
      weight = each.value.routing_policy.weight
    }
  }

  dynamic "latency_routing_policy" {
    for_each = each.value.routing_policy != null && try(each.value.routing_policy.type, "") == "latency" ? [each.value.routing_policy] : []
    content {
      region = each.value.routing_policy.region
    }
  }

  dynamic "geolocation_routing_policy" {
    for_each = each.value.routing_policy != null && try(each.value.routing_policy.type, "") == "geolocation" ? [each.value.routing_policy] : []
    content {
      continent   = try(each.value.routing_policy.continent, null)
      country     = try(each.value.routing_policy.country, null)
      subdivision = try(each.value.routing_policy.subdivision, null)
    }
  }

  dynamic "failover_routing_policy" {
    for_each = each.value.routing_policy != null && try(each.value.routing_policy.type, "") == "failover" ? [each.value.routing_policy] : []
    content {
      type = each.value.routing_policy.role
    }
  }

  multivalue_answer_routing_policy = each.value.routing_policy != null && try(each.value.routing_policy.type, "") == "multivalue" ? true : null
}

# Cloudflare Zone Resources
resource "cloudflare_zone" "this" {
  for_each = local.cloudflare_zones
  name     = each.value.zone_name
  account = {
    id = var.CLOUDFLARE_ACCOUNT_ID
  }
}

# Cloudflare Record Resources (simple routing only)
# Names are full hostnames: the v5 provider stores the FQDN the API returns.
resource "cloudflare_dns_record" "this" {
  for_each = local.cloudflare_record_map

  zone_id  = cloudflare_zone.this[each.value.zone_name].id
  name     = each.value.name == each.value.zone_name ? each.value.zone_name : "${each.value.name}.${each.value.zone_name}"
  type     = each.value.type
  ttl      = each.value.ttl
  content  = each.value.content
  priority = each.value.priority
  proxied  = each.value.proxied
}

# Provider v5 renamed cloudflare_record to cloudflare_dns_record. These move
# the existing records in state instead of destroying and recreating them.
moved {
  from = cloudflare_record.this
  to   = cloudflare_dns_record.this
}

moved {
  from = cloudflare_record.tunnel
  to   = cloudflare_dns_record.tunnel
}

# overseerr.kitzy.net went from the tunnel to a redirect. Changing its record in
# place avoids creating the new one while the old one still holds the name.
moved {
  from = cloudflare_dns_record.tunnel["kitzy.net_overseerr.kitzy.net"]
  to   = cloudflare_dns_record.this["kitzy.net_overseerr_CNAME_0"]
}

# fleet.kitzy.net went from DigitalOcean to docker-02's tunnel, the same way.
moved {
  from = cloudflare_dns_record.this["kitzy.net_fleet_CNAME_0"]
  to   = cloudflare_dns_record.tunnel["kitzy.net_fleet.kitzy.net"]
}

# Cloudflare Tunnel Configuration Resources
# Note: This manages the tunnel routing configuration (hostname -> service mapping)
# The tunnel itself is created in tunnels.tf, unless cloudflare_tunnels.yml gives its ID
# Requires API token with "Account > Cloudflare Tunnel: Edit" permission
# All hostnames using the same tunnel are grouped into a single configuration
resource "cloudflare_zero_trust_tunnel_cloudflared_config" "this" {
  for_each   = local.tunnel_config_map
  account_id = var.CLOUDFLARE_ACCOUNT_ID
  tunnel_id  = each.value.tunnel_id

  config = {
    # An ingress rule for each hostname using this tunnel, then the required
    # catch-all for traffic that doesn't match any hostname.
    ingress = concat(
      [
        for rule in each.value.ingress_rules : {
          hostname       = rule.hostname
          service        = rule.service
          path           = rule.path
          origin_request = rule.ca_pool != null ? { ca_pool = rule.ca_pool } : null
        }
      ],
      [{ service = "http_status:404" }]
    )
  }
}

# Create CNAME records for tunnel hostnames
resource "cloudflare_dns_record" "tunnel" {
  for_each = local.tunnel_cname_map

  zone_id = cloudflare_zone.this[each.value.zone_name].id
  name    = each.value.hostname
  type    = "CNAME"
  content = "${each.value.tunnel_id}.cfargotunnel.com"
  ttl     = 1
  proxied = true
  comment = "Tunnel: ${each.value.tunnel_name} -> ${each.value.service}"

  depends_on = [cloudflare_zero_trust_tunnel_cloudflared_config.this]
}

# Output nameservers for Route53 zones
output "route53_nameservers" {
  description = "Route53 zone nameservers (AWS-assigned)"
  value = {
    for zname, zone in aws_route53_zone.this :
    zname => zone.name_servers
  }
}

# Output domain registrar nameservers being managed
output "domain_registrar_nameservers" {
  description = "Nameservers configured at the domain registrar level (Route53 Domains)"
  value       = local.domain_nameservers
}

# Output Cloudflare nameservers
output "cloudflare_nameservers" {
  description = "Cloudflare zone nameservers"
  value = {
    for zname, zone in cloudflare_zone.this :
    zname => zone.name_servers
  }
}

# Output tunnel configurations
output "tunnel_configurations" {
  description = "Cloudflare tunnel hostname mappings"
  value = {
    for k, v in local.tunnel_config_map :
    k => {
      tunnel_id     = v.tunnel_id
      ca_pool       = v.ca_pool
      ingress_rules = v.ingress_rules
    }
  }
}