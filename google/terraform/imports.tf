# State moved from HCP Terraform to R2 in December 2026 (HCSEC-2026-64): rather
# than carry over state from the breached service, the new state was rebuilt by
# importing the live project. Once the first apply has run, these blocks are
# no-ops and can be deleted.
#
# google_service_account_key.fleet_directory_sync is deliberately NOT imported:
# an import can't recover the private key, and the old key sat in HCP state, so
# it must be replaced anyway. The first apply creates a new key; put the
# fleet_directory_sync_key_json output into Fleet, then delete the old key by
# hand (see google/README.md).

import {
  for_each = local.project_services
  to       = google_project_service.this[each.key]
  id       = "${local.project_id}/${each.key}"
}

import {
  to = google_service_account.fleet_directory_sync
  id = "projects/${local.project_id}/serviceAccounts/fleet-directory-sync@${local.project_id}.iam.gserviceaccount.com"
}

import {
  to = google_iam_workload_identity_pool.github
  id = "projects/${local.project_id}/locations/global/workloadIdentityPools/github"
}

import {
  to = google_iam_workload_identity_pool_provider.github
  id = "projects/${local.project_id}/locations/global/workloadIdentityPools/github/providers/homelab-gitops"
}

import {
  to = google_service_account.terraform
  id = "projects/${local.project_id}/serviceAccounts/terraform@${local.project_id}.iam.gserviceaccount.com"
}

import {
  for_each = local.terraform_project_roles
  to       = google_project_iam_member.terraform[each.key]
  id       = "${local.project_id} ${each.key} serviceAccount:terraform@${local.project_id}.iam.gserviceaccount.com"
}

import {
  to = google_service_account_iam_member.terraform_github
  id = "projects/${local.project_id}/serviceAccounts/terraform@${local.project_id}.iam.gserviceaccount.com roles/iam.workloadIdentityUser principalSet://iam.googleapis.com/projects/${local.project_number}/locations/global/workloadIdentityPools/github/attribute.repository/${local.github_repo}"
}
