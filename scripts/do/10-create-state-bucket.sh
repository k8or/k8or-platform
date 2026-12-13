#!/usr/bin/env bash
# 10-create-state-bucket.sh  [CHANGES DIGITALOCEAN]
# Creates one private, versioned Spaces bucket that stores the OpenTofu state (cost: the
# Spaces subscription, if you do not have one already). Shows the plan and asks first;
# AUTO_APPROVE=1 skips the question. Safe to re-run: an existing bucket is left alone.
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
need_cmd tofu
load_versions
load_env

DIR="$TOFU_DO_DIR/bootstrap"
PLAN="$PLAN_DIR/bootstrap.tfplan"

say "Preparing OpenTofu in infra/tofu/do/bootstrap (read-only)"
tofu -chdir="$DIR" init -input=false >/dev/null
lock_providers "$DIR"

say "Planning (read-only)"
set +e
tofu -chdir="$DIR" plan -input=false -detailed-exitcode -out="$PLAN" \
  -var "region=$PC_REGION" -var "state_bucket=$PC_STATE_BUCKET"
rc=$?
set -e
case "$rc" in
  0) echo; echo "The state bucket $PC_STATE_BUCKET already exists. Nothing to do."; rm -f "$PLAN"; exit 0 ;;
  2) : ;;
  *) die "plan failed (see above). Nothing was changed." ;;
esac

cat <<EOF

This will CHANGE your DigitalOcean account:
  - create the private Spaces bucket $PC_STATE_BUCKET in $PC_REGION, with versioning on
EOF
confirm "Create it?" || { rm -f "$PLAN"; echo "Aborted, nothing changed."; exit 0; }

tofu -chdir="$DIR" apply -input=false "$PLAN"
rm -f "$PLAN"
echo
echo "Done. Keep infra/tofu/do/bootstrap/terraform.tfstate safe; it is local and ignored by Git."
echo "Next: bash scripts/do/20-plan-cluster.sh"
