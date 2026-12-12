output "state_bucket" {
  value = digitalocean_spaces_bucket.state.name
}

output "state_endpoint" {
  value = "https://${var.region}.digitaloceanspaces.com"
}
