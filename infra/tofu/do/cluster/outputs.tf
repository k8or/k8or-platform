output "cluster_name" {
  value = digitalocean_kubernetes_cluster.main.name
}

output "cluster_id" {
  value = digitalocean_kubernetes_cluster.main.id
}

output "kubernetes_version" {
  value = digitalocean_kubernetes_cluster.main.version
}

output "vpc_id" {
  value = digitalocean_vpc.main.id
}

output "postgres_private_host" {
  value = digitalocean_database_cluster.postgres.private_host
}

output "postgres_port" {
  value = digitalocean_database_cluster.postgres.port
}

# Read in Phase 3 and 4 to build encrypted Kubernetes secrets; never printed by the scripts.
output "postgres_passwords" {
  value     = { for k, u in digitalocean_database_user.app : k => u.password }
  sensitive = true
}

output "backups_bucket" {
  value = digitalocean_spaces_bucket.backups.name
}
