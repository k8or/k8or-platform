resource "digitalocean_spaces_bucket" "state" {
  name   = var.state_bucket
  region = var.region
  acl    = "private"

  # keeps every earlier state file, so a bad apply can be rolled back
  versioning {
    enabled = true
  }

  lifecycle {
    prevent_destroy = true
  }
}
