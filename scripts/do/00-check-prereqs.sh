#!/usr/bin/env bash
# 00-check-prereqs.sh  [READ-ONLY]
# Checks your tools, ~/.polyclave/do.env and your DigitalOcean account before anything is created.
# Changes nothing in DigitalOcean and nothing on this machine. Safe to run any time.
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
FAILED=0

say "Tools"
for c in git tofu doctl kubectl jq; do
  if command -v "$c" >/dev/null 2>&1; then ok "$c found"; else fail "$c not found"; fi
done
load_versions
if command -v tofu >/dev/null 2>&1; then
  if tofu_version_ok "$OPENTOFU_VERSION"; then ok "OpenTofu $(tofu version | head -1 | awk '{print $2}') (need $OPENTOFU_VERSION or newer)"
  else fail "OpenTofu is older than $OPENTOFU_VERSION"; fi
fi
[ "$FAILED" -eq 0 ] || die "Install the missing tools first (scripts/do/README.md, Tools)."

say "Settings file"
load_env
ok "$ENV_FILE loaded"
ok "region $PC_REGION, state bucket $PC_STATE_BUCKET, backups bucket $PC_BACKUPS_BUCKET"
ok "cluster $CLUSTER_NAME: $PC_NODE_MIN to $PC_NODE_MAX nodes of $PC_NODE_SIZE, VPC $PC_VPC_RANGE; PostgreSQL $PG_NAME ($PC_POSTGRES_SIZE); MongoDB $MONGO_NAME ($PC_MONGO_SIZE)"
case "$PC_STATE_BUCKET$PC_BACKUPS_BUCKET" in *CHANGE-ME*) fail "replace CHANGE-ME in the bucket names" ;; esac
# shellcheck disable=SC2154  # set by load_env from do.env
[ "${#TF_VAR_state_passphrase}" -ge 16 ] && ok "state passphrase is ${#TF_VAR_state_passphrase} characters" || fail "state passphrase is shorter than 16 characters"

say "DigitalOcean account (read-only API calls)"
if acct="$(doctl account get --format Email,Status --no-header 2>/dev/null)"; then ok "token works: $acct"
else die "the token was refused. Check DIGITALOCEAN_TOKEN in $ENV_FILE."; fi

if doctl compute region list --format Slug,Available --no-header | awk -v r="$PC_REGION" '$1==r && $2=="true"{f=1} END{exit !f}'; then
  ok "region $PC_REGION is available"
else fail "region $PC_REGION is not available"; fi

# doctl 2.x has no --format on "kubernetes options", so these two read JSON with jq
k8s_offered="$(doctl kubernetes options versions -o json 2>/dev/null | jq -r '.. | objects | .slug? // empty')"
k8s_slug="$(printf '%s\n' "$k8s_offered" | grep "^${K8S_MINOR_DO}\." | head -1 || true)"
if [ -n "$k8s_slug" ]; then ok "Kubernetes $K8S_MINOR_DO is offered (newest patch: $k8s_slug)"
else fail "Kubernetes $K8S_MINOR_DO is not offered. Offered now: $(printf '%s ' $k8s_offered)"; fi

if doctl kubernetes options sizes -o json 2>/dev/null | jq -r '.. | objects | .slug? // empty' | grep -qx "$PC_NODE_SIZE"; then
  price="$(doctl compute size list --format Slug,PriceMonthly --no-header | awk -v s="$PC_NODE_SIZE" '$1==s{print $2}')"
  ok "node size $PC_NODE_SIZE is offered, \$${price:-?} a month per node ($PC_NODE_MIN to $PC_NODE_MAX nodes)"
else fail "node size $PC_NODE_SIZE is not offered for Kubernetes"; fi

say "Things that could collide"
if doctl kubernetes cluster list --format Name --no-header | grep -qx "$CLUSTER_NAME"; then
  warn "a cluster named $CLUSTER_NAME already exists. Fine if OpenTofu made it; otherwise set PC_NAME in do.env."
else ok "no cluster named $CLUSTER_NAME yet"; fi
echo "    Your VPCs (the new one uses $PC_VPC_RANGE; it must not overlap these):"
doctl vpcs list --format Name,Region,IPRange --no-header | sed 's/^/      /'
# simple overlap guard: same first two numbers (for example 10.200) as an existing VPC
prefix="$(printf '%s' "$PC_VPC_RANGE" | cut -d. -f1-2)."
# our own VPC (made by an earlier run) is not a collision
OWN_VPC="$PC_NAME-$PC_REGION"
if doctl vpcs list --format Name,IPRange --no-header | awk -v own="$OWN_VPC" '$1!=own{print $2}' | grep -q "^${prefix//./\\.}"; then
  fail "another VPC already uses ${prefix}x.x. Set PC_VPC_RANGE in do.env to another range."
elif doctl vpcs list --format Name --no-header | grep -qx "$OWN_VPC"; then
  ok "VPC $OWN_VPC already exists from an earlier run (managed by OpenTofu)"
fi

echo
if [ "$FAILED" -eq 0 ]; then
  echo "All checks passed. Next: bash scripts/do/10-create-state-bucket.sh"
else
  die "$FAILED check(s) failed. Fix them and run this again."
fi
