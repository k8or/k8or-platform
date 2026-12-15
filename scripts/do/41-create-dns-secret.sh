#!/usr/bin/env bash
# 41-create-dns-secret.sh  [CHANGES THE CLUSTER]
# Puts your Domains-only DigitalOcean token (DO_DNS_TOKEN in ~/.polyclave/do.env) into the
# cluster as the secret digitalocean-dns, in the namespaces of external-dns (writes DNS records)
# and cert-manager (proves domain ownership to Let's Encrypt). The token never goes into Git.
# Checks first that the token can read your domain. Safe to re-run: it replaces the secret.
# Phase 2 only. From Phase 3 the token is an encrypted file in Git (do-dns-token, written by
# 61-write-secrets.sh) and this secret is no longer read; it can be deleted after Phase 3.
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
need_cmd kubectl
need_cmd doctl
load_versions
load_env
use_cluster
[ -n "${DO_DNS_TOKEN:-}" ] || die "DO_DNS_TOKEN is empty in $ENV_FILE. Create a token with only the Domains scope (read and write) and add it."
[ "$DO_DNS_TOKEN" != "$DIGITALOCEAN_TOKEN" ] || die "DO_DNS_TOKEN is your full-access token. Create a separate token with only the Domains scope."

say "Checking the token (read-only)"
doctl --access-token "$DO_DNS_TOKEN" compute domain get "$PC_DOMAIN" --format Domain --no-header >/dev/null 2>&1 \
  || die "the token cannot read the domain $PC_DOMAIN in DigitalOcean DNS. Check its Domains scope and that $PC_DOMAIN is a DigitalOcean DNS zone."
ok "the token can read $PC_DOMAIN"

cat <<EOF

This will CHANGE the cluster $CLUSTER_NAME:
  - create namespaces external-dns and cert-manager if missing
  - create or replace the secret digitalocean-dns (key: token) in both
EOF
confirm "Create the secret?" || { echo "Aborted, nothing changed."; exit 0; }

for ns in external-dns cert-manager; do
  kubectl create namespace "$ns" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
  kubectl -n "$ns" create secret generic digitalocean-dns --from-literal=token="$DO_DNS_TOKEN" \
    --dry-run=client -o yaml | kubectl apply -f - >/dev/null
  ok "secret digitalocean-dns in $ns"
done
echo
echo "Next: bash scripts/do/42-deploy-platform.sh"
