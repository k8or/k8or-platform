#!/usr/bin/env bash
# 87-verify-public-pages.sh  [READ-ONLY]
# Phase 6.2 exit test: one sign-in and one look for every public address.
# - app.<domain>: the About page names no product, the shared "signed out" page and theme files
# - auth.<domain>: the Polyclave sign-in page, passkey first, naming where each app continues to;
#   passkeys enabled, and signing in with one skips the second factor
# - chat.<domain>: no workspace login page, straight to sign-in; signing out lands on app.<domain>
# - deploy.<domain>: the deployment console's new address, its login page skipped, the old
#   address redirecting, signing out landing on app.<domain>
# - kube.<domain>: sign-in at the Gateway before any console page, the console's Polyclave look,
#   its Log out signing out at the Gateway (Phase 7.3 step 2), and an ended sign-in leading back
#   to sign-in instead of "Unreachable" (Phase 7.3 step 3)
# - signing out of any app signs out of all of them at once: Keycloak front-channel sign-out to the
#   deployment console, the cluster console, the workspace and the council (Phase 7.3 step 4)
# - council.<domain>: signing out lands on app.<domain>
# Ends with the checks only a person can do: signing in and out.
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
need_cmd kubectl
need_cmd curl
need_cmd jq
need_cmd python3
load_versions
load_env
use_cluster
FAILED=0
D="$PC_DOMAIN"
APP="https://app.$D"
AUTH="https://auth.$D"
PRODUCTS='keycloak|librechat|argo ?cd|headlamp|envoy|litellm|mongodb|postgres'

say "Components"
for a in identity hello gateway argocd headlamp cluster-console librechat council-web; do
  s="$(kubectl -n argocd get application "$a" -o jsonpath='{.status.sync.status}/{.status.health.status}' 2>/dev/null || true)"
  [ "$s" = "Synced/Healthy" ] && ok "$a: Synced/Healthy" || fail "$a is ${s:-missing}"
done

say "app.$D"
page="$(curl -fsS --max-time 15 "$APP/" || true)"
grep -q 'The live Polyclave platform' <<<"$page" && ok "About page served" || fail "$APP/ does not serve the About page"
hits="$(grep -oiE "$PRODUCTS" <<<"$page" | sort -u | tr '\n' ' ' || true)"
[ -z "$hits" ] && ok "the About page names no product (they are listed on GitHub)" || fail "the About page names: $hits"
grep -q "deploy.$D" <<<"$page" && ! grep -q "argocd.$D" <<<"$page" && ok "the About page lists deploy.$D" || fail "the About page does not list deploy.$D"
hdrs="$(curl -sS -D - -o /tmp/pc-out.html --max-time 15 "$APP/signed-out" | tr -d '\r' || true)"
grep -q '^HTTP/[0-9.]* 200' <<<"$hdrs" && grep -q 'You are signed out of Polyclave' /tmp/pc-out.html \
  && ok "shared signed-out page at $APP/signed-out" || fail "$APP/signed-out not served"
grep -qi '^cache-control: no-store' <<<"$hdrs" && ok "the signed-out page is never cached" || fail "the signed-out page may be cached"
rm -f /tmp/pc-out.html
for f in logo.svg passkey.svg seat-ring.svg constellation.svg fonts.css polyclave.css; do
  cors="$(curl -sS -o /dev/null -D - --max-time 15 -H "Origin: https://kube.$D" "$APP/theme/$f" | tr -d '\r' \
    | awk -F': ' 'tolower($1)=="access-control-allow-origin"{print $2}')"
  [ "$cors" = "*" ] && ok "theme file $f, readable by every address" || fail "$APP/theme/$f missing or not shared"
done

