# Bootstrap stack: creates the private Spaces bucket that holds the OpenTofu state
# for every other DigitalOcean stack. Its own state stays local (it has one resource;
# if the local file is ever lost, import the bucket again).

terraform {
  required_version = ">= 1.13.0"

  required_providers {
    digitalocean = {
      source  = "digitalocean/digitalocean"
      version = "2.111.0"
    }
  }
}

# Credentials come from the environment, never from files in this repo:
# DIGITALOCEAN_TOKEN, SPACES_ACCESS_KEY_ID, SPACES_SECRET_ACCESS_KEY
provider "digitalocean" {}
