#!/usr/bin/env bash
# 70-verify-identity.sh  [READ-ONLY]
# Phase 3 exit test: every component healthy; Keycloak running and the polyclave realm applied
# from Git; platform admins required to use a passkey or security key; sign-in and the polyclave
# admin console published at auth.<domain>, the master realm not reachable from the internet;
# sign-in pages rate limited per address; Argo CD at deploy.<domain> (argocd.<domain> until
# Phase 6.2) offering Keycloak sign-in
# and refusing anonymous requests; every secret in Git encrypted.
# The cluster console at kube.<domain> (Headlamp): published, signing in through Keycloak,
# the cluster trusting Keycloak (DigitalOcean cluster SSO), platform admins bound to
# cluster-admin, and this server's kubectl still on token sign-in.
# Ends with the one check only a person can do: signing in.
# Note: the rate limit check uses up this server's sign-in allowance for about a minute.
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
need_cmd kubectl
need_cmd jq
need_cmd curl
need_cmd python3
need_cmd doctl
load_versions
load_env
use_cluster
FAILED=0
AUTH="auth.$PC_DOMAIN"
ARGO="deploy.$PC_DOMAIN"
KUBE="kube.$PC_DOMAIN"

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
realm_done() { [ "$(kubectl -n keycloak get job realm-config -o jsonpath='{.status.succeeded}')" = "1" ]; }
wait_for "waiting for the realm to be applied from Git" 300 realm_done \
  && ok "realm polyclave applied from Git (job realm-config)" \
  || fail "realm not applied. Check: kubectl -n keycloak logs job/realm-config"
# Read the live realm as the bootstrap admin, inside the pod (nothing leaves the cluster)
realm_json="$(kubectl -n keycloak exec -i keycloak-0 -- env \
  KC_U="$(kubectl -n keycloak get secret keycloak-bootstrap-admin -o jsonpath='{.data.username}' | base64 -d)" \
  KC_P="$(kubectl -n keycloak get secret keycloak-bootstrap-admin -o jsonpath='{.data.password}' | base64 -d)" \
  bash -c 'c=/tmp/kcadm-verify.config; trap "rm -f $c" EXIT
    /opt/keycloak/bin/kcadm.sh config credentials --config $c --server http://localhost:8080 --realm master --user "$KC_U" --password "$KC_P" >/dev/null &&
    /opt/keycloak/bin/kcadm.sh get realms/polyclave --config $c &&
    /opt/keycloak/bin/kcadm.sh get "authentication/flows/polyclave%20admin%20second%20factor/executions" -r polyclave --config $c' 2>/dev/null || true)"
if [ -n "$realm_json" ]; then
  printf '%s' "$realm_json" | python3 -c '
import json, sys
dec = json.JSONDecoder(); s = sys.stdin.read().strip()
realm, i = dec.raw_decode(s); execs = dec.raw_decode(s[i:].strip())[0]
checks = [
    (realm.get("browserFlow") == "polyclave browser", "sign-in uses the polyclave browser flow"),
    (realm.get("bruteForceProtected") is True, "lockout after repeated failed sign-ins is on"),
    (realm.get("eventsEnabled") is True and realm.get("adminEventsEnabled") is True, "sign-in and admin events are recorded"),
    (realm.get("registrationAllowed") is False, "self-registration is off"),
    (any(e.get("providerId") == "webauthn-authenticator" and e.get("requirement") == "REQUIRED" for e in execs),
     "platform admins must use a passkey or security key"),
]
bad = 0
for good, text in checks:
    print(("    ok    " if good else "    FAIL  ") + text)
    bad += not good
sys.exit(bad)' || FAILED=$((FAILED + 1))
else
  fail "could not read the realm as the bootstrap admin (see docs/admin/README.md, Break-glass)"
fi