say "auth.$D"
# the sign-in page as each app opens it: the Polyclave panel names where it continues to
signin() { curl -sS --max-time 15 "$AUTH/realms/polyclave/protocol/openid-connect/auth?client_id=$1&response_type=code&scope=openid&code_challenge_method=S256&code_challenge=E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM&redirect_uri=$(python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.argv[1],safe=""))' "$2")"; }
first="$(signin council-web "https://council.$D/callback")"
grep -q 'class="pc-panel"' <<<"$first" && ok "sign-in page has the Polyclave panel" || fail "sign-in page has no Polyclave panel (keycloak-theme template.ftl)"
grep -q 'authenticateWebAuthnButton' <<<"$first" && ok "sign-in page offers a passkey first" || fail "no passkey button on the sign-in page (passkeys not enabled?)"
grep -q 'js/polyclave-' <<<"$first" && ok "the passkey waiting state is loaded" || fail "theme script js/polyclave-<version>.js not loaded"
for pair in "council-web https://council.$D/callback council.$D" \
            "librechat https://chat.$D/oauth/openid/callback chat.$D" \
            "argocd https://deploy.$D/auth/callback deploy.$D" \
            "cluster-console https://kube.$D/oauth2/callback kube.$D"; do
  read -r cid uri host <<<"$pair"
  signin "$cid" "$uri" | grep -q "pc-dest-host\">$host<" && ok "signing in to $host says so ($cid)" \
    || fail "sign-in for $cid does not show $host (client redirect URIs, pcHost messages)"
done
realm_json="$(kubectl -n keycloak exec -i keycloak-0 -- env \
  KC_U="$(kubectl -n keycloak get secret keycloak-bootstrap-admin -o jsonpath='{.data.username}' | base64 -d)" \
  KC_P="$(kubectl -n keycloak get secret keycloak-bootstrap-admin -o jsonpath='{.data.password}' | base64 -d)" \
  bash -c 'c=/tmp/kcadm-verify.config; trap "rm -f $c" EXIT
    /opt/keycloak/bin/kcadm.sh config credentials --config $c --server http://localhost:8080 --realm master --user "$KC_U" --password "$KC_P" >/dev/null &&
    /opt/keycloak/bin/kcadm.sh get realms/polyclave --config $c &&
    /opt/keycloak/bin/kcadm.sh get "authentication/flows/polyclave%20browser/executions" -r polyclave --config $c' 2>/dev/null || true)"
if [ -n "$realm_json" ]; then
  printf '%s' "$realm_json" | python3 -c '
import json, sys
dec = json.JSONDecoder(); s = sys.stdin.read().strip()
realm, i = dec.raw_decode(s); execs = dec.raw_decode(s[i:].strip())[0]
conds = [e for e in execs if e.get("providerId") == "conditional-credential" and e.get("requirement") == "REQUIRED"]
checks = [
    (realm.get("webAuthnPolicyPasswordlessPasskeysEnabled") is True, "passkeys enabled for signing in"),
    (realm.get("webAuthnPolicyPasswordlessUserVerificationRequirement") == "required", "a passkey must verify the person (face, fingerprint or PIN)"),
    (len(conds) >= 2, "signing in with a passkey skips the second factor; a password still needs one"),
    (any(e.get("providerId") == "webauthn-authenticator" and e.get("requirement") == "REQUIRED" for e in execs),
     "platform admins signing in with a password must still use a passkey or security key"),
]
bad = 0
for good, text in checks:
    print(("    ok    " if good else "    FAIL  ") + text)
    bad += not good
sys.exit(bad)' || FAILED=$((FAILED + 1))
else
  fail "could not read the realm as the bootstrap admin (see docs/admin/README.md, Break-glass)"
fi

say "Signing out everywhere at once (Phase 7.3 step 4)"
clients_json="$(kubectl -n keycloak exec -i keycloak-0 -- env \
  KC_U="$(kubectl -n keycloak get secret keycloak-bootstrap-admin -o jsonpath='{.data.username}' | base64 -d)" \
  KC_P="$(kubectl -n keycloak get secret keycloak-bootstrap-admin -o jsonpath='{.data.password}' | base64 -d)" \
  bash -c 'c=/tmp/kcadm-verify2.config; trap "rm -f $c" EXIT
    /opt/keycloak/bin/kcadm.sh config credentials --config $c --server http://localhost:8080 --realm master --user "$KC_U" --password "$KC_P" >/dev/null &&
    /opt/keycloak/bin/kcadm.sh get clients -r polyclave --config $c' 2>/dev/null || true)"
if [ -n "$clients_json" ]; then
  D="$D" python3 -c '
