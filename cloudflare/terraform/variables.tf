variable "cloudflare_account_id" {
  description = "Cloudflare account ID. Sourced from op://GitHub/Cloudflare/account_id in CI."
  type        = string
}

variable "splitwise_api_key" {
  description = "Splitwise personal API key. Sourced from op://GitHub/Splitwise/api_key in CI."
  type        = string
  sensitive   = true
}

# Sensitive only to keep the address out of this public repo and its plan comments.
variable "splitwise_allowed_email" {
  description = "The one person who may use splitwise-mcp. Sourced from op://GitHub/Splitwise/allowed_email in CI."
  type        = string
  sensitive   = true

  validation {
    condition     = can(regex("^[^@[:space:]]+@[^@[:space:]]+$", var.splitwise_allowed_email))
    error_message = "Must be a single email address."
  }
}

variable "state_passphrase" {
  description = "Passphrase for OpenTofu state encryption (see terraform.tf). Supplied via TF_VAR_state_passphrase, sourced from op://GitHub/Tofu State/passphrase in CI."
  type        = string
  sensitive   = true
}
