#!/usr/bin/env bash
# 70-verify-identity.sh  [READ-ONLY]
# Phase 3 exit test: every component healthy; Keycloak running and the polyclave realm imported;
# sign-in published at auth.<domain> but the admin console not reachable from the internet;
# Argo CD at argocd.<domain> offering Keycloak sign-in and refusing anonymous requests;
# every secret in Git encrypted. Ends with the one check only a person can do: signing in.
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
need_cmd kubectl
need_cmd jq
need_cmd curl
need_cmd python3
load_versions
load_env
use_cluster
FAILED=0
AUTH="auth.$PC_DOMAIN"
ARGO="argocd.$PC_DOMAIN"

wait_for() {
  local label="$1" limit="$2"; shift 2
  local start=$SECONDS
  until "$@" >/dev/null 2>&1; do
    [ $((SECONDS - start)) -ge "$limit" ] && { printf '\n'; return 1; }
    timer "$label" $((SECONDS - start)); sleep 10
  done
  printf '\r%60s\r' ''
}

say "Components"
all_good() { kubectl -n argocd get applications -o json 2>/dev/null | jq -e '[.items[] | select(.status.sync.status!="Synced" or .status.health.status!="Healthy")] | length == 0' >/dev/null; }
wait_for "waiting for components to settle" 300 all_good || true
while read -r name sync health; do
  [ "$sync/$health" = "Synced/Healthy" ] && ok "$name" || fail "$name is $sync/$health"
done < <(kubectl -n argocd get applications -o json | jq -r '.items[] | "\(.metadata.name) \(.status.sync.status) \(.status.health.status)"')

say "Secrets"
for s in external-dns/do-dns-token cert-manager/do-dns-token keycloak/keycloak-db keycloak/keycloak-bootstrap-admin keycloak/keycloak-realm argocd/argocd-oidc; do
  kubectl -n "${s%%/*}" get secret "${s#*/}" >/dev/null 2>&1 && ok "secret $s decrypted in the cluster" || fail "secret $s missing"
done
for f in "$REPO_DIR"/platform/secrets/do/*.sops.yaml; do
  python3 - "$f" <<'PY' && ok "$(basename "$f") encrypted in Git" || fail "$(basename "$f") has a plain-text value"
import sys, yaml
doc = yaml.safe_load(open(sys.argv[1]))
assert "sops" in doc
for t in doc["spec"]["secretTemplates"]:
    for section in ("stringData", "data"):
        for v in (t.get(section) or {}).values():
            assert str(v).startswith("ENC["), "plain"
PY
done

say "Keycloak"
kc_ready() { [ "$(kubectl -n keycloak get keycloak keycloak -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}')" = "True" ]; }
wait_for "waiting for Keycloak to start (a few minutes the first time)" 600 kc_ready \
  && ok "Keycloak is ready" || fail "Keycloak not ready. Check: kubectl -n keycloak describe keycloak keycloak"
realm_done() { [ "$(kubectl -n keycloak get keycloakrealmimport polyclave -o jsonpath='{.status.conditions[?(@.type=="Done")].status}')" = "True" ]; }
wait_for "waiting for the realm import" 300 realm_done \
  && ok "realm polyclave imported" || fail "realm import not done. Check: kubectl -n keycloak describe keycloakrealmimport polyclave"

say "Public addresses"
issuer() { curl -fsS --max-time 10 "https://$AUTH/realms/polyclave/.well-known/openid-configuration" | jq -r .issuer; }
wait_for "waiting for https://$AUTH (DNS and route)" 300 issuer \
  && { [ "$(issuer)" = "https://$AUTH/realms/polyclave" ] && ok "sign-in published at https://$AUTH/realms/polyclave" || fail "issuer is $(issuer)"; } \
  || fail "https://$AUTH/realms/polyclave not reachable"
code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "https://$AUTH/admin/")"
[ "$code" = "404" ] && ok "admin console not reachable from the internet (404)" || fail "https://$AUTH/admin/ answered $code; it must not be public"
oidc() { curl -fsS --max-time 10 "https://$ARGO/api/v1/settings" | jq -r '.oidcConfig.name // empty'; }
wait_for "waiting for https://$ARGO" 300 oidc \
  && ok "Argo CD at https://$ARGO offers sign-in with $(oidc)" || fail "https://$ARGO does not offer Keycloak sign-in"
code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "https://$ARGO/api/v1/applications")"
[ "$code" = "401" ] && ok "Argo CD refuses anonymous requests (401)" || fail "anonymous Argo CD request answered $code"
admin_on="$(kubectl -n argocd get configmap argocd-cm -o jsonpath='{.data.admin\.enabled}')"
[ "$admin_on" = "false" ] && ok "Argo CD local admin login is off" \
  || warn "Argo CD local admin login is still on; turn it off once you have signed in through Keycloak (guide, Phase 3)"

echo
if [ "$FAILED" -eq 0 ]; then
  cat <<EOF
Automatic checks passed. Last check, by you:
  1. Open https://$ARGO and choose "Log in via Keycloak".
  2. Sign in as $(python3 -c 'import yaml;print(yaml.safe_load(open("'"$REPO_DIR"'/platform/charts/identity/values.yaml"))["admin"]["username"])') with your first password (bash scripts/do/62-keycloak-admin.sh shows it).
  3. Set your own password and your authenticator app when asked, then confirm you see all applications.
When that works: Phase 3 exit test: PASS
EOF
else
  die "Phase 3 exit test: $FAILED check(s) failed."
fi
