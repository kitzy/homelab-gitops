# State moved from HCP Terraform to R2 in December 2026 (HCSEC-2026-64): rather
# than carry over state from the breached service, the new state was rebuilt by
# importing the live resources. Once the first apply has run, these blocks are
# no-ops and can be deleted. (digitalocean_project.homelab already has its own
# import block in project.tf.)

locals {
  fleet_mysql_cluster_id = "641079ce-e9c3-48f7-b910-98bca6f2ace6"
}

import {
  to = digitalocean_app.fleet
  id = "8b926103-e98e-4114-a2da-717031989de2"
}

import {
  to = digitalocean_app.backups
  id = "5d2a6adc-3ae5-4d45-9502-d5b79fd9dd51"
}

import {
  to = digitalocean_database_cluster.fleet_mysql
  id = local.fleet_mysql_cluster_id
}

import {
  to = digitalocean_database_mysql_config.fleet_mysql
  id = local.fleet_mysql_cluster_id
}

import {
  to = digitalocean_database_db.fleet
  id = "${local.fleet_mysql_cluster_id},fleet"
}

import {
  to = digitalocean_database_user.fleet
  id = "${local.fleet_mysql_cluster_id},fleet"
}

import {
  to = digitalocean_database_firewall.fleet_mysql
  id = local.fleet_mysql_cluster_id
}

import {
  to = cloudflare_r2_bucket.fleet_installers
  id = "${var.cloudflare_account_id}/kitzy-fleet-installers/default"
}

import {
  to = cloudflare_r2_bucket.backups
  id = "${var.cloudflare_account_id}/kitzy-homelab-backups/default"
}
