locals {
  tags = [var.name, "managed-by-opentofu"]
}

# ------------------------------------------------------------------ network
resource "digitalocean_vpc" "main" {
  name     = "${var.name}-${var.region}"
  region   = var.region
  ip_range = var.vpc_ip_range
}

# ------------------------------------------------------------------ Kubernetes
# Newest patch of the pinned minor at creation time. Later patch upgrades are
# deliberate (ignore_changes below), never a side effect of a plan.
data "digitalocean_kubernetes_versions" "pinned" {
  version_prefix = "${var.k8s_minor}."
}

resource "digitalocean_kubernetes_cluster" "main" {
  name          = "${var.name}-do"
  region        = var.region
  version       = data.digitalocean_kubernetes_versions.pinned.latest_version
  vpc_uuid      = digitalocean_vpc.main.id
  ha            = var.ha_control_plane
  auto_upgrade  = false
  surge_upgrade = true
  tags          = local.tags

  maintenance_policy {
    day        = "sunday"
    start_time = "09:00" # UTC, 1 a.m. Pacific
  }

  node_pool {
    name       = "general"
    size       = var.node_size
    auto_scale = true
    min_nodes  = var.node_min
    max_nodes  = var.node_max
    labels = {
      "polyclave.com/pool" = "general"
    }
    tags = local.tags
  }

  # Cluster sign-in through Keycloak (Phase 3: the cluster console at kube.<domain>).
  # Off until Keycloak runs (PC_CLUSTER_SSO=on in do.env). Never "required": the admin
  # server's kubectl and every script keep using DigitalOcean token sign-in.
  dynamic "sso" {
    for_each = var.cluster_sso ? [1] : []
    content {
      enabled    = true
      required   = false
      issuer_url = var.sso_issuer_url
      client_id  = var.sso_client_id
    }
  }

  lifecycle {
    ignore_changes = [version, node_pool[0].node_count]
  }
}

# ------------------------------------------------------------------ PostgreSQL (LiteLLM, Keycloak)
resource "digitalocean_database_cluster" "postgres" {
  name                 = "${var.name}-pg"
  engine               = "pg"
  version              = var.postgres_version
  size                 = var.postgres_size
  region               = var.region
  node_count           = 1
  private_network_uuid = digitalocean_vpc.main.id
  tags                 = local.tags
}

# only the cluster may connect
resource "digitalocean_database_firewall" "postgres" {
  cluster_id = digitalocean_database_cluster.postgres.id

  rule {
    type  = "k8s"
    value = digitalocean_kubernetes_cluster.main.id
  }
}

resource "digitalocean_database_db" "app" {
  for_each   = toset(["litellm", "keycloak", "council", "library", "catalog"])
  cluster_id = digitalocean_database_cluster.postgres.id
  name       = each.key
}

resource "digitalocean_database_user" "app" {
  for_each   = toset(["litellm", "keycloak", "council", "library", "catalog"])
  cluster_id = digitalocean_database_cluster.postgres.id
  name       = each.key

  # The API reports default user settings that the provider then tries to "correct"
  # with an update the API rejects (400: missing user_settings). We set no settings
  # for PostgreSQL users, so never plan changes to them.
  lifecycle {
    ignore_changes = [settings]
  }
}

# ------------------------------------------------------------------ MongoDB (the workspace, LibreChat)
# LibreChat keeps users, conversations and settings in MongoDB. Managed like PostgreSQL:
# private network only, daily backups by DigitalOcean, reachable only from the cluster.
resource "digitalocean_database_cluster" "mongo" {
  name                 = "${var.name}-mongo"
  engine               = "mongodb"
  version              = var.mongo_version
  size                 = var.mongo_size
  region               = var.region
  node_count           = 1
  private_network_uuid = digitalocean_vpc.main.id
  tags                 = local.tags
}

# only the cluster may connect
resource "digitalocean_database_firewall" "mongo" {
  cluster_id = digitalocean_database_cluster.mongo.id

  rule {
    type  = "k8s"
    value = digitalocean_kubernetes_cluster.main.id
  }
}

# LibreChat's own login; the cluster's doadmin login is never given to an app.
# MongoDB creates the LibreChat database on first write.
resource "digitalocean_database_user" "librechat" {
  cluster_id = digitalocean_database_cluster.mongo.id
  name       = "librechat"

  lifecycle {
    ignore_changes = [settings]
  }
}

# TLS is required. DigitalOcean publishes no private certificate authority for MongoDB clusters
# (the API answers 404), so clients verify the server against the public authorities.

# ------------------------------------------------------------------ object storage (Velero backups)
resource "digitalocean_spaces_bucket" "backups" {
  name   = var.backups_bucket
  region = var.region
  acl    = "private"

  versioning {
    enabled = true
  }
}

# ------------------------------------------------------------------ group everything in the DO console
resource "digitalocean_project" "polyclave" {
  name        = "Polyclave"
  description = "Polyclave platform on DigitalOcean, managed by OpenTofu."
  purpose     = "Web Application"
  environment = "Production"
  resources = [
    digitalocean_kubernetes_cluster.main.urn,
    digitalocean_database_cluster.postgres.urn,
    digitalocean_database_cluster.mongo.urn,
    digitalocean_spaces_bucket.backups.urn,
  ]
}
