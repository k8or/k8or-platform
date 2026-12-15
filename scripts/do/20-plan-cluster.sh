#!/usr/bin/env bash
# 20-plan-cluster.sh  [READ-ONLY]
# Shows exactly what 21-apply-cluster.sh would create or change, and saves that plan
# (encrypted) in ~/.polyclave/plans. Changes nothing in DigitalOcean. Run it as often as you like.
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
need_cmd tofu
load_versions
load_env
set_tofu_vars
[ -n "${K8S_MINOR_DO:-}" ] || die "K8S_MINOR_DO is empty in versions.lock"

if [ "$PC_CLUSTER_SSO" = "on" ]; then
  # DigitalOcean checks the issuer when SSO is turned on: Keycloak must answer first
  curl -fsS --max-time 10 "https://auth.$PC_DOMAIN/realms/polyclave/.well-known/openid-configuration" >/dev/null \
    || die "PC_CLUSTER_SSO=on, but https://auth.$PC_DOMAIN/realms/polyclave does not answer. Finish Phase 3 (Keycloak) first, or set PC_CLUSTER_SSO=off."
fi

DIR="$TOFU_DO_DIR/cluster"
PLAN="$PLAN_DIR/cluster.tfplan"
BACKEND="$(write_backend_config)"

say "Connecting OpenTofu to the state in Spaces bucket $PC_STATE_BUCKET (read-only)"
tofu -chdir="$DIR" init -input=false -reconfigure -backend-config="$BACKEND" >/dev/null
lock_providers "$DIR"

say "Planning (read-only; takes about a minute)"
set +e
tofu -chdir="$DIR" plan -input=false -detailed-exitcode -out="$PLAN" \
  "${TOFU_VARS[@]}"
rc=$?
set -e
case "$rc" in
  0) rm -f "$PLAN"; echo; echo "No changes: the cluster already matches the code." ;;
  2) echo; echo "Plan saved to $PLAN. To carry it out: bash scripts/do/21-apply-cluster.sh" ;;
  *) rm -f "$PLAN"; die "plan failed (see above). Nothing was changed." ;;
esac
