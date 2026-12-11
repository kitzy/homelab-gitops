variable "AWS_REGION" {
  description = "AWS region where Route53 is managed"
  type        = string
}

variable "CLOUDFLARE_API_TOKEN" {
  description = "Cloudflare API token for managing DNS zones"
  type        = string
  sensitive   = true
}

variable "CLOUDFLARE_ACCOUNT_ID" {
  description = "Cloudflare account ID for managing DNS zones"
  type        = string
  sensitive   = true
}

variable "state_passphrase" {
  description = "Passphrase for OpenTofu state encryption (see main.tf). Supplied via TF_VAR_state_passphrase, sourced from op://GitHub/Tofu State/passphrase in CI."
  type        = string
  sensitive   = true
}