import json, os, sys
d = os.environ["D"]
want = {"argocd": f"https://deploy.{d}/auth/logout", "cluster-console": f"https://kube.{d}/logout",
        "librechat": f"https://chat.{d}/polyclave-signout", "council-web": f"https://council.{d}/logout"}
got = {c["clientId"]: c for c in json.loads(sys.stdin.read())}
bad = 0
for cid, url in want.items():
    c = got.get(cid, {})
    good = c.get("frontchannelLogout") is True and c.get("attributes", {}).get("frontchannel.logout.url") == url
    print(("    ok    " if good else "    FAIL  ") + f"signing out anywhere signs out of {cid} ({url})")
    bad += not good
sys.exit(bad)' <<<"$clients_json" || FAILED=$((FAILED + 1))
else
  fail "could not read the realm's clients as the bootstrap admin"
fi
hdr="$(curl -s -D - -o /dev/null --max-time 15 "https://chat.$D/polyclave-signout" | tr -d '\r')"
grep -q '^HTTP/[0-9.]* 200' <<<"$hdr" && grep -qi '^set-cookie: refreshToken=; Path=/; Max-Age=0' <<<"$hdr" \
  && ok "chat.$D/polyclave-signout clears the workspace's session" || fail "chat.$D/polyclave-signout does not clear the workspace's session"
# each app's sign-out address answers; the deployment console answers 400 when there is no
# session to end (an anonymous check has none), and redirects when there is one
for u in "https://deploy.$D/auth/logout" "https://kube.$D/logout" "https://council.$D/logout"; do
  code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 15 "$u")"
  case "$u:$code" in
    *:30[0-8]) ok "$u answers ($code)" ;;
    https://deploy.*:400) ok "$u answers (400: no session to end, as expected without signing in)" ;;
    *) fail "$u answered $code" ;;
  esac
done

say "chat.$D"
auto="$(curl -fsS --max-time 15 "https://chat.$D/api/config" | jq -r '.openidAutoRedirect // empty' || true)"
[ "$auto" = "true" ] && ok "the workspace sends people straight to sign-in" || fail "workspace openidAutoRedirect is ${auto:-unset}"
post="$(kubectl -n librechat exec deploy/librechat -c librechat -- sh -c 'printf "%s" "$OPENID_POST_LOGOUT_REDIRECT_URI"' 2>/dev/null || true)"
[ "$post" = "$APP/signed-out" ] && ok "signing out of the workspace lands on $APP/signed-out" || fail "workspace sign-out lands on ${post:-unset}"

say "deploy.$D"
loc() { curl -s -o /dev/null -w '%{redirect_url}' --max-time 15 "$1" || true; }
[ "$(loc "https://deploy.$D/login")" = "https://deploy.$D/auth/login" ] \
  && ok "the console's own login page is skipped (/login goes to sign-in)" || fail "/login redirects to: $(loc "https://deploy.$D/login")"
case "$(loc "https://deploy.$D/auth/login")" in
  "$AUTH/realms/polyclave/protocol/openid-connect/auth?"*client_id=argocd*) ok "deploy.$D signs in through the Polyclave sign-in page" ;;
  *) fail "https://deploy.$D/auth/login does not go to sign-in" ;;
esac
[ "$(loc "https://argocd.$D/applications")" = "https://deploy.$D/applications" ] \
  && ok "the old address argocd.$D redirects to deploy.$D" || fail "argocd.$D redirects to: $(loc "https://argocd.$D/applications")"
name="$(curl -fsS --max-time 15 "https://deploy.$D/api/v1/settings" | jq -r '.oidcConfig.name // empty' || true)"
[ "$name" = "Polyclave" ] && ok "sign-in named Polyclave" || fail "sign-in named ${name:-nothing}"
kubectl -n argocd get configmap argocd-cm -o jsonpath='{.data.oidc\.config}' | grep -q "post_logout_redirect_uri=https%3A%2F%2Fapp.$D%2Fsigned-out" \
  && ok "signing out of the console lands on $APP/signed-out" || fail "the console's logoutURL is not set"
code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 15 "https://deploy.$D/api/v1/applications")"
[ "$code" = "401" ] && ok "anonymous requests refused (401)" || fail "anonymous request answered $code"

