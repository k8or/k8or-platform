variable "state_passphrase" {
  description = "Passphrase that encrypts the OpenTofu state (at least 16 characters). Set TF_VAR_state_passphrase."
  type        = string
  sensitive   = true

  validation {
    condition     = length(var.state_passphrase) >= 16
    error_message = "Use a passphrase of at least 16 characters."
  }
}

variable "region" {
  description = "DigitalOcean region for every resource in this stack. Set by scripts/do (PC_REGION)."
  type        = string
}

variable "name" {
  description = "Base name for resources."
  type        = string
}

variable "k8s_minor" {
  description = "Kubernetes minor version, from K8S_MINOR_DO in versions.lock (for example 1.36)."
  type        = string

  validation {
    condition     = can(regex("^1\\.[0-9]+$", var.k8s_minor))
    error_message = "Use a minor version such as 1.36."
  }
}

variable "vpc_ip_range" {
  description = "Private range for the VPC; must not overlap other VPCs in your account."
  type        = string
}

variable "node_size" {
  description = "Droplet size for the general node pool."
  type        = string
}

variable "node_min" {
  description = "Smallest node count for the autoscaler."
  type        = number
}

variable "node_max" {
  description = "Largest node count for the autoscaler."
  type        = number
}

variable "ha_control_plane" {
  description = "High-availability control plane (extra monthly cost). Off for now."
  type        = bool
  default     = false
}

variable "postgres_version" {
  description = "PostgreSQL major version, from DO_POSTGRES_VERSION in versions.lock."
  type        = string
}

variable "postgres_size" {
  description = "Size slug for the managed PostgreSQL cluster."
  type        = string
}

variable "mongo_version" {
  description = "MongoDB major version, from DO_MONGODB_VERSION in versions.lock."
  type        = string
}

variable "mongo_size" {
  description = "Size slug for the managed MongoDB cluster."
  type        = string
}

variable "backups_bucket" {
  description = "Globally unique Spaces bucket name for Velero backups."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$", var.backups_bucket))
    error_message = "Use 3 to 63 lowercase letters, digits and hyphens."
  }
}

variable "cluster_sso" {
  description = "Let people sign in to the cluster through Keycloak (DigitalOcean cluster SSO). Set by scripts/do (PC_CLUSTER_SSO=on)."
  type        = bool
  default     = false
}

variable "sso_issuer_url" {
  description = "Keycloak realm URL the cluster trusts, https://auth.<domain>/realms/polyclave. Set by scripts/do."
  type        = string
  default     = ""

  validation {
    condition     = var.sso_issuer_url == "" || can(regex("^https://", var.sso_issuer_url))
    error_message = "The issuer must be an https:// address."
  }
}

variable "sso_client_id" {
  description = "Keycloak client whose tokens the cluster accepts (the cluster console uses the same one)."
  type        = string
  default     = "kubernetes"
}
