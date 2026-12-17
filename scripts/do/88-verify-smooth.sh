#!/usr/bin/env bash
# 88-verify-smooth.sh  [READ-ONLY]
# Phase 6.3 exit test: every address behaves well.
# - Front door: the workspace and the deployment console never draw their own login screen;
#   a page request without their session cookie goes straight to sign-in at the Gateway
# - The sign-in page and the public pages fetch their fonts with the page
# - Any made-up address under <domain> shows the Polyclave "not found" page (404), never echoes
#   what was typed, and is not indexed; www.<domain> goes to <domain> when it reaches us
# - Unknown pages of the council show the Polyclave "not found" page
# - No cookie is set for the whole domain, so a made-up address can never receive one
# Ends with the walk-through only a person can do.
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
need_cmd kubectl
need_cmd curl
need_cmd python3
load_versions
load_env
use_cluster
FAILED=0
D="$PC_DOMAIN"
AUTH="https://auth.$D"
loc() { curl -s -o /dev/null -w '%{redirect_url}' --max-time 15 "$@" || true; }
code() { curl -s -o /dev/null -w '%{http_code}' --max-time 15 "$@" || true; }

say "Components"
for a in gateway hello identity workspace council-web external-dns; do
  s="$(kubectl -n argocd get application "$a" -o jsonpath='{.status.sync.status}/{.status.health.status}' 2>/dev/null || true)"
  [ "$s" = "Synced/Healthy" ] && ok "$a: Synced/Healthy" || fail "$a is ${s:-missing}"
done

# Page requests are sent as a browser sends them (Accept: text/html): the deployment console
# answers 404 to a page address asked for without it.
say "Front door: chat.$D"
for p in / /c/new; do
  [ "$(loc "https://chat.$D$p")" = "https://chat.$D/oauth/openid" ] \
    && ok "$p without a session goes straight to sign-in" || fail "$p without a session goes to: $(loc "https://chat.$D$p")"
  [ "$(code -H 'Accept: text/html' -H 'Cookie: refreshToken=x' "https://chat.$D$p")" = "200" ] \
    && ok "$p with a session goes to the workspace" || fail "$p with a session answered $(code -H 'Accept: text/html' -H 'Cookie: refreshToken=x' "https://chat.$D$p")"
done
case "$(loc "https://chat.$D/oauth/openid")" in
  "$AUTH/realms/polyclave/protocol/openid-connect/auth?"*) ok "the workspace's sign-in starts at the Polyclave sign-in page" ;;
  *) fail "https://chat.$D/oauth/openid does not go to sign-in" ;;
esac
c="$(code "https://chat.$D/api/config")"
[ "$c" = "200" ] && ok "its files and API are never redirected (/api/config 200)" || fail "/api/config answered $c"

