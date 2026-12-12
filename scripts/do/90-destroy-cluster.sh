#!/usr/bin/env bash
# 90-destroy-cluster.sh  [CHANGES DIGITALOCEAN, DELETES DATA]
# Deletes the cluster, the PostgreSQL database and everything in it, and the VPC, to stop
# the monthly charges. If the backups bucket holds files, deleting it fails and it stays;
# the rest is still deleted. The state bucket is never touched. Asks you to type the cluster name; AUTO_APPROVE does not skip it.
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
need_cmd tofu
load_versions
load_env
set_tofu_vars

DIR="$TOFU_DO_DIR/cluster"
PLAN="$PLAN_DIR/destroy.tfplan"
BACKEND="$(write_backend_config)"

say "Planning the deletion (read-only)"
tofu -chdir="$DIR" init -input=false -reconfigure -backend-config="$BACKEND" >/dev/null
tofu -chdir="$DIR" plan -destroy -input=false -out="$PLAN" \
  "${TOFU_VARS[@]}" >/dev/null
tofu -chdir="$DIR" show -no-color "$PLAN" | grep -E '^  # .* will be destroyed' | sed 's/^  # /    /' || true

cat <<EOF

This will DELETE the resources above from your DigitalOcean account.
Data in PostgreSQL is lost unless you have a backup. This cannot be undone.
EOF
read -r -p "Type the cluster name ($CLUSTER_NAME) to confirm: " answer
[ "$answer" = "$CLUSTER_NAME" ] || { rm -f "$PLAN"; echo "Aborted, nothing changed."; exit 0; }

SECONDS=0
tofu -chdir="$DIR" apply -input=false "$PLAN"
rm -f "$PLAN"
printf '\nDeleted in %02d:%02d.\n' $((SECONDS / 60)) $((SECONDS % 60))
