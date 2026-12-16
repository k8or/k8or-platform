# Cluster stack: VPC, DOKS cluster, managed PostgreSQL and MongoDB, and the backups bucket.
# State lives in the Spaces bucket made by ../bootstrap and is encrypted before it
# leaves your machine (it holds database passwords).

terraform {
  required_version = ">= 1.13.0"

  required_providers {
    digitalocean = {
      source  = "digitalocean/digitalocean"
      version = "2.111.0"
    }
  }

  # Spaces speaks the S3 API. The bucket name and endpoint are passed by
  # scripts/do/20-plan-cluster.sh with -backend-config, so nothing account-specific is in Git.
  backend "s3" {
    key                         = "do/cluster/terraform.tfstate"
    region                      = "us-east-1" # ignored by Spaces, required by the S3 backend
    skip_credentials_validation = true
    skip_requesting_account_id  = true
    skip_metadata_api_check     = true
    skip_region_validation      = true
    skip_s3_checksum            = true
  }

  # Client-side encryption of state and saved plans (OpenTofu feature).
  # Losing the passphrase means losing the state: keep it in your password manager.
  encryption {
    key_provider "pbkdf2" "main" {
      passphrase = var.state_passphrase
    }
    method "aes_gcm" "main" {
      keys = key_provider.pbkdf2.main
    }
    state {
      method   = method.aes_gcm.main
      enforced = true
    }
    plan {
      method   = method.aes_gcm.main
      enforced = true
    }
  }
}

# DIGITALOCEAN_TOKEN, SPACES_ACCESS_KEY_ID and SPACES_SECRET_ACCESS_KEY come from the environment.
provider "digitalocean" {}
