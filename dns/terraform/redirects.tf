# Redirects, from the `redirects` list in each zone file. Cloudflare answers them
# itself, so no server is involved, but only for names with a proxied record.
#
# A zone has one ruleset for all its redirects, and this owns it: rules added in
# the dashboard (Rules > Redirect Rules) are removed on the next apply.
# Requires API token with "Zone > Single Redirect: Edit" permission.

locals {
  # Names in each zone with an address of their own. A "*" redirect skips them,
  # as a "*" record does.
  addressed_names = {
    for zname, z in local.cloudflare_zones : zname => distinct([
      for r in z.records : "${r.name}.${zname}"
      if contains(["A", "AAAA", "CNAME", "TUNNEL"], upper(r.type)) && !contains(["*", zname], r.name)
    ])
  }

  redirect_zones = {
    for zname, z in local.cloudflare_zones : zname => [
      for r in z.redirects : {
        to        = r.to
        keep_path = try(r.keep_path, false)
        from      = join(", ", r.from)
        expression = join(" or ", [
          for name in r.from :
          name != "*" ? "(http.host eq \"${name == zname ? zname : "${name}.${zname}"}\")" :
          length(local.addressed_names[zname]) == 0 ? "(http.host wildcard \"*.${zname}\")" :
          "(http.host wildcard \"*.${zname}\" and not http.host in {${join(" ", formatlist("%q", local.addressed_names[zname]))}})"
        ])
      }
    ] if can(z.redirects)
  }
}

resource "cloudflare_ruleset" "redirects" {
  for_each = local.redirect_zones

  zone_id     = cloudflare_zone.this[each.key].id
  name        = "default" # what Cloudflare calls it. A new name replaces the ruleset.
  description = "Managed by dns/ in homelab-gitops"
  kind        = "zone"
  phase       = "http_request_dynamic_redirect"

  rules = [
    for r in each.value : {
      ref         = replace(replace("${r.from}_to_${trimprefix(r.to, "https://")}", "*", "any"), "/[^a-z0-9]+/", "_")
      description = "${r.from} to ${r.to}"
      expression  = r.expression
      action      = "redirect"
      action_parameters = {
        from_value = {
          status_code           = 301
          preserve_query_string = r.keep_path
          target_url = {
            value      = r.keep_path ? null : r.to
            expression = r.keep_path ? "concat(\"${r.to}\", http.request.uri.path)" : null
          }
        }
      }
    }
  ]

  # The proxied records exist first, so there is something to redirect.
  depends_on = [cloudflare_dns_record.this]
}

# Made in the dashboard before this file existed. A zone can only have one, so it
# is taken over, not created. Can go once applied.
import {
  to = cloudflare_ruleset.redirects["kitzy.com"]
  id = "zones/${cloudflare_zone.this["kitzy.com"].id}/8516806b2cbb4747a4881f23c77ca4ef"
}
