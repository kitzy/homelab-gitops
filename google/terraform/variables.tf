variable "state_passphrase" {
  description = "Passphrase for OpenTofu state encryption (see terraform.tf). Supplied via TF_VAR_state_passphrase, sourced from op://GitHub/Tofu State/passphrase in CI."
  type        = string
  sensitive   = true
}
