terraform {
  # OpenTofu, not Terraform: the encryption block and use_lockfile below are
  # OpenTofu features (state locking via S3 conditional writes needs 1.10+).
  # CI pins the exact version in .github/workflows/proxmox-terraform.yaml.
  required_version = ">= 1.10"

  # State lives in the Cloudflare R2 bucket kitzy-tofu-state, which was created
  # by hand and is managed by no state file. GitHub Actions is the only runner.
  # The R2 endpoint and access keys are not committed: CI passes them with
  # -backend-config from 1Password (op://GitHub/Tofu State). See README.md.
  backend "s3" {
    bucket = "kitzy-tofu-state"
    key    = "proxmox/terraform.tfstate"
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

  required_providers {
    # 0.x: minor releases can break things, so Renovate opens a PR for each one.
    proxmox = {
      source  = "bpg/proxmox"
      version = "~> 0.127.0"
    }
  }
}