say "Front door: deploy.$D"
for p in / /applications /settings /login; do
  [ "$(loc "https://deploy.$D$p")" = "https://deploy.$D/auth/login" ] \
    && ok "$p without a session goes straight to sign-in" || fail "$p without a session goes to: $(loc "https://deploy.$D$p")"
done
[ "$(code -H 'Accept: text/html' -H 'Cookie: argocd.token=x' "https://deploy.$D/applications")" = "200" ] \
  && ok "with a session the console's pages load" || fail "/applications with a session answered $(code -H 'Accept: text/html' -H 'Cookie: argocd.token=x' "https://deploy.$D/applications")"

say "Drawn once"
signin="$(curl -sS --max-time 15 "$AUTH/realms/polyclave/protocol/openid-connect/auth?client_id=argocd&response_type=code&scope=openid&redirect_uri=https%3A%2F%2Fdeploy.$D%2Fauth%2Fcallback" || true)"
grep -q 'rel="preload" href="https://app.'"$D"'/theme/fonts/Geist-Variable.woff2"' <<<"$signin" \
  && ok "the sign-in page fetches its fonts with the page" || fail "the sign-in page does not preload its fonts"
grep -q 'css/polyclave-6-3-0.css' <<<"$signin" && ok "the sign-in page uses theme version 6-3-0" || fail "the sign-in page is not on theme version 6-3-0"
curl -sS --max-time 15 "https://app.$D/" | grep -q 'rel="preload" href="/theme/fonts/Geist-Variable.woff2"' \
  && ok "the About page fetches its fonts with the page" || fail "the About page does not preload its fonts"

say "Made-up addresses"
probe="nothing-here-$RANDOM"
hdrs="$(curl -sS -D - -o /tmp/pc-any.html --max-time 15 "https://$probe.$D/some/path?q=<b>x</b>" | tr -d '\r' || true)"
if grep -q '^HTTP/[0-9.]* 404' <<<"$hdrs" && grep -q 'There is nothing for you at this address' /tmp/pc-any.html; then
  ok "https://$probe.$D shows the Polyclave not-found page (404)"
else
  fail "https://$probe.$D did not show the not-found page (DNS *.$D, route any-address)"
fi
grep -q -e "$probe" -e 'some/path' -e '<b>x</b>' /tmp/pc-any.html && fail "the not-found page repeats what was typed" || ok "the not-found page never repeats what was typed"
grep -qi '^x-robots-tag: noindex' <<<"$hdrs" && ok "made-up addresses are not indexed" || fail "no X-Robots-Tag: noindex"
rm -f /tmp/pc-any.html
c="$(code "https://app.$D/")"; [ "$c" = "200" ] && ok "app.$D still shows the About page" || fail "app.$D answered $c"
c="$(code "https://app.$D/no-such-page")"; [ "$c" = "404" ] && ok "unknown pages on app.$D: 404" || fail "app.$D/no-such-page answered $c"
www_ip="$(python3 -c 'import socket,sys;print(socket.gethostbyname(sys.argv[1]))' "www.$D" 2>/dev/null || true)"
app_ip="$(python3 -c 'import socket,sys;print(socket.gethostbyname(sys.argv[1]))' "app.$D" 2>/dev/null || true)"
if [ -n "$www_ip" ] && [ "$www_ip" = "$app_ip" ]; then
  [ "$(loc "https://www.$D/")" = "https://$D/" ] && ok "www.$D goes to $D" || fail "www.$D goes to: $(loc "https://www.$D/")"
else
  ok "www.$D is served elsewhere (${www_ip:-no address}); its own host keeps its redirect"
fi

say "Unknown pages of the council"
hdrs="$(curl -sS -D - -o /tmp/pc-cw.html --max-time 15 "https://council.$D/no-such-page" | tr -d '\r' || true)"
grep -q '^HTTP/[0-9.]* 404' <<<"$hdrs" && grep -q 'There is nothing for you at this address' /tmp/pc-cw.html \
  && ok "the council shows the Polyclave not-found page" || fail "council.$D/no-such-page does not show the not-found page"
rm -f /tmp/pc-cw.html

say "No cookie for the whole domain"
bad=0
for url in "https://council.$D/login" "https://kube.$D/" "https://deploy.$D/auth/login" "https://chat.$D/oauth/openid" \
           "$AUTH/realms/polyclave/protocol/openid-connect/auth?client_id=argocd&response_type=code&scope=openid&redirect_uri=https%3A%2F%2Fdeploy.$D%2Fauth%2Fcallback"; do
  if curl -sS -D - -o /dev/null --max-time 15 "$url" | tr -d '\r' | grep -i '^set-cookie:' | grep -qiE "domain=\.?$D(;|$)"; then
    fail "a cookie for all of $D is set by $url"; bad=1
  fi
done
[ "$bad" = "0" ] && ok "every cookie stays on its own address"

echo
if [ "$FAILED" -eq 0 ]; then
  cat <<TXT
Automatic checks passed. Last check, by you: the walk-through.
  1. Sign out at https://kube.$D/logout. Open https://chat.$D, https://deploy.$D, https://kube.$D and
     https://council.$D one after another: no app's own screen appears before the sign-in page.
  2. Sign in once; open each again: no flicker, no second sign-in.
  3. Open https://jack.$D and https://app.$D/jack: the Polyclave not-found page.
  4. https://app.$D/signed-out: the turning seats 96 pixels from the text.
When that works: Phase 6.3 exit test: PASS
TXT
else
  die "Phase 6.3 exit test: $FAILED check(s) failed."
fi