say "Public addresses"
issuer() { curl -fsS --max-time 10 "https://$AUTH/realms/polyclave/.well-known/openid-configuration" | jq -r .issuer; }
wait_for "waiting for https://$AUTH (DNS and route)" 300 issuer \
  && { [ "$(issuer)" = "https://$AUTH/realms/polyclave" ] && ok "sign-in published at https://$AUTH/realms/polyclave" || fail "issuer is $(issuer)"; } \
  || fail "https://$AUTH/realms/polyclave not reachable"
for path in /realms/master/.well-known/openid-configuration /admin/master/console/ /admin/realms/master/users; do
  code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "https://$AUTH$path")"
  [ "$code" = "404" ] && ok "master realm closed to the internet: $path (404)" \
    || fail "https://$AUTH$path answered $code; the master realm must not be public"
done
code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "https://$AUTH/admin/polyclave/console/")"
[ "$code" = "200" ] && ok "polyclave admin console at https://$AUTH/admin/polyclave/console/" \
  || fail "polyclave admin console answered $code"
# Quick requests to a sign-in page from this server: past the per-minute limit they must get 429
limit="$(python3 -c 'import sys,yaml;print(yaml.safe_load(open(sys.argv[1]))["rateLimits"]["signInActionsPerMinute"])' "$REPO_DIR/platform/charts/identity/values.yaml")"
got429=0
for _ in $(seq 1 $((limit + 10))); do
  code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "https://$AUTH/realms/polyclave/login-actions/authenticate")"
  [ "$code" = "429" ] && { got429=1; break; }
done
[ "$got429" = "1" ] && ok "sign-in pages rate limited per address (429 past $limit a minute)" \
  || fail "no 429 after $((limit + 10)) quick requests. Check: kubectl -n keycloak describe backendtrafficpolicy keycloak-rate-limit"
oidc() { curl -fsS --max-time 10 "https://$ARGO/api/v1/settings" | jq -r '.oidcConfig.name // empty'; }
wait_for "waiting for https://$ARGO" 300 oidc \
  && ok "Argo CD at https://$ARGO offers sign-in with $(oidc)" || fail "https://$ARGO does not offer Keycloak sign-in"
code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "https://$ARGO/api/v1/applications")"
[ "$code" = "401" ] && ok "Argo CD refuses anonymous requests (401)" || fail "anonymous Argo CD request answered $code"
admin_on="$(kubectl -n argocd get configmap argocd-cm -o jsonpath='{.data.admin\.enabled}')"
[ "$admin_on" = "false" ] && ok "Argo CD local admin login is off" \
  || warn "Argo CD local admin login is still on; turn it off once you have signed in through Keycloak (guide, Phase 3)"

say "Public pages"
APP="app.$PC_DOMAIN"
curl -fsS --max-time 10 "https://$APP/" | grep -q 'About this platform' \
  && ok "About page at https://$APP/" || fail "https://$APP/ does not serve the About page"
cors="$(curl -sS -o /dev/null -D - --max-time 10 -H "Origin: https://auth.$PC_DOMAIN" "https://$APP/theme/fonts/Geist-Variable.woff2" | tr -d '\r' | awk -F': ' 'tolower($1)=="access-control-allow-origin"{print $2}')"
[ "$cors" = "*" ] && ok "shared theme and fonts at https://$APP/theme/, readable by the other pages" \
  || fail "https://$APP/theme/ fonts not shared (Access-Control-Allow-Origin: ${cors:-none})"
curl -s --max-time 10 "https://$AUTH/no-such-page" | grep -q 'pc-404' \
  && ok "closed and unknown paths on $AUTH show the Polyclave not-found page" \
  || fail "https://$AUTH/no-such-page does not show the Polyclave not-found page"
