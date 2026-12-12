#!/usr/bin/env bash
# 21-apply-cluster.sh  [CHANGES DIGITALOCEAN, COSTS MONEY]
# Carries out the plan saved by 20-plan-cluster.sh, and nothing else. Lists the changes
# and asks first; AUTO_APPROVE=1 skips the question. A new cluster takes about 10 minutes;
# OpenTofu prints "Still creating... [elapsed]" every 10 seconds while it works.
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
need_cmd tofu
load_versions
load_env

DIR="$TOFU_DO_DIR/cluster"
PLAN="$PLAN_DIR/cluster.tfplan"
[ -f "$PLAN" ] || die "no saved plan. Run bash scripts/do/20-plan-cluster.sh first."

# a plan older than an hour may no longer match the account
if [ -n "$(find "$PLAN" -mmin +60 2>/dev/null)" ]; then
  die "the saved plan is more than an hour old. Run 20-plan-cluster.sh again."
fi

say "The saved plan will make these changes"
tofu -chdir="$DIR" show -no-color "$PLAN" | grep -E '^  # .* (will be|must be)' | sed 's/^  # /    /' || true
tofu -chdir="$DIR" show -no-color "$PLAN" | grep -E '^Plan:' | sed 's/^/    /' || true

cat <<EOF

This will CHANGE your DigitalOcean account and start monthly charges
(Kubernetes nodes, managed PostgreSQL, Spaces). Nothing outside the plan above is touched.
EOF
confirm "Apply this plan?" || { echo "Aborted, nothing changed. The plan is kept."; exit 0; }

SECONDS=0
tofu -chdir="$DIR" apply -input=false "$PLAN"
rm -f "$PLAN"
printf '\nApplied in %02d:%02d.\n' $((SECONDS / 60)) $((SECONDS % 60))
echo "Next: bash scripts/do/30-verify-cluster.sh"
