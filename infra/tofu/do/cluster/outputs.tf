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

# Read in Phase 5 to build the workspace's encrypted secret; never printed by the scripts.
# The cluster's private connection string (doadmin); 61-write-secrets.sh swaps in the librechat login.
output "mongo_private_uri" {
  value     = digitalocean_database_cluster.mongo.private_uri
  sensitive = true
}

output "mongo_password" {
  value     = digitalocean_database_user.librechat.password
  sensitive = true
}

output "mongo_cluster_id" {
  value = digitalocean_database_cluster.mongo.id
}

output "backups_bucket" {
  value = digitalocean_spaces_bucket.backups.name
}