# the sign-in page itself, opened the way Argo CD opens it (the account page only reaches it
# through JavaScript)
curl -s --max-time 10 "https://$AUTH/realms/polyclave/protocol/openid-connect/auth?client_id=argocd&response_type=code&scope=openid&redirect_uri=https%3A%2F%2F$ARGO%2Fauth%2Fcallback" | grep -q 'css/polyclave' \
  && ok "sign-in pages use the Polyclave theme" \
  || fail "sign-in pages do not load the Polyclave theme (realm loginTheme, keycloak-theme ConfigMap)"
case "$(kubectl -n argocd get configmap argocd-cm -o jsonpath='{.data.ui\.cssurl}')" in "https://$APP/theme/argocd.css"*) true ;; *) false ;; esac \
  && ok "Argo CD uses the Polyclave theme and banner" || fail "Argo CD ui.cssurl not set"

say "Cluster console"
# 200 before Phase 6.2; since then the Gateway sends a visitor without a session to sign-in (302)
kube_up() { case "$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "https://$KUBE/")" in 200|302) true ;; *) false ;; esac; }
wait_for "waiting for https://$KUBE (DNS and route)" 300 kube_up \
  && ok "Headlamp at https://$KUBE" || fail "https://$KUBE not reachable"
args="$(kubectl -n headlamp get deploy headlamp -o json 2>/dev/null | jq -r '.spec.template.spec.containers[0].args | join(" ")')"
case "$args" in
  *-oidc-client-id*-oidc-idp-issuer-url*) ok "Headlamp signs people in through Keycloak" ;;
  *) fail "Headlamp has no Keycloak sign-in (args: $args)" ;;
esac
kubectl get clusterrolebinding headlamp-admin >/dev/null 2>&1 \
  && fail "Headlamp's own service account is cluster-admin (clusterRoleBinding.create must be false)" \
  || ok "Headlamp itself has no rights; each person acts as themselves"
[ "$(kubectl get clusterrolebinding polyclave-platform-admins -o jsonpath='{.subjects[0].name}' 2>/dev/null)" = "do-role-name:platform-admin" ] \
  && ok "platform admins are cluster-admin when signed in through Keycloak" \
  || fail "ClusterRoleBinding polyclave-platform-admins missing"
sso="$(doctl kubernetes cluster get "$CLUSTER_NAME" -o json | jq -c 'if type == "array" then .[0] else . end | .sso // {}')"
if [ "$(printf '%s' "$sso" | jq -r '.enabled // false')" = "true" ]; then
  issuer="$(printf '%s' "$sso" | jq -r '.issuer_url // empty')"
  [ "$issuer" = "https://auth.$PC_DOMAIN/realms/polyclave" ] && ok "the cluster trusts Keycloak ($issuer)" \
    || fail "the cluster trusts $issuer, expected https://auth.$PC_DOMAIN/realms/polyclave"
  [ "$(printf '%s' "$sso" | jq -r '.required // false')" = "false" ] && ok "token sign-in still allowed (this server and the scripts)" \
    || fail "cluster SSO is required: this server's kubectl would stop working"
else
  fail "the cluster does not trust Keycloak yet: set PC_CLUSTER_SSO=on in do.env, then run 20 and 21"
fi
kubectl auth can-i '*' '*' --all-namespaces >/dev/null 2>&1 && ok "this server's kubectl still works (token sign-in)" \
  || fail "this server's kubectl lost access"

echo
if [ "$FAILED" -eq 0 ]; then
  cat <<EOF
Automatic checks passed. Last check, by you:
  1. Open https://$ARGO (it goes straight to the Polyclave sign-in page).
  2. Sign in with your password, then your passkey or security key.
     (New install: bash scripts/do/62-keycloak-breakglass.sh first-password shows your first
      password; Keycloak then asks for your own password and to register your passkey.)
  3. Confirm you see all applications, and that https://$AUTH/admin/polyclave/console/ opens.
  4. Open https://$KUBE and confirm you see the cluster's nodes and namespaces.
When that works: Phase 3 exit test: PASS
EOF
else
  die "Phase 3 exit test: $FAILED check(s) failed."
fi
