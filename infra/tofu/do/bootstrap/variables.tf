variable "region" {
  description = "DigitalOcean region for the state bucket."
  type        = string
  default     = "sfo3"
}

variable "state_bucket" {
  description = "Globally unique Spaces bucket name for OpenTofu state, for example polyclave-tofu-state-7k2q."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$", var.state_bucket))
    error_message = "Use 3 to 63 lowercase letters, digits and hyphens."
  }
}
