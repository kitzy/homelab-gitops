provider "cloudflare" {
  # Reads the API token from CLOUDFLARE_API_TOKEN. CI loads it from
  # op://GitHub/Cloudflare Workers Terraform. The token has Workers Scripts
  # Edit and Access: Apps and Policies Edit only: it can't touch DNS or R2.
}