say "kube.$D"
case "$(loc "https://kube.$D/")" in
  "$AUTH/realms/polyclave/protocol/openid-connect/auth?"*client_id=cluster-console*) ok "sign-in at the front door before any console page" ;;
  *) fail "https://kube.$D/ goes to: $(loc "https://kube.$D/")" ;;
esac
for p in /c/polyclave/settings /settings /plugins; do
  code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 15 "https://kube.$D$p")"
  [ "$code" = "302" ] && ok "$p needs sign-in (302)" || fail "https://kube.$D$p answered $code without sign-in"
done
acc="$(kubectl -n headlamp get securitypolicy cluster-console-sign-in -o json 2>/dev/null \
  | jq -r '[.status.ancestors[]?.conditions[]? | select(.type=="Accepted") | .status] | first // empty')"
[ "$acc" = "True" ] && ok "front-door policy accepted by the Gateway" || fail "SecurityPolicy cluster-console-sign-in not accepted (${acc:-no status})"
kubectl -n headlamp get secret cluster-console-oidc >/dev/null 2>&1 && ok "front-door client secret decrypted in the cluster" || fail "secret headlamp/cluster-console-oidc missing"
kubectl -n headlamp get deploy headlamp -o json | jq -r '.spec.template.spec.containers[0].args | join(" ")' | grep -q -- '-oidc-auto-login' \
  && ok "the console never shows its own sign-in chooser" || fail "the console has no -oidc-auto-login (platform/values/headlamp.yaml)"
kubectl -n headlamp exec deploy/headlamp -- test -f /headlamp/plugins/polyclave/main.js 2>/dev/null \
  && ok "the console has the Polyclave look (plugin mounted)" || fail "plugin not mounted at /headlamp/plugins/polyclave"
# Phase 7.3 step 2: the console's "Log out" signs out at the Gateway (/logout), not only in the console
kubectl -n headlamp exec deploy/headlamp -- grep -q '__pcSignOut' /headlamp/plugins/polyclave/main.js 2>/dev/null \
  && ok "the console's Log out goes to the Gateway's sign-out" || fail "the console's plugin has no sign-out redirect (cluster-console chart 0.1.2)"
# Phase 7.3 step 3: an ended sign-in sends the person to sign in again instead of "Unreachable"
kubectl -n headlamp exec deploy/headlamp -- grep -q '__pcSessionCheck' /headlamp/plugins/polyclave/main.js 2>/dev/null \
  && ok "an ended sign-in leads back to sign-in, not to 'Unreachable'" || fail "the console's plugin has no session check (cluster-console chart 0.1.3)"
case "$(loc "https://kube.$D/logout")" in
  "$AUTH/realms/polyclave/protocol/openid-connect/logout"*|"$APP/signed-out"*) ok "kube.$D/logout ends the session: $(loc "https://kube.$D/logout" | cut -d'?' -f1)" ;;
  *) fail "https://kube.$D/logout goes to: $(loc "https://kube.$D/logout")" ;;
esac

say "council.$D"
kubectl -n council-web get deploy council-web -o json | jq -r '.spec.template.spec.containers[0].env[] | select(.name=="POST_LOGOUT_URL") | .value' \
  | grep -qx "$APP/signed-out" && ok "signing out of the council lands on $APP/signed-out" || fail "council POST_LOGOUT_URL not set"

echo
if [ "$FAILED" -eq 0 ]; then
  cat <<TXT
Automatic checks passed. Last checks, by you (sign out of everything first: $APP/signed-out explains):
  1. Open https://chat.$D: you land on the Polyclave sign-in page, "continuing to Research workspace".
  2. Sign in. Open https://council.$D, https://deploy.$D and https://kube.$D: no sign-in again,
     no login page of their own; the cluster console shows nodes and namespaces in Polyclave colors.
  3. Add a passkey on https://auth.$D/realms/polyclave/account (Account security, Passkey), sign out
     at https://kube.$D/logout, and sign in with "Sign in with a passkey" alone.
When that works: Phase 6.2 exit test: PASS
TXT
else
  die "Phase 6.2 exit test: $FAILED check(s) failed."
fi
