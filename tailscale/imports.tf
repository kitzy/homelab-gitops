# State moved from HCP Terraform to R2 in December 2026 (HCSEC-2026-64): rather
# than carry over state from the breached service, the new state was rebuilt by
# importing the live tailnet settings. All four resources are tailnet-wide
# singletons, so the provider ignores the import ID. Once the first apply has
# run, these blocks are no-ops and can be deleted.

import {
  to = tailscale_acl.homelab
  id = "acl"
}

import {
  to = tailscale_contacts.homelab
  id = "contacts"
}

import {
  to = tailscale_dns_preferences.homelab
  id = "dns_preferences"
}

import {
  to = tailscale_tailnet_settings.homelab
  id = "tailnet_settings"
}
